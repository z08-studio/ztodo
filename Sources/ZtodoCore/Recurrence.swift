import Foundation

/// Weekdays use Calendar's numbering (Sunday = 1). A weekly rule remembers
/// where its weeks start so changing the planner layout cannot shift a series.
public struct Recurrence: Equatable, Codable, Sendable {
    public enum Pattern: Equatable, Codable, Sendable {
        case daily
        case weekdays
        case weekly(days: Set<Int>, weekStart: Int)
        case monthlyDay(Int)
        case monthlyLastDay
        case monthlyWeekday(ordinal: Int, weekday: Int)
        case yearly(month: Int, day: Int)
    }

    public let pattern: Pattern
    public let interval: Int

    public init(_ pattern: Pattern, interval: Int = 1) {
        self.pattern = pattern
        self.interval = interval
    }

    public var rule: RepeatRule {
        switch pattern {
        case .daily: .daily
        case .weekdays: .weekdays
        case .weekly: .weekly
        case .monthlyDay, .monthlyLastDay, .monthlyWeekday: .monthly
        case .yearly: .yearly
        }
    }

    public static func maximumDay(inMonth month: Int) -> Int {
        switch month {
        case 2: 29
        case 4, 6, 9, 11: 30
        case 1...12: 31
        default: 0
        }
    }

    public var isValid: Bool {
        guard (1...99).contains(interval) else { return false }
        switch pattern {
        case .daily, .monthlyLastDay: return true
        case .weekdays: return interval == 1
        case .weekly(let days, let start):
            return (1...7).contains(start) && !days.isEmpty && days.allSatisfy { (1...7).contains($0) }
        case .monthlyDay(let day): return (1...31).contains(day)
        case .monthlyWeekday(let ordinal, let weekday):
            return (ordinal == -1 || (1...4).contains(ordinal)) && (1...7).contains(weekday)
        case .yearly(let month, let day):
            return day >= 1 && day <= Self.maximumDay(inMonth: month)
        }
    }

    /// The first matching date establishes which weeks/months belong to the interval.
    public func first(onOrAfter start: Day, in calendar: Calendar) -> Day? {
        occurrence(from: start, anchor: nil, in: calendar)
    }

    public func next(after scheduled: Day, completed: Day, anchor: Day, in calendar: Calendar) -> Day? {
        let boundary = max(scheduled, completed).start(in: calendar)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: boundary) else { return nil }
        return occurrence(from: Day(tomorrow, in: calendar), anchor: anchor, in: calendar)
    }

    private func occurrence(from lower: Day, anchor: Day?, in calendar: Calendar) -> Day? {
        guard isValid else { return nil }
        var cal = calendar
        let unit: Calendar.Component
        switch pattern {
        case .daily: unit = .day
        case .weekdays: unit = .weekOfYear
        case .weekly(_, let weekStart):
            cal.firstWeekday = weekStart
            unit = .weekOfYear
        case .monthlyDay, .monthlyLastDay, .monthlyWeekday: unit = .month
        case .yearly: unit = .year
        }

        let start = lower.start(in: cal)
        guard let period = cal.dateInterval(of: unit, for: start)?.start else { return nil }
        let stride = anchor == nil ? 1 : interval
        var offset = 0
        if stride > 1, let anchor {
            guard let origin = cal.dateInterval(of: unit, for: anchor.start(in: cal))?.start,
                  let elapsed = cal.dateComponents([unit], from: origin, to: period).value(for: unit) else { return nil }
            offset = (stride - elapsed % stride) % stride
        }

        // Every supported period has at least one match. If all matches in
        // this period have passed, the next eligible period is sufficient.
        for advance in [offset, offset + stride] {
            guard let base = cal.date(byAdding: unit, value: advance, to: period) else { return nil }
            if let match = dates(inPeriodStarting: base, calendar: cal).filter({ $0 >= start }).min() {
                let result = Day(match, in: cal)
                return (1...9999).contains(result.year) ? result : nil
            }
        }
        return nil
    }

    private func dates(inPeriodStarting base: Date, calendar: Calendar) -> [Date] {
        func weekdays(_ days: Set<Int>) -> [Date] {
            let first = calendar.component(.weekday, from: base)
            return days.compactMap { calendar.date(byAdding: .day, value: ($0 - first + 7) % 7, to: base) }
        }
        func monthDay(_ day: Int, from month: Date) -> [Date] {
            guard let count = calendar.range(of: .day, in: .month, for: month)?.count,
                  let date = calendar.date(byAdding: .day, value: min(day, count) - 1, to: month) else { return [] }
            return [date]
        }
        switch pattern {
        case .daily: return [base]
        case .weekdays: return weekdays([2, 3, 4, 5, 6])
        case .weekly(let days, _): return weekdays(days)
        case .monthlyDay(let day): return monthDay(day, from: base)
        case .monthlyLastDay: return monthDay(31, from: base)
        case .monthlyWeekday(let ordinal, let weekday):
            guard let count = calendar.range(of: .day, in: .month, for: base)?.count else { return [] }
            let first = 1 + (weekday - calendar.component(.weekday, from: base) + 7) % 7
            let weeks = ordinal == -1 ? (count - first) / 7 : ordinal - 1
            return monthDay(first + weeks * 7, from: base)
        case .yearly(let month, let day):
            guard let start = calendar.date(byAdding: .month, value: month - 1, to: base) else { return [] }
            return monthDay(day, from: start)
        }
    }
}
