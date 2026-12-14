import AppKit
import EventKit
import Observation
import ZtodoCore

struct EventDraft: Identifiable, Sendable {
    let id = UUID()
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool

    init(title: String, date: Date, allDay: Bool, calendar: Calendar) {
        self.title = title
        self.allDay = allDay
        start = allDay ? calendar.startOfDay(for: date) : date
        end = calendar.date(byAdding: allDay ? .day : .minute, value: allDay ? 1 : 30, to: start)!
    }
}

struct CalendarChoice: Identifiable, Sendable {
    let id: String
    let source: String
    let name: String
    let color: CGColor
    let writable: Bool

    var label: String { "\(source) · \(name)" }
}

struct AgendaEntry: Identifiable, Sendable {
    let id: Int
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
    var authorization: EKAuthorizationStatus { get }
    func request() async throws -> Bool
    func snapshot(ids: Set<String>, interval: DateInterval) async -> ([CalendarChoice], [AgendaEntry])
    func add(_ draft: EventDraft, to id: String) async throws
}

// Keep EventKit objects on one actor. Only the current week's display data leaves it.
private actor CalendarClient: CalendarService {
    private lazy var store = EKEventStore()
    nonisolated var authorization: EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .event) }

    func request() async throws -> Bool {
        guard Bundle.main.object(forInfoDictionaryKey: "NSCalendarsFullAccessUsageDescription") != nil else {
            throw CalendarAccessError.missingBundle
        }
        return try await withCheckedThrowingContinuation { continuation in
            store.requestFullAccessToEvents { granted, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: granted) }
            }
        }
    }

    func snapshot(ids: Set<String>, interval: DateInterval) -> ([CalendarChoice], [AgendaEntry]) {
        guard authorization == .fullAccess else { return ([], []) }
        let calendars = store.calendars(for: .event)
        let choices = calendars.map {
            CalendarChoice(id: $0.calendarIdentifier, source: $0.source.title, name: $0.title,
                           color: $0.cgColor ?? CGColor(gray: 0.5, alpha: 1), writable: $0.allowsContentModifications)
        }.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
        let selected = calendars.filter { ids.contains($0.calendarIdentifier) }
        guard !selected.isEmpty else { return (choices, []) }
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: selected)
        let events = store.events(matching: predicate)
            .filter { $0.status != .canceled && $0.startDate <= $0.endDate }
            .sorted { $0.startDate < $1.startDate }
        let entries = events.enumerated().compactMap { index, event -> AgendaEntry? in
            guard let choice = choices.first(where: { $0.id == event.calendar.calendarIdentifier }) else { return nil }
            return AgendaEntry(id: index, title: event.title ?? "Untitled event", start: event.startDate,
                               end: event.endDate, allDay: event.isAllDay, calendar: choice)
        }
        return (choices, entries.filter { $0.overlaps(interval) })
    }

    func add(_ draft: EventDraft, to id: String) throws {
        guard authorization == .fullAccess,
              let calendar = store.calendar(withIdentifier: id), calendar.allowsContentModifications else {
            throw CalendarAccessError.unavailable
        }
        let event = EKEvent(eventStore: store)
        event.title = draft.title
        event.calendar = calendar
        event.isAllDay = draft.allDay
        event.startDate = draft.start
        event.endDate = draft.end
        try store.save(event, span: .thisEvent, commit: true)
    }
}

enum CalendarAccessError: LocalizedError {
    case missingBundle, unavailable
    var errorDescription: String? {
        switch self {
        case .missingBundle: "Open the packaged Ztodo.app to grant calendar access."
        case .unavailable: "This calendar is no longer writable. Choose another calendar in Settings."
        }
    }
}

@MainActor @Observable
final class Calendars {
    private let client: any CalendarService
    private let defaults: UserDefaults
    private(set) var authorization: EKAuthorizationStatus
    private(set) var choices = [CalendarChoice]()
    private(set) var entries = [AgendaEntry]()
    private(set) var selected: Set<String>
    private(set) var prompting = false
    private(set) var error: String?
    @ObservationIgnored private(set) var refreshTask: Task<Void, Never>?
    var allowed: Bool { authorization == .fullAccess }
    var enabled: [CalendarChoice] { choices.filter { selected.contains($0.id) } }
    var writable: [CalendarChoice] { enabled.filter(\.writable) }

    init(client: any CalendarService = CalendarClient(), defaults: UserDefaults = .standard) {
        self.client = client
        self.defaults = defaults
        authorization = client.authorization
        selected = Set(defaults.stringArray(forKey: "calendars") ?? [])
    }

    func request(for interval: DateInterval) async {
        guard !prompting else { return }
        prompting = true
        defer { prompting = false }
        error = nil
        do {
            _ = try await client.request()
        } catch {
            self.error = error.localizedDescription
        }
        refresh(for: interval)
    }

    func select(_ id: String, enabled: Bool, for interval: DateInterval) {
        if enabled { selected.insert(id) } else { selected.remove(id) }
        defaults.set(selected.sorted(), forKey: "calendars")
        entries.removeAll { !selected.contains($0.calendar.id) }
        refresh(for: interval)
    }

    func refresh(for interval: DateInterval) {
        refreshTask?.cancel()
        authorization = client.authorization
        guard allowed else {
            choices = []
            entries = []
            return
        }
        refreshTask = Task { [weak self, selected, client] in
            let (choices, entries) = await client.snapshot(ids: selected, interval: interval)
            guard !Task.isCancelled, let self else { return }
            guard client.authorization == .fullAccess else {
                self.authorization = client.authorization
                self.choices = []
                self.entries = []
                return
            }
            self.choices = choices
            self.entries = entries.filter { selected.contains($0.calendar.id) && $0.overlaps(interval) }
        }
    }

    func add(_ draft: EventDraft, to calendarID: String) async throws {
        guard client.authorization == .fullAccess, writable.contains(where: { $0.id == calendarID }) else {
            throw CalendarAccessError.unavailable
        }
        try await client.add(draft, to: calendarID)
    }
}
