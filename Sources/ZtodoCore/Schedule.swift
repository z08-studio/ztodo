import Foundation

// A task is assigned to a civil day even if the user changes time zones.
// A step, in contrast, has a specific instant.
public struct Day: Equatable, Hashable, Comparable, Codable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(_ instant: Date, in calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: instant)
        year = parts.year!
        month = parts.month!
        day = parts.day!
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        year = try values.decode(Int.self, forKey: .year)
        month = try values.decode(Int.self, forKey: .month)
        day = try values.decode(Int.self, forKey: .day)
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = .gmt
        guard (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day),
              DateComponents(year: year, month: month, day: day).isValidDate(in: gregorian) else {
            throw DecodingError.dataCorruptedError(forKey: .day, in: values, debugDescription: "Invalid task date.")
        }
    }

    public func start(in calendar: Calendar) -> Date {
        let parts = DateComponents(year: year, month: month, day: day)
        return calendar.startOfDay(for: calendar.date(from: parts)!)
    }

    public static func < (lhs: Day, rhs: Day) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

public enum RepeatRule: String, Codable, CaseIterable, Sendable {
    case never = "Never"
    case daily = "Daily"
    case weekdays = "Weekdays"
    case weekly = "Weekly"
    case monthly = "Monthly"
    case yearly = "Yearly"

    /// Advance from the original cadence, skipping missed occurrences on late completion.
    func next(after scheduled: Day, completed: Day, anchor: Day, in calendar: Calendar) -> Day? {
        let boundary = max(scheduled, completed)
        let start = boundary.start(in: calendar)
        switch self {
        case .never:
            return nil
        case .daily, .weekdays:
            var date = start
            repeat {
                date = calendar.date(byAdding: .day, value: 1, to: date)!
            } while self == .weekdays && [1, 7].contains(calendar.component(.weekday, from: date))
            return Day(date, in: calendar)
        case .weekly:
            let weekday = calendar.component(.weekday, from: scheduled.start(in: calendar))
            let gap = (weekday - calendar.component(.weekday, from: start) + 6) % 7 + 1
            return Day(calendar.date(byAdding: .day, value: gap, to: start)!, in: calendar)
        case .monthly, .yearly:
            // Always derive from the anchor so February never moves a 31st or leap-day series.
            let unit: Calendar.Component = self == .monthly ? .month : .year
            let origin = anchor.start(in: calendar)
            var n = max(1, calendar.dateComponents([unit], from: origin, to: start).value(for: unit) ?? 1)
            while let date = calendar.date(byAdding: unit, value: n, to: origin) {
                if date > start { return Day(date, in: calendar) }
                n += 1
            }
            return nil
        }
    }
}

public struct Schedule: Sendable, Equatable {
    public var calendar: Calendar
    public var today: Day
    public var week: DateInterval

    public init(now: Date, calendar: Calendar) {
        self.calendar = calendar
        self.today = Day(now, in: calendar)
        self.week = calendar.dateInterval(of: .weekOfYear, for: now)!
    }

    public var todayInterval: DateInterval {
        calendar.dateInterval(of: .day, for: today.start(in: calendar))!
    }

    public func includes(_ day: Day, in section: SectionID) -> Bool {
        switch section {
        case .today: return day == today
        case .week:
            let date = day.start(in: calendar)
            return week.start <= date && date < week.end
        default: return true
        }
    }

    public func defaultDay(in section: SectionID) -> Day? {
        switch section {
        case .today, .week: today
        case .tasks, .list: nil
        }
    }
}
