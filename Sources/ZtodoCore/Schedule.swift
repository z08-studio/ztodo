import Foundation

// Date-only plans stay on their civil day. Timed steps follow their instant.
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

    // Legacy tasks only store a frequency and the original date of the series.
    func recurrence(anchoredAt anchor: Day, in calendar: Calendar) -> Recurrence? {
        switch self {
        case .never: return nil
        case .daily: return Recurrence(.daily)
        case .weekdays: return Recurrence(.weekdays)
        case .weekly:
            let weekday = calendar.component(.weekday, from: anchor.start(in: calendar))
            return Recurrence(.weekly(days: [weekday], weekStart: calendar.firstWeekday))
        case .monthly: return Recurrence(.monthlyDay(anchor.day))
        case .yearly: return Recurrence(.yearly(month: anchor.month, day: anchor.day))
        }
    }

    func next(after scheduled: Day, completed: Day, anchor: Day, in calendar: Calendar) -> Day? {
        recurrence(anchoredAt: anchor, in: calendar)?
            .next(after: scheduled, completed: completed, anchor: anchor, in: calendar)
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
        case .today: today
        case .week, .tasks, .list: nil
        }
    }
}
