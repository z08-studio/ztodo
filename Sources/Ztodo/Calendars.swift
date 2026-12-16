import CoreGraphics
import Foundation
import Observation

struct EventDraft: Identifiable, Sendable {
    let id = UUID()
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let timeZone: TimeZone

    init(title: String, date: Date, allDay: Bool, calendar: Calendar) {
        self.title = title
        self.allDay = allDay
        timeZone = calendar.timeZone
        start = allDay ? calendar.startOfDay(for: date) : date
        end = calendar.date(byAdding: allDay ? .day : .minute, value: allDay ? 1 : 30, to: start)!
    }
}

struct CalendarChoice: Identifiable, Sendable {
    let account: CalendarAccount
    let remoteID: String
    let name: String
    let color: CGColor
    let writable: Bool

    var id: String { account.calendarPrefix + remoteID }
    var label: String { "\(account.provider.title) · \(account.name) · \(name)" }
}

struct AgendaEntry: Identifiable, Sendable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let calendar: CalendarChoice

    func overlaps(_ interval: DateInterval) -> Bool {
        start < interval.end && (end > interval.start || (start == end && start == interval.start))
    }
}

protocol CalendarService: Sendable {
    func connect(_ login: CalendarLogin, callback: URL) async throws -> CalendarAccount
    func disconnect(_ account: CalendarAccount) async throws
    func calendars(for account: CalendarAccount) async throws -> [CalendarChoice]
    func events(in calendar: CalendarChoice, interval: DateInterval) async throws -> [AgendaEntry]
    func add(_ draft: EventDraft, to calendar: CalendarChoice) async throws
}

private struct CalendarSnapshot: Sendable {
    var choices = [CalendarChoice]()
    var entries = [AgendaEntry]()
    var errors = [String: String]()

    static func load(_ accounts: [CalendarAccount], from client: any CalendarService,
                     selected: Set<String>, interval: DateInterval) async -> Self {
        await withTaskGroup(of: Self.self) { group in
            for account in accounts {
                group.addTask {
                    var result = Self()
                    do {
                        result.choices = try await client.calendars(for: account)
                        for choice in result.choices where selected.contains(choice.id) {
                            try Task.checkCancellation()
                            do {
                                let events = try await client.events(in: choice, interval: interval)
                                result.entries += events.filter { $0.overlaps(interval) }
                            } catch {
                                result.errors[account.id] = "\(choice.name) · \(error.localizedDescription)"
                            }
                        }
                    } catch {
                        result.errors[account.id] = error.localizedDescription
                    }
                    return result
                }
            }
            var snapshot = Self()
            for await result in group {
                snapshot.choices += result.choices
                snapshot.entries += result.entries
                snapshot.errors.merge(result.errors) { _, new in new }
            }
            snapshot.choices.sort { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
            snapshot.entries.sort { ($0.start, $0.id) < ($1.start, $1.id) }
            return snapshot
        }
    }
}

@MainActor @Observable
final class Calendars {
    private let client: any CalendarService
    private let defaults: UserDefaults
    private(set) var accounts: [CalendarAccount]
    private(set) var choices = [CalendarChoice]()
    private(set) var entries = [AgendaEntry]()
    private(set) var selected: Set<String>
    private(set) var connecting: CalendarProvider?
    private(set) var refreshing = false
    private(set) var error: String?
    private(set) var accountErrors = [String: String]()
    private(set) var clientIDs = [CalendarProvider: String]()
    @ObservationIgnored private(set) var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var lastRefresh: Date?
    @ObservationIgnored private var week: DateInterval?
    var enabled: [CalendarChoice] { choices.filter { selected.contains($0.id) } }
    var writable: [CalendarChoice] { enabled.filter(\.writable) }

    init(client: any CalendarService = CalendarClient(), defaults: UserDefaults = .standard) {
        self.client = client
        self.defaults = defaults
        let data = defaults.data(forKey: "calendarAccounts") ?? Data()
        accounts = (try? JSONDecoder().decode([CalendarAccount].self, from: data)) ?? []
        selected = Set(defaults.stringArray(forKey: "cloudCalendars") ?? [])
        for provider in CalendarProvider.allCases {
            let bundled = Bundle.main.object(forInfoDictionaryKey: provider.clientIDKey) as? String
            // A local build might omit the ID used by an already connected account.
            let existing = accounts.first { $0.provider == provider }?.clientID
            let id = defaults.string(forKey: provider.clientIDKey) ?? existing ?? bundled ?? ""
            if provider.accepts(id) { clientIDs[provider] = id }
        }
    }

    func configure(_ provider: CalendarProvider, clientID: String) {
        guard provider.accepts(clientID), !accounts.contains(where: { $0.provider == provider }),
              connecting == nil else { return }
        defaults.set(clientID, forKey: provider.clientIDKey)
        clientIDs[provider] = clientID
        error = nil
    }

    func connect(_ provider: CalendarProvider, for interval: DateInterval,
                 authenticate: (URL, String) async throws -> URL) async {
        guard connecting == nil else { return }
        connecting = provider
        defer { connecting = nil }
        error = nil
        do {
            let login = try CalendarLogin(provider: provider, clientID: clientIDs[provider] ?? "")
            let callback = try await authenticate(login.url, login.scheme)
            let account = try await client.connect(login, callback: callback)
            if let index = accounts.firstIndex(where: { $0.id == account.id }) {
                accounts[index] = account
            } else {
                accounts.append(account)
            }
            saveAccounts()
            refresh(for: week ?? interval)
        } catch is CancellationError {
            return
        } catch {
            self.error = error.localizedDescription
        }
    }

    func disconnect(_ account: CalendarAccount, for interval: DateInterval) async {
        error = nil
        do {
            try await client.disconnect(account)
            accounts.removeAll { $0.id == account.id }
            saveAccounts()
            selected = selected.filter { !$0.hasPrefix(account.calendarPrefix) }
            saveSelection()
            choices.removeAll { $0.account.id == account.id }
            accountErrors[account.id] = nil
            refresh(for: week ?? interval)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveAccounts() {
        defaults.set(try? JSONEncoder().encode(accounts), forKey: "calendarAccounts")
    }

    private func saveSelection() {
        defaults.set(selected.sorted(), forKey: "cloudCalendars")
        entries.removeAll { !selected.contains($0.calendar.id) }
    }

    func select(_ id: String, enabled: Bool, for interval: DateInterval) {
        if enabled { selected.insert(id) } else { selected.remove(id) }
        saveSelection()
        refresh(for: interval)
    }

    func refresh(for interval: DateInterval, ifOlderThan seconds: TimeInterval = 0) {
        if seconds > 0, interval == week, let lastRefresh, -lastRefresh.timeIntervalSinceNow < seconds { return }
        refreshTask?.cancel()
        if week != interval { entries = [] }
        week = interval
        lastRefresh = Date()
        refreshing = !accounts.isEmpty
        guard refreshing else { return }
        refreshTask = Task { [weak self, accounts, selected, client] in
            let result = await CalendarSnapshot.load(accounts, from: client, selected: selected, interval: interval)
            guard !Task.isCancelled, let self else { return }
            self.choices = result.choices
            self.entries = result.entries
            self.accountErrors = result.errors
            self.refreshing = false
        }
    }

    func add(_ draft: EventDraft, to calendarID: String) async throws {
        guard let calendar = writable.first(where: { $0.id == calendarID }) else {
            throw CalendarAccessError.unavailable
        }
        try await client.add(draft, to: calendar)
    }
}
