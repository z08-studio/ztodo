import CoreGraphics
import Foundation
import Testing
import ZtodoCore
@testable import Ztodo

struct WeekBoardTests {
    @Test func boardFitsWholeColumnsAlongsideTheInspector() {
        for (available, expected) in [(240, 1), (440, 2), (1053, 6), (1534, 8)] {
            let layout = WeekBoardLayout(available: CGFloat(available), columnCount: 8)
            #expect(8 - layout.lastStart == expected)
            #expect(layout.width >= 164)
            let content = CGFloat(expected) * layout.width + CGFloat(expected - 1) * WeekBoardLayout.gap
            #expect(abs(content + 2 * WeekBoardLayout.margin - CGFloat(available)) < 0.001)
        }
    }

    @Test func dropTargetsRespectHorizontalScrollAndViewportEdges() {
        let layout = WeekBoardLayout(available: 440, columnCount: 8)
        let stride = layout.width + WeekBoardLayout.gap
        let frame = CGRect(x: -2 * stride, y: 0, width: 8 * stride - WeekBoardLayout.gap, height: 500)
        #expect(layout.destination(at: CGPoint(x: 20, y: 35), content: frame) == 2)
        #expect(layout.destination(at: CGPoint(x: 350, y: 498), content: frame) == 3)
        #expect(layout.destination(at: CGPoint(x: -25, y: 245), content: frame) == nil)
        #expect(layout.destination(at: CGPoint(x: 417, y: 260), content: frame) == nil)
        #expect(layout.destination(at: CGPoint(x: 300, y: 501), content: frame) == nil)
    }

    @Test func columnsRespectWeekStartAndDaylightSaving() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let sunday = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 11)))
        for start in [1, 2] {
            calendar.firstWeekday = start
            let schedule = Schedule(now: sunday, calendar: calendar)
            let columns = WeekColumn.group(schedule: schedule, open: [])
            let days = columns.compactMap(\.day)
            #expect(columns.count == 8)
            #expect(columns[0].day == nil)
            #expect(Set(days).count == 7)
            #expect(days.map(\.day) == (start == 1 ? [1, 2, 3, 4, 5, 6, 7] : [26, 27, 28, 29, 30, 31, 1]))
            #expect(days.allSatisfy { schedule.includes($0, in: .week) })
        }
    }

    @Test func boardAndListUseTheSameOrderAndShowEachTaskOnce() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        let schedule = Schedule(now: Date(), calendar: calendar)
        let monday = schedule.week.start
        let thursday = try #require(calendar.date(byAdding: .day, value: 3, to: monday))
        let first = Todo("First", day: Day(monday, in: calendar))
        var second = Todo("Second", day: Day(thursday, in: calendar))
        second.steps = [Step("Early step", time: monday)]
        second.setAddedToWeek(true, in: schedule)
        var flexible = Todo("Any day")
        flexible.setAddedToWeek(true, in: schedule)
        var planner = Planner()
        planner.items = [Todo("Finished", day: Day(thursday, in: calendar))]
        planner.toggle(planner.items[0].id, at: thursday, calendar: calendar)
        planner.items += [first, flexible, second]
        let entries = planner.entries(in: .week, schedule: schedule)
        let open = entries.filter { !$0.isDone }
        let list = WeekColumn.group(schedule: schedule, open: open)
        let board = WeekColumn.group(schedule: schedule, open: open, done: entries.filter(\.isDone))
        #expect(list.map(\.open) == board.map(\.open))
        #expect(board[0].open == [PlanEntry(flexible)])
        #expect(board[1].open == [PlanEntry(first), PlanEntry(second, step: second.steps[0])])
        #expect(board[4].open == [PlanEntry(second)])
        #expect(board.flatMap(\.open).count == 4)
        #expect(board[4].done == [PlanEntry(planner.items[0])])
        #expect(board.flatMap(\.done) == entries.filter(\.isDone))
    }

    @Test func eventsSpanningTheWeekBoundaryAppearOnceOnTheFirstDay() {
        let schedule = Schedule(now: Date(), calendar: .current)
        let account = CalendarAccount(provider: .google, clientID: "test", subject: "1", name: "Test")
        let calendar = CalendarChoice(account: account, remoteID: "1", name: "Team",
                                      color: CGColor(gray: 0, alpha: 1), writable: false)
        let event = AgendaEntry(id: "1", title: "Offsite", start: schedule.week.start.addingTimeInterval(-3600),
                                end: schedule.week.start.addingTimeInterval(100000), allDay: false, calendar: calendar)
        let board = WeekColumn.group(schedule: schedule, open: [], events: [event])
        #expect(board[1].events.map(\.id) == [event.id])
        #expect(board.flatMap(\.events).count == 1)
    }

    @Test @MainActor func draggingMovesTheSameTaskBetweenDatesAndAnyDay() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let workspace = Workspace(storage: Storage(url: folder.appending(path: "test.json")))
        workspace.select(.week)
        let schedule = workspace.schedule
        let days = WeekColumn.group(schedule: schedule, open: []).compactMap(\.day)
        var task = Todo("Plan")
        task.notes = "Notes"
        task.steps = [Step("Unscheduled")]
        task.setAddedToWeek(true, in: schedule)
        workspace.planner.items = [task]
        workspace.selectedTaskID = task.id

        #expect(workspace.moveWeekEntry(PlanID(taskID: task.id), to: days[0]))
        #expect(!workspace.planner.items[0].addedToWeek(in: schedule))
        #expect(workspace.moveWeekEntry(PlanID(taskID: task.id), to: days[6]))
        #expect(workspace.planner.items[0].day == days[6])
        #expect(workspace.moveWeekEntry(PlanID(taskID: task.id), to: nil))
        #expect(workspace.selectedTaskID == task.id)
        #expect(workspace.planner.items == [task])
        #expect(!workspace.moveWeekEntry(PlanID(taskID: task.id), to: nil))
        #expect(workspace.flush())
        #expect(try workspace.storage.load().items == [task])
    }

    @Test @MainActor func invalidDropsDoNotClearRepeatsOrOverrideSteps() {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let workspace = Workspace(storage: Storage(url: folder.appending(path: "test.json")))
        workspace.select(.week)
        let schedule = workspace.schedule
        let days = WeekColumn.group(schedule: schedule, open: []).compactMap(\.day)
        var repeated = Todo("Weekly", day: days[1])
        repeated.repeatEvery(.weekly, starting: schedule.today)
        var timed = Todo("Call", day: days[5])
        timed.steps = [Step("Review", time: days[2].start(in: schedule.calendar))]
        let outside = Todo("Next week", day: Day(schedule.week.end, in: schedule.calendar))
        let finished = Todo("Done", day: days[3])
        workspace.planner.items = [repeated, timed, outside, finished]
        workspace.toggle(finished)
        let original = workspace.planner
        #expect(!workspace.moveWeekEntry(PlanID(taskID: repeated.id), to: nil))
        #expect(!workspace.moveWeekEntry(PlanID(taskID: repeated.id), to: outside.day))
        #expect(!workspace.moveWeekEntry(PlanID(taskID: outside.id), to: days[3]))
        #expect(!workspace.moveWeekEntry(PlanID(taskID: finished.id), to: days[0]))
        #expect(!workspace.moveWeekEntry(PlanID(taskID: UUID()), to: days[0]))
        #expect(workspace.planner == original)
        #expect(workspace.moveWeekEntry(PlanID(taskID: repeated.id), to: days[0]))
        #expect(workspace.planner.items[0].rule == .weekly)
        #expect(workspace.moveWeekEntry(PlanID(taskID: timed.id), to: days[4]))
        #expect(workspace.moveWeekEntry(PlanID(taskID: timed.id), to: nil))
        #expect(workspace.moveWeekEntry(PlanID(taskID: timed.id), to: days[1]))
        #expect(workspace.planner.items[1].steps == timed.steps)
        #expect(workspace.flush())
    }
}
