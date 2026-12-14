import CoreGraphics
import Foundation
import Testing
@testable import ZtodoCore

struct PlannerTests {
    private var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        result.firstWeekday = 2
        return result
    }
    private func date(_ month: Int, _ day: Int, _ hour: Int = 0, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }
    private func day(_ month: Int, _ day: Int, year: Int = 2026) -> Day {
        Day(date(month, day, year: year), in: calendar)
    }

    @Test func scheduledStepSurfacesTaskOnlyOnce() {
        let schedule = Schedule(now: date(12, 14, 16), calendar: calendar)
        var item = Todo("Publish", day: day(12, 25))
        #expect(item.belongs(to: .tasks, schedule: schedule))
        #expect(!item.belongs(to: .today, schedule: schedule))
        item.steps = [Step("Draft", time: date(12, 14, 17)), Step("Review", time: date(12, 15))]
        #expect(item.belongs(to: .today, schedule: schedule))
        #expect(item.visibleDay(in: .week, schedule: schedule) == schedule.today)
        item.steps[0].isDone = true
        #expect(!item.belongs(to: .today, schedule: schedule))
        #expect(item.visibleDay(in: .week, schedule: schedule) == day(12, 15))
    }

    @Test func weekUsesLocalBoundaryAndExcludesNextMonday() {
        let schedule = Schedule(now: date(12, 20, 22), calendar: calendar)
        #expect(schedule.includes(day(12, 14), in: .week))
        #expect(schedule.includes(day(12, 20), in: .week))
        #expect(!schedule.includes(day(12, 21), in: .week))
        #expect(!schedule.includes(day(12, 13), in: .week))
        #expect(schedule.defaultDay(in: .week) == schedule.today)
        #expect(schedule.defaultDay(in: .tasks) == nil)
        #expect(schedule.defaultDay(in: .list(UUID())) == nil)
    }

    @Test func dateOnlySurvivesTimeZoneChange() {
        var shanghai = calendar
        shanghai.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let original = day(12, 14)
        #expect(Day(original.start(in: shanghai), in: shanghai) == original)
        #expect(original.start(in: shanghai) != original.start(in: calendar))
    }

    @Test func listRemovalPreservesTasks() {
        var planner = Planner()
        let list = TaskList(name: "Studio")
        planner.lists.append(list)
        planner.items.append(Todo("Design", listID: list.id, day: day(12, 14)))
        #expect(planner.items[0].belongs(to: .list(list.id), schedule: Schedule(now: Date(), calendar: calendar)))
        planner.removeList(list.id)
        #expect(planner.lists.isEmpty)
        #expect(planner.items.count == 1)
        #expect(planner.items[0].listID == nil)
        #expect(planner.items[0].day == day(12, 14))
    }

    @Test func reorderIsStableInBothDirectionsAndPreservesData() {
        var item = Todo("Prepare")
        var step = Step("A", time: date(12, 14, 13))
        step.notes = "一条笔记"
        item.steps = [step, Step("B"), Step("C")]
        item.moveStep(step.id, to: 2)
        #expect(item.steps.map(\.title) == ["B", "C", "A"])
        #expect(item.steps.last == step)
        item.moveStep(step.id, to: 0)
        item.moveStep(UUID(), to: 2)
        item.moveStep(step.id, to: 5)
        #expect(item.steps.first == step)
        #expect(item.matches("笔记"))
    }

    @Test func repeatingTaskResetsStepsAndPreservesWallClockThroughDST() throws {
        var planner = Planner()
        var item = Todo("Walk", listID: UUID(), day: day(3, 7))
        item.repeatEvery(.daily, starting: day(3, 7))
        item.notes = "Park"
        item.steps = [Step("Pack", time: date(3, 7, 10))]
        item.steps[0].notes = "Water"
        item.steps[0].isDone = true
        planner.items = [item]
        let successor = planner.toggle(item.id, at: date(3, 7, 18), calendar: calendar)
        let id = try #require(successor)
        let next = try #require(planner.items.last)
        #expect(next.id == id)
        #expect(next.id != item.id)
        #expect(next.rule == .daily)
        #expect(next.day == day(3, 8))
        #expect(next.notes == "Park")
        #expect(next.listID == item.listID)
        #expect(next.steps[0].id != item.steps[0].id)
        #expect(!next.steps[0].isDone)
        #expect(next.steps[0].time == date(3, 8, 10))
        #expect(next.steps[0].notes == "Water")
        #expect(planner.items[0].isDone)
        planner.toggle(item.id, at: date(3, 7), calendar: calendar)
        planner.toggle(item.id, at: date(3, 7), calendar: calendar)
        #expect(planner.items.count == 2)
    }

    @Test func handlesLateAndEarlyCompletionAndWeekends() {
        let friday = day(12, 18)
        #expect(RepeatRule.weekdays.next(after: friday, completed: friday, anchor: friday, in: calendar) == day(12, 21))
        #expect(RepeatRule.weekly.next(after: friday, completed: day(12, 26), anchor: friday, in: calendar)
            == day(1, 1, year: 2027))
        #expect(RepeatRule.daily.next(after: friday, completed: day(12, 14), anchor: friday, in: calendar)
            == day(12, 19))
        var item = Todo("Read")
        item.repeatEvery(.daily, starting: friday)
        #expect(item.day == friday)
        item.schedule(on: nil)
        #expect(item.rule == .never)
    }

    @Test func monthlyAndLeapYearAnchor() {
        var item = Todo("Report", day: day(1, 31))
        item.repeatEvery(.monthly, starting: day(1, 1))
        var planner = Planner()
        planner.items = [item]
        planner.toggle(item.id, at: date(1, 31), calendar: calendar)
        #expect(planner.items[1].day == day(2, 28))
        planner.toggle(planner.items[1].id, at: date(2, 28), calendar: calendar)
        #expect(planner.items[2].day == day(3, 31))
        let leap = day(2, 29, year: 2024)
        #expect(RepeatRule.yearly.next(after: leap, completed: day(3, 1, year: 2027),
                                       anchor: leap, in: calendar) == day(2, 29, year: 2028))
    }

    @Test func storageRoundTripAndInvalidData() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = Storage(url: folder.appendingPathComponent("tasks.json"))
        #expect(try file.load() == Planner())
        var planner = Planner()
        planner.lists = [TaskList(name: "Personal")]
        var item = Todo("Read", listID: planner.lists[0].id, day: day(3, 1))
        item.notes = "Notes"
        item.steps = [Step("Find book", time: date(3, 1, 9)), Step("Read")]
        item.steps[1].notes = "Details"
        item.moveStep(item.steps[0].id, to: 1)
        planner.items = [item]
        try file.save(planner)
        #expect(try file.load() == planner)
        planner.items.append(item)
        try file.save(planner)
        #expect(throws: CocoaError.self) { try file.load() }
        let invalid = Data("{".utf8)
        try invalid.write(to: file.url)
        #expect(throws: DecodingError.self) { try file.load() }
        #expect(try Data(contentsOf: file.url) == invalid)
    }

    @Test func invalidDayIsRejectedOnLoad() {
        let invalid = Data(#"{"year":2026,"month":2,"day":29}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(Day.self, from: invalid) }
    }

    @Test func matchesZdraftGeometry() {
        #expect(WindowLayout.defaultSize(visible: CGSize(width: 1440, height: 900)) == CGSize(width: 850, height: 497))
        #expect(WindowLayout.defaultSize(visible: CGSize(width: 1024, height: 600)) == WindowLayout.minimum)
    }
}
