import Foundation
import Testing
import ZtodoCore
@testable import Ztodo

struct RepeatDraftTests {
    private var schedule: Schedule {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        calendar.firstWeekday = 2
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12))!
        return Schedule(now: now, calendar: calendar)
    }

    @Test func weeklyReplacesTheDefaultDayAndMultipleDaysAreOptIn() {
        let task = Todo("Report", day: schedule.today)
        var draft = RepeatDraft(task: task, schedule: schedule)
        #expect(draft.preview.isEmpty)
        draft.rule = .weekly
        #expect(draft.orderedDays == [2, 3, 4, 5, 6, 7, 1])
        #expect(draft.selectedDays == [3])
        draft.chooseWeekday(6)
        #expect(draft.selectedDays == [6])
        #expect(draft.preview.map(\.day) == [18, 25, 1])
        #expect(draft.recurrence?.summary(in: schedule.calendar) == "Weekly · Fri")
        draft.allowMultiple(true)
        draft.chooseWeekday(2)
        draft.interval = 2
        #expect(draft.preview.map(\.day) == [18, 28, 1])
        #expect(draft.recurrence?.summary(in: schedule.calendar) == "Every 2 weeks · Mon, Fri")
        draft.allowMultiple(false)
        #expect(draft.selectedDays == [2])
        #expect(task.rule == .never)
        #expect(task.day == schedule.today)
    }

    @Test func weekdaysCanBeAdjustedToACustomWorkWeek() {
        var draft = RepeatDraft(task: Todo("Review"), schedule: schedule)
        draft.rule = .weekdays
        #expect(draft.selectedDays == [2, 3, 4, 5, 6])
        draft.chooseWeekday(6)
        #expect(draft.rule == .weekly)
        #expect(draft.multipleDays)
        #expect(draft.selectedDays == [2, 3, 4, 5])
        draft.chooseWeekday(7)
        #expect(draft.preview.map(\.day) == [15, 16, 17])
        for day in 2...7 { if draft.selectedDays.contains(day) { draft.chooseWeekday(day) } }
        #expect(draft.selectedDays.count == 1)
    }

    @Test func previewMatchesSavedPatternAndSubsequentCompletions() throws {
        let calendar = schedule.calendar
        for rule in [Recurrence(.monthlyDay(31)), Recurrence(.monthlyLastDay),
                     Recurrence(.monthlyWeekday(ordinal: -1, weekday: 6), interval: 2),
                     Recurrence(.yearly(month: 2, day: 29)), Recurrence(.weekly(days: [2, 6], weekStart: 2), interval: 2)] {
            var task = Todo("Prepare")
            task.setRecurrence(rule, starting: schedule.today, in: calendar)
            let draft = RepeatDraft(task: task, schedule: schedule)
            #expect(!draft.hasChanges)
            #expect(draft.recurrence == rule)
            var planner = Planner()
            planner.items = [task]
            for date in draft.preview {
                let current = try #require(planner.items.last)
                #expect(current.day == date)
                planner.toggle(current.id, at: date.start(in: calendar), calendar: calendar)
            }
            #expect(planner.items.count == 4)
        }
    }

    @Test func aOneOffDateDoesNotResetTheOriginalBiweeklyPreview() {
        let calendar = schedule.calendar
        var task = Todo("Review")
        task.setRecurrence(Recurrence(.weekly(days: [6], weekStart: 2), interval: 2),
                           starting: schedule.today, in: calendar)
        let saturday = calendar.date(byAdding: .day, value: 4, to: schedule.todayInterval.start)!
        task.schedule(on: Day(saturday, in: calendar))
        let draft = RepeatDraft(task: task, schedule: schedule)
        #expect(draft.preview.map(\.day) == [19, 1, 15])
        #expect(!draft.hasChanges)
    }

    @Test func shortenedMonthsUseReadableNamesAndKeepTheRequestedDate() {
        var draft = RepeatDraft(task: Todo("Anniversary"), schedule: schedule)
        draft.rule = .yearly
        draft.yearMonth = 2
        draft.yearDay = 31
        #expect(draft.recurrence?.summary(in: schedule.calendar) == "Yearly · Feb 29")
        #expect(draft.preview.map(\.day) == [28, 29, 28])
        draft.rule = .monthly
        draft.monthMode = .weekday
        draft.monthlyWeekday = 6
        draft.ordinal = -1
        #expect(draft.recurrence?.summary(in: schedule.calendar) == "Monthly · Last Fri")
    }
}
