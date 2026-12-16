import Foundation

public enum SectionID: Hashable, Sendable {
    case today, week, tasks, list(UUID)
    public var listID: UUID? {
        if case .list(let id) = self { return id }
        return nil
    }
}

public struct TaskList: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var name: String
    // An optional name keeps existing files and unfamiliar palettes readable.
    public var colorName: String?
    public init(id: UUID = UUID(), name: String, colorName: String? = nil) {
        self.id = id
        self.name = name
        self.colorName = colorName
    }
}

public struct Step: Identifiable, Equatable, Codable, Sendable {
    public var id = UUID()
    public var title: String
    public var notes = ""
    public private(set) var time: Date?
    private var plannedDay: Day?
    private var addedToWeekOn: Day?
    public private(set) var completedAt: Date?
    public var isDone = false {
        didSet {
            if oldValue != isDone { completedAt = isDone ? Date() : nil }
        }
    }

    public init(_ title: String, time: Date? = nil) {
        self.title = title
        self.time = time
    }

    public func day(in calendar: Calendar) -> Day? {
        time.map { Day($0, in: calendar) } ?? plannedDay
    }

    public func addedToWeek(in schedule: Schedule) -> Bool {
        addedToWeekOn.map { schedule.includes($0, in: .week) } ?? false
    }

    public mutating func setAddedToWeek(_ added: Bool, in schedule: Schedule) {
        addedToWeekOn = added ? schedule.today : nil
    }

    public mutating func setTime(_ newTime: Date?, in calendar: Calendar) {
        if let newTime {
            addedToWeekOn = nil
            // Clearing the clock later keeps an explicitly chosen day.
            if plannedDay != nil { plannedDay = Day(newTime, in: calendar) }
        }
        time = newTime
    }

    public mutating func schedule(on day: Day?, in calendar: Calendar) {
        if let time, let day {
            let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: time),
                                                 to: day.start(in: calendar)).day!
            self.time = calendar.date(byAdding: .day, value: offset, to: time)
        } else if day == nil {
            time = nil
        }
        plannedDay = day
        addedToWeekOn = nil
    }

    fileprivate func successor(offset: Int, calendar: Calendar) -> Step {
        var copy = Step(title, time: time.flatMap { calendar.date(byAdding: .day, value: offset, to: $0) })
        copy.notes = notes
        if let plannedDay, let shifted = calendar.date(byAdding: .day, value: offset, to: plannedDay.start(in: calendar)) {
            copy.plannedDay = Day(shifted, in: calendar)
        }
        return copy
    }
}

public struct Todo: Identifiable, Equatable, Codable, Sendable {
    public var id = UUID()
    public var title: String
    public var notes = ""
    public var listID: UUID?
    public private(set) var day: Day?
    // Existing files omit this key. Clearing a star restores that representation.
    private var starred: Bool?
    public var isStarred: Bool {
        get { starred == true }
        set { starred = newValue ? true : nil }
    }
    private var addedToWeekOn: Day?
    public private(set) var rule: RepeatRule = .never
    private var repeatAnchor: Day?
    private var repeatPattern: Recurrence?
    public var steps: [Step] = []
    public var completedStepCount: Int { steps.count(where: \.isDone) }
    public fileprivate(set) var completedAt: Date?
    public var isDone: Bool { completedAt != nil }

    public init(_ title: String, listID: UUID? = nil, day: Day? = nil) {
        self.title = title
        self.listID = listID
        self.day = day
    }

    public mutating func schedule(on newDay: Day?) {
        if newDay == nil {
            rule = .never
            repeatPattern = nil
            repeatAnchor = nil
        } else if rule != .never && repeatAnchor == nil {
            // Preserve the implied weekday or month day of a legacy series.
            repeatAnchor = day
        }
        day = newDay
        addedToWeekOn = nil
    }

    // Store a civil day so "this week" expires at the user's local week boundary.
    public func addedToWeek(in schedule: Schedule) -> Bool {
        addedToWeekOn.map { schedule.includes($0, in: .week) } ?? false
    }

    public mutating func setAddedToWeek(_ added: Bool, in schedule: Schedule) {
        addedToWeekOn = added ? schedule.today : nil
    }

    public mutating func repeatEvery(_ newRule: RepeatRule, starting today: Day) {
        if rule != newRule {
            repeatAnchor = nil
            repeatPattern = nil
        }
        rule = newRule
        if newRule != .never && day == nil { schedule(on: today) }
    }

    public func recurrence(in calendar: Calendar) -> Recurrence? {
        guard let day, rule != .never else { return nil }
        if let repeatPattern, repeatPattern.isValid, repeatPattern.rule == rule { return repeatPattern }
        return rule.recurrence(anchoredAt: repeatAnchor ?? day, in: calendar)
    }

    @discardableResult
    public mutating func setRecurrence(_ pattern: Recurrence?, starting start: Day, in calendar: Calendar) -> Bool {
        guard !isDone else { return false }
        guard let pattern else {
            repeatEvery(.never, starting: start)
            return true
        }
        guard let first = pattern.first(onOrAfter: start, in: calendar) else { return false }
        schedule(on: first)
        rule = pattern.rule
        repeatAnchor = first
        repeatPattern = pattern
        return true
    }

    /// Show the current occurrence (including a one-off move), followed by
    /// the dates that completing each occurrence on time would produce.
    public func repeatDates(asOf today: Day, in calendar: Calendar) -> [Day] {
        guard let day, let pattern = recurrence(in: calendar) else { return [] }
        var dates = [day]
        while dates.count < 3, let previous = dates.last,
              let next = pattern.next(after: previous, completed: max(today, previous),
                                      anchor: repeatAnchor ?? day, in: calendar) {
            dates.append(next)
        }
        return dates
    }

    public mutating func moveStep(_ id: UUID, to index: Int) {
        guard steps.indices.contains(index), let old = steps.firstIndex(where: { $0.id == id }),
              old != index else { return }
        let moved = steps.remove(at: old)
        steps.insert(moved, at: index)
    }

    public func matches(_ query: String) -> Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || title.localizedStandardContains(term) || notes.localizedStandardContains(term)
            || steps.contains { $0.title.localizedStandardContains(term) || $0.notes.localizedStandardContains(term) }
    }

    public func visibleDay(in section: SectionID, schedule: Schedule) -> Day? {
        guard let day, schedule.includes(day, in: section) else { return nil }
        return day
    }

    public func belongs(to section: SectionID, schedule: Schedule) -> Bool {
        switch section {
        case .today: visibleDay(in: .today, schedule: schedule) != nil
        case .week: addedToWeek(in: schedule) || visibleDay(in: .week, schedule: schedule) != nil
        case .tasks: true
        case .list(let id): listID == id
        }
    }

    fileprivate func successor(on completion: Date, calendar: Calendar) -> Todo? {
        guard let day, let pattern = recurrence(in: calendar) else { return nil }
        let anchor = repeatAnchor ?? day
        guard let next = pattern.next(after: day, completed: Day(completion, in: calendar),
                                      anchor: anchor, in: calendar) else { return nil }
        var copy = Todo(title, listID: listID, day: next)
        copy.notes = notes
        copy.isStarred = isStarred
        copy.rule = rule
        copy.repeatAnchor = anchor
        copy.repeatPattern = repeatPattern
        let offset = calendar.dateComponents([.day], from: day.start(in: calendar), to: next.start(in: calendar)).day!
        copy.steps = steps.map { $0.successor(offset: offset, calendar: calendar) }
        return copy
    }
}

public struct Planner: Codable, Equatable, Sendable {
    public var lists: [TaskList] = []
    public var items: [Todo] = []

    public init() {}

    public mutating func removeList(_ id: UUID) {
        lists.removeAll { $0.id == id }
        for i in items.indices where items[i].listID == id {
            items[i].listID = nil
        }
    }

    @discardableResult
    public mutating func toggle(_ id: UUID, at date: Date, calendar: Calendar) -> UUID? {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        if items[index].isDone {
            items[index].completedAt = nil
            return nil
        }
        let next = items[index].successor(on: date, calendar: calendar)
        items[index].completedAt = date
        guard let next else { return nil }
        // Only the current occurrence owns the rule. Reopening old history must not fork a series.
        items[index].repeatEvery(.never, starting: Day(date, in: calendar))
        items.insert(next, at: index + 1)
        return next.id
    }
}
