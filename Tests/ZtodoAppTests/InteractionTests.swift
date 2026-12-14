import CoreGraphics
import EventKit
import Foundation
import Testing
import ZtodoCore
@testable import Ztodo

private actor FakeCalendarService: CalendarService {
    nonisolated let authorization: EKAuthorizationStatus
    private(set) var writes = [String]()
    private(set) var reads = [Set<String>]()
    private(set) var prompts = 0

    init(_ authorization: EKAuthorizationStatus) { self.authorization = authorization }

    func request() async throws -> Bool {
        prompts += 1
        return authorization == .fullAccess
    }

    func snapshot(ids: Set<String>, interval: DateInterval) -> ([CalendarChoice], [AgendaEntry]) {
        reads.append(ids)
        let color = CGColor(gray: 0.5, alpha: 1)
        let choices = [
            CalendarChoice(id: "g", source: "Google", name: "Home", color: color, writable: true),
            CalendarChoice(id: "e", source: "Exchange", name: "Work", color: color, writable: true),
            CalendarChoice(id: "s", source: "Exchange", name: "Shared", color: color, writable: false)
        ]
        let events = choices.enumerated().map { i, choice in
            AgendaEntry(id: i, title: choice.name, start: interval.start,
                        end: interval.start.addingTimeInterval(1800), allDay: false, calendar: choice)
        }
        return (choices, events)
    }

    func add(_ draft: EventDraft, to id: String) {
        writes.append(id)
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
        let choice = CalendarChoice(id: "1", source: "Google", name: "Test",
                                    color: CGColor(gray: 1, alpha: 1), writable: true)
        func appears(_ start: Double, _ end: Double) -> Bool {
            AgendaEntry(id: 1, title: "Meeting", start: now.addingTimeInterval(start),
                        end: now.addingTimeInterval(end), allDay: false, calendar: choice).overlaps(interval)
        }
        #expect(!appears(-60, 0))
        #expect(appears(-60, 10))
        #expect(appears(0, 0))
        #expect(appears(3599, 3601))
        #expect(!appears(3600, 7200))
    }

    @Test @MainActor func deniedCalendarAccessIsPassive() async throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let service = FakeCalendarService(.denied)
        let model = Calendars(client: service, defaults: defaults)
        model.refresh(for: DateInterval(start: Date(), duration: 3600))
        await model.refreshTask?.value
        #expect(!model.allowed)
        #expect(model.entries.isEmpty)
        #expect(await service.reads.isEmpty)
        #expect(await service.writes.isEmpty)
        #expect(await service.prompts == 0)
    }

    @Test @MainActor func calendarSelectionAndWriteBoundaries() async throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let service = FakeCalendarService(.fullAccess)
        let model = Calendars(client: service, defaults: defaults)
        let week = Schedule(now: Date(), calendar: Calendar(identifier: .gregorian)).week
        model.refresh(for: week)
        await model.refreshTask?.value
        #expect(model.choices.count == 3)
        #expect(model.entries.isEmpty)
        for id in ["g", "s", "e"] { model.select(id, enabled: true, for: week) }
        await model.refreshTask?.value
        #expect(model.entries.count == 3)
        #expect(await service.reads.last == Set(["g", "s", "e"]))
        #expect(model.writable.map(\.id) == ["g", "e"])
        model.select("g", enabled: false, for: week)
        #expect(model.entries.map(\.title) == ["Work", "Shared"])
        await model.refreshTask?.value
        let reloaded = Calendars(client: service, defaults: defaults)
        #expect(reloaded.selected == ["e", "s"])
        let draft = EventDraft(title: "Copy", date: Date(), allDay: false, calendar: .current)
        for forbidden in ["g", "s", "unknown"] {
            do {
                try await model.add(draft, to: forbidden)
                Issue.record("Unexpected write to \(forbidden)")
            } catch CalendarAccessError.unavailable {}
        }
        #expect(await service.writes.isEmpty)
        try await model.add(draft, to: "e")
        #expect(await service.writes == ["e"])
    }
}
