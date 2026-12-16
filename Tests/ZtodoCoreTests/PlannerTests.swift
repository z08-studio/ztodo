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

    @Test func oldTasksStartUnstarredAndClearingAStarRestoresTheOriginalTask() throws {
        let json = #"{"items":[{"id":"11000000-0000-4000-8000-000000000001","title":"Draft","notes":"","steps":[],"rule":"Never"}],"lists":[]}"#
        let old = try JSONDecoder().decode(Planner.self, from: Data(json.utf8))
        var planner = old
        #expect(!planner.items[0].isStarred)
        planner.items[0].isStarred = true
        let data = try JSONEncoder().encode(planner)
        var restored = try JSONDecoder().decode(Planner.self, from: data)
        #expect(restored.items[0].isStarred)
        restored.items[0].isStarred = false
        #expect(restored == old)
    }

    @Test func starredSeriesKeepsPriorityOnItsNextOccurrenceAndReopeningHistoryIsIndependent() throws {
        let today = day(12, 15)
        var task = Todo("Read", day: today)
        task.repeatEvery(.daily, starting: today)
        task.isStarred = true
        let other = Todo("Write")
        var planner = Planner()
        planner.items = [other, task]
        let successor = planner.toggle(task.id, at: date(12, 15), calendar: calendar)
        let next = try #require(successor)
        #expect(planner.prioritizedItems.map(\.id) == [next, other.id, task.id])
        #expect(planner.items[2].day == day(12, 16))
        planner.toggle(task.id, at: date(12, 15), calendar: calendar)
        #expect(planner.items[1].isStarred)
        planner.items[1].isStarred = false
        #expect(planner.items[2].isStarred)
    }

    @Test func timedStepsHaveTheirOwnDatesAndDoNotMoveTheTask() {
        let schedule = Schedule(now: date(12, 14, 16), calendar: calendar)
        var item = Todo("Publish", day: day(12, 25))
        item.steps = [Step("Draft", time: date(12, 14, 17)), Step("Review", time: date(12, 15))]
        var planner = Planner()
        planner.items = [item]
        #expect(item.belongs(to: .tasks, schedule: schedule))
        #expect(!item.belongs(to: .today, schedule: schedule))
        #expect(!item.belongs(to: .week, schedule: schedule))
        #expect(planner.entries(in: .today, schedule: schedule).map(\.title) == ["Draft"])
        #expect(planner.entries(in: .week, schedule: schedule).map(\.title) == ["Draft", "Review"])
        planner.items[0].steps[0].isDone = true
        let week = planner.entries(in: .week, schedule: schedule)
        #expect(week.filter(\.isDone).map(\.title) == ["Draft"])
        #expect(week.map { $0.weekDay(in: schedule) } == [schedule.today, day(12, 15)])
        #expect(planner.items[0].day == day(12, 25))
    }

    @Test func weekUsesLocalBoundaryAndExcludesNextMonday() {
        let schedule = Schedule(now: date(12, 20, 22), calendar: calendar)
        #expect(schedule.includes(day(12, 14), in: .week))
        #expect(schedule.includes(day(12, 20), in: .week))
        #expect(!schedule.includes(day(12, 21), in: .week))
        #expect(!schedule.includes(day(12, 13), in: .week))
        #expect(schedule.defaultDay(in: .today) == schedule.today)
        #expect(schedule.defaultDay(in: .week) == nil)
        #expect(schedule.defaultDay(in: .tasks) == nil)
        #expect(schedule.defaultDay(in: .list(UUID())) == nil)
    }

    @Test func addingToThisWeekNeedsNoDateAndExpiresAtTheWeekBoundary() throws {
        let week = Schedule(now: date(12, 19), calendar: calendar)
        var item = Todo("Design", listID: UUID())
        item.setAddedToWeek(true, in: week)
        let saved = try JSONDecoder().decode(Todo.self, from: JSONEncoder().encode(item))
        #expect(saved == item)
        #expect(saved.day == nil)
        #expect(saved.visibleDay(in: .week, schedule: week) == nil)
        #expect(!saved.belongs(to: .today, schedule: week))
        #expect(saved.belongs(to: .week, schedule: week))
        let sunday = date(12, 20)
        #expect(saved.belongs(to: .week, schedule: Schedule(now: sunday, calendar: calendar)))
        var sundayFirst = calendar
        sundayFirst.firstWeekday = 1
        #expect(!saved.belongs(to: .week, schedule: Schedule(now: sunday, calendar: sundayFirst)))
        #expect(!saved.belongs(to: .week, schedule: Schedule(now: date(12, 21), calendar: calendar)))
        item.setAddedToWeek(false, in: week)
        #expect(!item.belongs(to: .week, schedule: week))
    }

    @Test func weeklyPlanKeepsDatesRepeatsAndStepsUntilExplicitlyRescheduled() {
        let week = Schedule(now: date(12, 14), calendar: calendar)
        var item = Todo("Publish", day: day(12, 25))
        item.repeatEvery(.weekly, starting: week.today)
        item.steps = [Step("Review", time: date(12, 15, 10))]
        let saved = item
        item.setAddedToWeek(true, in: week)
        #expect(item.visibleDay(in: .week, schedule: week) == nil)
        #expect(item.steps[0].day(in: calendar) == day(12, 15))
        item.setAddedToWeek(false, in: week)
        #expect(item == saved)
        item.setAddedToWeek(true, in: week)
        item.schedule(on: week.today)
        #expect(!item.addedToWeek(in: week))
        #expect(item.belongs(to: .today, schedule: week))
        #expect(item.belongs(to: .week, schedule: week))
        #expect(item.rule == .weekly)
        #expect(item.steps == saved.steps)
    }

    @Test func oldStepRecordsLoadWithoutPlanMetadataAndNewPlansRoundTrip() throws {
        let original = Data("""
        {"id":"F70C75EB-84B7-4E4A-B8BE-310C05224D0C","title":"Read","notes":"v1","isDone":false}
        """.utf8)
        var step = try JSONDecoder().decode(Step.self, from: original)
        let week = Schedule(now: date(12, 19), calendar: calendar)
        let next = Schedule(now: date(12, 21), calendar: calendar)
        #expect(step.day(in: calendar) == nil)
        #expect(!step.addedToWeek(in: week))
        step.setAddedToWeek(true, in: week)
        #expect(step.addedToWeek(in: week))
        #expect(!step.addedToWeek(in: next))
        let saved = try JSONDecoder().decode(Step.self, from: JSONEncoder().encode(step))
        #expect(saved == step)
        step.schedule(on: week.today, in: calendar)
        #expect(!step.addedToWeek(in: week))
        var shanghai = calendar
        shanghai.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))
        #expect(step.day(in: shanghai) == week.today)
        step.setTime(date(12, 20, 16), in: calendar)
        #expect(step.day(in: calendar) == day(12, 20))
        step.setTime(nil, in: calendar)
        #expect(step.day(in: calendar) == day(12, 20))
        step.isDone = true
        #expect(try JSONDecoder().decode(Step.self, from: JSONEncoder().encode(step)) == step)
    }

    @Test func candidatesKeepIdenticalStepsSeparateAndSkipCompletedOrAlreadyPlannedEntries() {
        let schedule = Schedule(now: date(12, 15), calendar: calendar)
        var first = Todo("A", day: schedule.today)
        var second = Todo("B")
        let step = Step("Write")
        first.steps = [step, Step("Finished")]
        first.steps[1].isDone = true
        second.steps = [step]
        second.steps[0].setAddedToWeek(true, in: schedule)
        var planner = Planner()
        planner.items = [first, second]
        let a = PlanID(taskID: first.id, stepID: step.id)
        let b = PlanID(taskID: second.id, stepID: step.id)
        let daily = planner.candidates(for: .today, schedule: schedule, query: "write")
        #expect(daily.map(\.id) == [a, b])
        let weekly = planner.candidates(for: .week, schedule: schedule, query: "")
        #expect(weekly.map(\.id) == [a, PlanID(taskID: second.id)])
        #expect(planner.entries(in: .week, schedule: schedule).map(\.id) == [PlanID(taskID: first.id), b])
        #expect(planner.entries(in: .tasks, schedule: schedule).map(\.title) == ["A", "B"])
        planner.toggle(second.id, at: date(12, 15), calendar: calendar)
        #expect(planner.candidates(for: .today, schedule: schedule, query: "write").map(\.id) == [a])
        #expect(planner.entries(in: .week, schedule: schedule).map(\.id) == [PlanID(taskID: first.id)])
        planner.toggle(second.id, at: date(12, 15), calendar: calendar)
        #expect(planner.entries(in: .week, schedule: schedule).last?.id == b)
    }

    @Test func repeatingTasksShiftDatedStepsAndLeaveOneOffWeekSelectionsBehind() throws {
        let schedule = Schedule(now: date(3, 7), calendar: calendar)
        var task = Todo("Report", day: schedule.today)
        task.repeatEvery(.weekly, starting: schedule.today)
        task.steps = [Step("Review"), Step("Send")]
        task.steps[0].schedule(on: day(3, 6), in: calendar)
        task.steps[0].isDone = true
        task.steps[1].setAddedToWeek(true, in: schedule)
        var planner = Planner()
        planner.items = [task]
        planner.toggle(task.id, at: date(3, 7), calendar: calendar)
        let copy = try #require(planner.items.last)
        #expect(copy.day == day(3, 14))
        #expect(copy.steps[0].day(in: calendar) == day(3, 13))
        #expect(!copy.steps[0].isDone)
        #expect(copy.steps[0].completedAt == nil)
        #expect(!copy.steps[1].addedToWeek(in: schedule))
        let week = planner.entries(in: .week, schedule: schedule)
        #expect(week.map(\.title) == ["Report", "Review"])
        #expect(week.allSatisfy { $0.isDone })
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
