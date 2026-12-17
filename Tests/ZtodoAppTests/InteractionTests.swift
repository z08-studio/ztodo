import CoreGraphics
import Foundation
import Testing
import ZtodoCore
@testable import Ztodo

private let googleID = "123-ztodo.apps.googleusercontent.com"
private let outlookID = "44444444-1111-2222-3333-444444444444"
private let google = CalendarAccount(provider: .google, clientID: googleID, subject: "1", name: "Home")
private let outlook = CalendarAccount(provider: .outlook, clientID: outlookID, subject: "1", name: "Work")

private actor FakeCalendarService: CalendarService {
    private(set) var writes = [String]()
    private(set) var reads = [String]()
    private(set) var prompts = 0
    private(set) var removed = [String]()
    private var failing: String?
    private var duringDisconnect: (@MainActor @Sendable () -> Void)?

    func onDisconnect(_ action: @escaping @MainActor @Sendable () -> Void) {
        duringDisconnect = action
    }

    func fail(_ account: CalendarAccount) { failing = account.id }

    func connect(_ login: CalendarLogin, callback: URL) -> CalendarAccount {
        prompts += 1
        let account = login.provider == .google ? google : outlook
        return CalendarAccount(provider: account.provider, clientID: account.clientID, subject: "1", name: account.name,
                               canExport: login.authorization.requestsWrite)
    }

    func disconnect(_ account: CalendarAccount) async -> CalendarDisconnectResult {
        let action = duringDisconnect
        duringDisconnect = nil
        await action?()
        removed.append(account.id)
        return .removed
    }

    func calendars(for account: CalendarAccount) throws -> [CalendarChoice] {
        guard account.id != failing else { throw CalendarAccessError.signIn }
        let color = CGColor(gray: 0.5, alpha: 1)
        var choices = [CalendarChoice(account: account, remoteID: "main", name: account.name,
                                      color: color, writable: true)]
        if account.id == outlook.id {
            choices.append(CalendarChoice(account: account, remoteID: "shared", name: "Shared",
                                          color: color, writable: false))
        }
        return choices
    }

    func events(in calendar: CalendarChoice, interval: DateInterval) -> [AgendaEntry] {
        reads.append(calendar.id)
        return [AgendaEntry(id: calendar.id, title: calendar.name, start: interval.start,
                            end: interval.start.addingTimeInterval(1800), allDay: false, calendar: calendar)]
    }

    func add(_ draft: EventDraft, to calendar: CalendarChoice) {
        writes.append(calendar.id)
    }
}

struct InteractionTests {
    @Test func dragUsesRealRowHeightsAndRejectsInvalidDrops() {
        var item = Todo("Edit")
        item.steps = [Step("Outline"), Step("Review"), Step("Publish")]
        let steps = item.steps
        let frames = [
            steps[0].id: CGRect(x: 0, y: 0, width: 300, height: 30),
            steps[1].id: CGRect(x: 0, y: 32, width: 300, height: 106),
            steps[2].id: CGRect(x: 0, y: 140, width: 300, height: 30)
        ]
        func drag(_ i: Int, _ y: Double, x: Double = 12) -> StepDrag {
            StepDrag(taskID: item.id, stepID: steps[i].id, location: CGPoint(x: x, y: y))
        }
        #expect(drag(1, 8).destination(in: item, frames: frames) == StepDestination(target: steps[0].id, after: false))
        #expect(drag(2, 122).destination(in: item, frames: frames) == StepDestination(target: steps[1].id, after: false))
        #expect(drag(0, 178).destination(in: item, frames: frames) == StepDestination(target: steps[2].id, after: true))
        #expect(drag(0, 5).destination(in: item, frames: frames) == nil)
        #expect(drag(0, 150, x: 450).destination(in: item, frames: frames) == nil)
        #expect(drag(0, 210).destination(in: item, frames: frames) == nil)
        let move = drag(0, 162)
        var other = item
        other.id = UUID()
        #expect(move.destination(in: other, frames: frames) == nil)
        item.steps.removeFirst()
        #expect(move.destination(in: item, frames: frames) == nil)
    }

    @Test func exportDatesRespectDSTAndStepDuration() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let date = try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 17)))
        let task = EventDraft(title: "Task", date: date, allDay: true, calendar: cal)
        #expect(task.start == cal.startOfDay(for: date))
        #expect(task.end.timeIntervalSince(task.start) == 23 * 3600)
        let step = EventDraft(title: "Step", date: date, allDay: false, calendar: cal)
        #expect(step.start == date)
        #expect(step.end.timeIntervalSince(date) == 1800)
    }

    @Test func eventsRespectMidnightBoundaries() {
        let now = Date()
        let interval = DateInterval(start: now, duration: 3600)
        let choice = CalendarChoice(account: google, remoteID: "1", name: "Test",
                                    color: CGColor(gray: 1, alpha: 1), writable: true)
        func appears(_ start: Double, _ end: Double) -> Bool {
            AgendaEntry(id: "1", title: "Meeting", start: now.addingTimeInterval(start),
                        end: now.addingTimeInterval(end), allDay: false, calendar: choice).overlaps(interval)
        }
        #expect(!appears(-60, 0))
        #expect(appears(-60, 10))
        #expect(appears(0, 0))
        #expect(appears(3599, 3601))
        #expect(!appears(3600, 7200))
    }

    @Test @MainActor func localTasksNeverPromptForCalendarAccess() async throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(["old-apple-id"], forKey: "calendars")
        let service = FakeCalendarService()
        let model = Calendars(client: service, defaults: defaults)
        let week = DateInterval(start: Date(), duration: 3600)
        model.refresh(for: week)
        #expect(model.accounts.isEmpty)
        #expect(model.selected.isEmpty)
        #expect(model.refreshTask == nil)
        model.configure(.google, clientID: "invalid")
        #expect(model.clientIDs[.google] == nil)
        model.configure(.google, clientID: googleID)
        await model.connect(.connect(.google), for: week) { _, _ in throw CancellationError() }
        #expect(model.error == nil)
        #expect(model.connecting == nil)
        #expect(await service.reads.isEmpty)
        #expect(await service.writes.isEmpty)
        #expect(await service.prompts == 0)
    }

    @Test @MainActor func changingBundledClientOnlyAffectsNewConnections() throws {
        let fixture = try WorkspaceFixture()
        let defaults = fixture.defaults
        let key = CalendarProvider.google.clientIDKey
        defaults.set(try JSONEncoder().encode([google]), forKey: "calendarAccounts")
        let bundled = "123-new.apps.googleusercontent.com"
        let service = FakeCalendarService()
        let model = Calendars(client: service, defaults: defaults, bundleInfo: [key: bundled])
        let current = try #require(model.clientIDs[.google])
        #expect(try CalendarLogin(.connect(.google), clientID: current).clientID == bundled)
        #expect(try CalendarLogin(.reconnect(google), clientID: current).clientID == googleID)
        #expect(try CalendarLogin(.export(google), clientID: current).clientID == googleID)

        let fallback = Calendars(client: service, defaults: defaults, bundleInfo: [key: "invalid"])
        #expect(fallback.clientIDs[.google] == googleID)
        let custom = "123-local.apps.googleusercontent.com"
        defaults.set(custom, forKey: key)
        let overridden = Calendars(client: service, defaults: defaults, bundleInfo: [key: bundled])
        #expect(overridden.clientIDs[.google] == custom)
    }

    @Test @MainActor func calendarSelectionAndWriteBoundaries() async throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let service = FakeCalendarService()
        let model = Calendars(client: service, defaults: defaults)
        let week = Schedule(now: Date(), calendar: Calendar(identifier: .gregorian)).week
        model.configure(.google, clientID: googleID)
        model.configure(.outlook, clientID: outlookID)
        for provider in [CalendarProvider.google, .outlook, .google] {
            await model.connect(.connect(provider), for: week) { url, _ in url }
        }
        await model.refreshTask?.value
        #expect(model.accounts == [google, outlook])
        #expect(model.choices.count == 3)
        #expect(model.entries.isEmpty)
        #expect(await service.reads.isEmpty)

        let g = google.calendarPrefix + "main"
        let e = outlook.calendarPrefix + "main"
        let shared = outlook.calendarPrefix + "shared"
        for id in [g, shared, e] { model.select(id, enabled: true, for: week) }
        await model.refreshTask?.value
        #expect(model.entries.count == 3)
        #expect(Set(await service.reads) == Set([g, e, shared]))
        #expect(model.exportDestinations.map(\.id) == [g, e])
        #expect(model.writable.isEmpty)
        model.select(g, enabled: false, for: week)
        #expect(model.entries.map(\.title) == ["Work", "Shared"])
        await model.refreshTask?.value
        let reloaded = Calendars(client: service, defaults: defaults)
        #expect(reloaded.accounts == [google, outlook])
        #expect(reloaded.clientIDs[.google] == googleID)
        #expect(reloaded.selected == [e, shared])
        let draft = EventDraft(title: "Copy", date: Date(), allDay: false, calendar: .current)
        for forbidden in [g, e, shared, "unknown"] {
            do {
                try await model.add(draft, to: forbidden)
                Issue.record("Unexpected write to \(forbidden)")
            } catch CalendarAccessError.unavailable {}
        }
        do {
            try await model.requestExportAccess(to: e, for: week) { _, _ in throw CancellationError() }
            Issue.record("A canceled grant should not allow writing")
        } catch is CancellationError {}
        #expect(model.writable.isEmpty)
        #expect(model.entries.count == 2)
        try await model.requestExportAccess(to: e, for: week) { url, _ in url }
        #expect(model.writable.map(\.id) == [e])
        let authorized = Calendars(client: service, defaults: defaults)
        #expect(authorized.accounts.filter(\.canExport).map(\.id) == [outlook.id])
        #expect(await service.writes.isEmpty)
        try await model.add(draft, to: e)
        #expect(await service.writes == [e])

        await service.fail(google)
        model.select(g, enabled: true, for: week)
        await model.refreshTask?.value
        #expect(model.accountErrors[google.id] != nil)
        #expect(model.entries.count == 2)
        // A week can roll over while the credential is being removed.
        let nextWeek = DateInterval(start: week.end, duration: week.duration)
        await service.onDisconnect { model.refresh(for: nextWeek) }
        await model.disconnect(google, for: week)
        await model.refreshTask?.value
        #expect(await service.removed == [google.id])
        #expect(model.accountErrors.isEmpty)
        #expect(model.selected == [e, shared])
        #expect(model.entries.map(\.start) == [nextWeek.start, nextWeek.start])
        await model.disconnect(outlook, for: nextWeek)
        #expect(model.entries.isEmpty)
        #expect(model.writable.isEmpty)
        #expect(Calendars(client: service, defaults: defaults).accounts.isEmpty)
    }
}
