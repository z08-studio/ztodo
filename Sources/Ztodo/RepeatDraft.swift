import Foundation
import ZtodoCore

/// Editing a popover never changes the task until Save.
struct RepeatDraft {
    enum MonthMode: String, CaseIterable { case date = "Date", weekday = "Weekday" }
    static let ordinals = [1, 2, 3, 4, -1]

    private let calendar: Calendar
    private let task: Todo
    private let today: Day
    private let weekStart: Int
    let original: Recurrence?
    private let originalStart: Day
    var start: Day
    var rule: RepeatRule
    var interval = 1
    var weekdays: Set<Int>
    var multipleDays = false
    var monthMode: MonthMode = .date
    var monthlyDay: Int
    var lastDay = false
    var ordinal: Int
    var monthlyWeekday: Int
    var yearMonth: Int
    var yearDay: Int

    init(task: Todo, schedule: Schedule) {
        calendar = schedule.calendar
        self.task = task
        today = schedule.today
        let saved = task.recurrence(in: schedule.calendar)
        original = saved
        let planned = task.day ?? schedule.today
        let start = saved == nil ? max(planned, schedule.today) : planned
        self.start = start
        originalStart = start
        rule = task.rule
        let weekday = schedule.calendar.component(.weekday, from: start.start(in: schedule.calendar))
        weekdays = [weekday]
        monthlyDay = start.day
        monthlyWeekday = weekday
        ordinal = start.day > 28 ? -1 : (start.day - 1) / 7 + 1
        yearMonth = start.month
        yearDay = start.day

        var firstWeekday = schedule.calendar.firstWeekday
        if let saved {
            interval = saved.interval
            switch saved.pattern {
            case .daily, .weekdays: break
            case .weekly(let days, let first):
                weekdays = days
                multipleDays = days.count > 1
                firstWeekday = first
            case .monthlyDay(let day): monthlyDay = day
            case .monthlyLastDay: lastDay = true
            case .monthlyWeekday(let position, let weekday):
                monthMode = .weekday
                ordinal = position
                monthlyWeekday = weekday
            case .yearly(let month, let day):
                yearMonth = month
                yearDay = day
            }
        }
        weekStart = firstWeekday
    }

    var orderedDays: [Int] { calendar.orderedWeekdays }
    var selectedDays: Set<Int> { rule == .weekdays ? [2, 3, 4, 5, 6] : weekdays }
    var maximumYearDay: Int { Recurrence.maximumDay(inMonth: yearMonth) }

    mutating func chooseWeekday(_ value: Int) {
        if rule == .weekdays {
            weekdays = selectedDays
            rule = .weekly
            interval = 1
            multipleDays = true
        }
        if !multipleDays {
            weekdays = [value]
        } else if weekdays.contains(value) {
            if weekdays.count > 1 { weekdays.remove(value) }
        } else {
            weekdays.insert(value)
        }
    }

    mutating func allowMultiple(_ enabled: Bool) {
        multipleDays = enabled
        if !enabled, let first = orderedDays.first(where: weekdays.contains) { weekdays = [first] }
    }

    var recurrence: Recurrence? {
        let pattern: Recurrence.Pattern
        switch rule {
        case .never: return nil
        case .daily: pattern = .daily
        case .weekdays: return Recurrence(.weekdays)
        case .weekly: pattern = .weekly(days: weekdays, weekStart: weekStart)
        case .monthly:
            switch monthMode {
            case .date: pattern = lastDay ? .monthlyLastDay : .monthlyDay(monthlyDay)
            case .weekday: pattern = .monthlyWeekday(ordinal: ordinal, weekday: monthlyWeekday)
            }
        case .yearly: pattern = .yearly(month: yearMonth, day: min(yearDay, maximumYearDay))
        }
        return Recurrence(pattern, interval: interval)
    }

    var hasChanges: Bool {
        recurrence != original || (recurrence != nil && start != originalStart)
    }

    var preview: [Day] {
        var previewTask = task
        if hasChanges && !previewTask.setRecurrence(recurrence, starting: start, in: calendar) { return [] }
        return previewTask.repeatDates(asOf: today, in: calendar)
    }
}

extension Calendar {
    // Calendar(identifier:) has no locale and can return placeholders like M02.
    var repeatLabels: Calendar {
        var named = self
        named.locale = Locale(identifier: "en_US")
        return named
    }

    var orderedWeekdays: [Int] {
        (0..<7).map { (firstWeekday - 1 + $0) % 7 + 1 }
    }
}

extension Recurrence {
    var frequency: String {
        if interval == 1 { return rule.rawValue }
        let unit = switch rule {
        case .weekly: "weeks"
        case .monthly: "months"
        case .yearly: "years"
        default: "days"
        }
        return "Every \(interval) \(unit)"
    }

    func summary(in calendar: Calendar) -> String {
        let names = calendar.repeatLabels
        let detail: String
        switch pattern {
        case .daily, .weekdays: return frequency
        case .weekly(let days, _):
            let symbols = names.shortWeekdaySymbols
            detail = calendar.orderedWeekdays.filter(days.contains)
                .map { symbols[$0 - 1] }.joined(separator: ", ")
        case .monthlyDay(let day): detail = "Day \(day)"
        case .monthlyLastDay: detail = "Last day"
        case .monthlyWeekday(let index, let weekday):
            let ordinal = index == -1 ? "Last" : ["1st", "2nd", "3rd", "4th"][index - 1]
            detail = "\(ordinal) \(names.shortWeekdaySymbols[weekday - 1])"
        case .yearly(let month, let day):
            detail = "\(names.shortMonthSymbols[month - 1]) \(day)"
        }
        return "\(frequency) · \(detail)"
    }
}
