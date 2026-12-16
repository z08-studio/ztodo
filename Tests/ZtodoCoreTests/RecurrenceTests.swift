import Foundation
import Testing
@testable import ZtodoCore

struct RecurrenceTests {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        cal.firstWeekday = 2
        return cal
    }

    private func day(_ month: Int, _ day: Int, year: Int = 2026) -> Day {
        Day(calendar.date(from: DateComponents(year: year, month: month, day: day))!, in: calendar)
    }

    @Test func weeklyStartsOnTheChosenDayAndKeepsTheRuleAfterRescheduling() throws {
        let tuesday = day(12, 15)
        let friday = day(12, 18)
        let weekly = Recurrence(.weekly(days: [6], weekStart: 2))
        var task = Todo("Share update", day: tuesday)
        task.setAddedToWeek(true, in: Schedule(now: tuesday.start(in: calendar), calendar: calendar))
        let changed = task.setRecurrence(weekly, starting: tuesday, in: calendar)
        #expect(changed)
        #expect(task.day == friday)
        #expect(weekly.first(onOrAfter: friday, in: calendar) == friday)
        #expect(!task.addedToWeek(in: Schedule(now: tuesday.start(in: calendar), calendar: calendar)))
        task.schedule(on: day(12, 19))
        var planner = Planner()
        planner.items = [task]
        let next = planner.toggle(task.id, at: day(12, 19).start(in: calendar), calendar: calendar)
        let id = try #require(next)
        #expect(planner.items[0].rule == .never)
        #expect(planner.items[1].id == id)
        #expect(planner.items[1].day == day(12, 25))
        #expect(planner.items[1].recurrence(in: calendar) == weekly)
        planner.toggle(task.id, at: day(12, 19).start(in: calendar), calendar: calendar)
        planner.toggle(task.id, at: day(12, 20).start(in: calendar), calendar: calendar)
        #expect(planner.items.count == 2)
        planner.items[1].schedule(on: nil)
        #expect(planner.items[1].rule == .never)
        #expect(planner.items[1].recurrence(in: calendar) == nil)
    }

    @Test func multipleDaysStayWithinEligibleWeeksEvenAcrossAYearBoundary() {
        let rule = Recurrence(.weekly(days: [2, 5], weekStart: 2), interval: 2)
        let first = day(12, 17)
        #expect(rule.first(onOrAfter: day(12, 15), in: calendar) == first)
        let second = day(12, 28)
        #expect(rule.next(after: first, completed: first, anchor: first, in: calendar) == second)
        #expect(rule.next(after: second, completed: day(12, 27), anchor: first, in: calendar) == day(12, 31))
        #expect(rule.next(after: first, completed: day(1, 4, year: 2027), anchor: first, in: calendar)
                == day(1, 11, year: 2027))
        let weekends = Recurrence(.weekly(days: [1, 7], weekStart: 1), interval: 2)
        let saturday = day(12, 19)
        #expect(weekends.next(after: saturday, completed: saturday, anchor: saturday, in: calendar) == day(12, 27))
    }

    @Test func skippedDaysAndDaylightSavingRespectTheOriginalCadence() {
        let first = day(3, 6)
        let everyThree = Recurrence(.daily, interval: 3)
        #expect(everyThree.next(after: first, completed: first, anchor: first, in: calendar) == day(3, 9))
        #expect(everyThree.next(after: first, completed: day(3, 10), anchor: first, in: calendar) == day(3, 12))
        let weekdays = Recurrence(.weekdays)
        #expect(weekdays.first(onOrAfter: day(3, 7), in: calendar) == day(3, 9))
        let biweekly = Recurrence(.weekly(days: [6], weekStart: 2), interval: 2)
        #expect(biweekly.next(after: first, completed: day(3, 15), anchor: first, in: calendar) == day(3, 20))
    }

    @Test func monthDayAndLastDayHaveDifferentSchedulesAndKeepTheirAnchors() {
        let fixed = Recurrence(.monthlyDay(30))
        let end = Recurrence(.monthlyLastDay)
        let feb = day(2, 28)
        #expect(fixed.first(onOrAfter: day(1, 31), in: calendar) == feb)
        #expect(fixed.next(after: feb, completed: feb, anchor: feb, in: calendar) == day(3, 30))
        #expect(end.next(after: feb, completed: feb, anchor: feb, in: calendar) == day(3, 31))
        let everyOther = Recurrence(.monthlyDay(31), interval: 2)
        #expect(everyOther.next(after: feb, completed: day(4, 30), anchor: feb, in: calendar) == day(6, 30))
    }

    @Test func nthWeekdayAndLastWeekdayWorkInShortAndLongMonths() {
        let secondTuesday = Recurrence(.monthlyWeekday(ordinal: 2, weekday: 3))
        #expect(secondTuesday.first(onOrAfter: day(12, 1), in: calendar) == day(12, 8))
        #expect(secondTuesday.first(onOrAfter: day(12, 15), in: calendar) == day(1, 12, year: 2027))
        let lastFriday = Recurrence(.monthlyWeekday(ordinal: -1, weekday: 6))
        #expect(lastFriday.first(onOrAfter: day(1, 1), in: calendar) == day(1, 30))
        #expect(lastFriday.first(onOrAfter: day(2, 1), in: calendar) == day(2, 27))
    }

    @Test func leapDaySeriesRoundTripsAndNeverKeepsTheCurrentDate() throws {
        let leap = Recurrence(.yearly(month: 2, day: 29))
        var task = Todo("Anniversary")
        let changed = task.setRecurrence(leap, starting: day(12, 15), in: calendar)
        #expect(changed)
        #expect(task.day == day(2, 28, year: 2027))
        var planner = Planner()
        planner.items = [task]
        let saved = try JSONEncoder().encode(planner)
        var restored = try JSONDecoder().decode(Planner.self, from: saved)
        #expect(planner == restored)
        restored.toggle(task.id, at: day(2, 25, year: 2027).start(in: calendar), calendar: calendar)
        #expect(restored.items[1].day == day(2, 29, year: 2028))
        let turnedOff = restored.items[1].setRecurrence(nil, starting: day(1, 1), in: calendar)
        #expect(turnedOff)
        #expect(restored.items[1].day == day(2, 29, year: 2028))
        #expect(restored.items[1].rule == .never)
    }

    @Test func legacyMonthlyRecordsUseTheOriginalDateEvenAfterFebruary() throws {
        let json = Data("""
        {"id":"9322D889-F8ED-4D67-BD31-E9A47239E442","title":"Report","notes":"","steps":[],
         "rule":"Monthly","day":{"year":2026,"month":2,"day":28},
         "repeatAnchor":{"year":2026,"month":1,"day":31}}
        """.utf8)
        let item = try JSONDecoder().decode(Todo.self, from: json)
        #expect(item.recurrence(in: calendar) == Recurrence(.monthlyDay(31)))
        var planner = Planner()
        planner.items = [item]
        planner.toggle(item.id, at: day(2, 28).start(in: calendar), calendar: calendar)
        #expect(planner.items[1].day == day(3, 31))
    }

    @Test func invalidChoicesCannotAlterAnExistingTask() {
        let task = Todo("Read", day: day(12, 15))
        for pattern in [Recurrence(.weekly(days: [], weekStart: 2)), Recurrence(.monthlyDay(32)),
                        Recurrence(.yearly(month: 2, day: 30)), Recurrence(.daily, interval: 0),
                        Recurrence(.monthlyWeekday(ordinal: 5, weekday: 3))] {
            var copy = task
            let changed = copy.setRecurrence(pattern, starting: day(12, 15), in: calendar)
            #expect(!changed)
            #expect(task == copy)
        }
    }
}
