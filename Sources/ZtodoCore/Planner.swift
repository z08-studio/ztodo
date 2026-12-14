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
    public init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
    }
}

public struct Step: Identifiable, Equatable, Codable, Sendable {
    public var id = UUID()
    public var title: String
    public var notes = ""
    public var time: Date?
    public var isDone = false

    public init(_ title: String, time: Date? = nil) {
        self.title = title
        self.time = time
    }
}

public struct Todo: Identifiable, Equatable, Codable, Sendable {
    public var id = UUID()
    public var title: String
    public var notes = ""
    public var listID: UUID?
    public private(set) var day: Day?
    public private(set) var rule: RepeatRule = .never
    private var repeatAnchor: Day?
    public var steps: [Step] = []
    public fileprivate(set) var completedAt: Date?
    public var isDone: Bool { completedAt != nil }

    public init(_ title: String, listID: UUID? = nil, day: Day? = nil) {
        self.title = title
        self.listID = listID
        self.day = day
    }

    public mutating func schedule(on newDay: Day?) {
        day = newDay
        repeatAnchor = nil
        if day == nil { rule = .never }
    }

    public mutating func repeatEvery(_ newRule: RepeatRule, starting today: Day) {
        if rule != newRule { repeatAnchor = nil }
        rule = newRule
        if newRule != .never && day == nil { day = today }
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

    /// A scheduled step can surface a task ahead of its own planned day.
    public func visibleDay(in section: SectionID, schedule: Schedule) -> Day? {
        let days = steps.compactMap { step -> Day? in
            guard let date = step.time, !step.isDone || isDone else { return nil }
            return Day(date, in: schedule.calendar)
        } + [day].compactMap { $0 }
        return days.filter { schedule.includes($0, in: section) }.min()
    }

    public func belongs(to section: SectionID, schedule: Schedule) -> Bool {
        switch section {
        case .today, .week: visibleDay(in: section, schedule: schedule) != nil
        case .tasks: true
        case .list(let id): listID == id
        }
    }

    fileprivate func successor(on completion: Date, calendar: Calendar) -> Todo? {
        guard let day, rule != .never else { return nil }
        let anchor = repeatAnchor ?? day
        guard let next = rule.next(after: day, completed: Day(completion, in: calendar),
                                  anchor: anchor, in: calendar) else { return nil }
        var copy = Todo(title, listID: listID, day: next)
        copy.notes = notes
        copy.rule = rule
        copy.repeatAnchor = anchor
        let offset = calendar.dateComponents([.day], from: day.start(in: calendar), to: next.start(in: calendar)).day!
        copy.steps = steps.map { step in
            var result = Step(step.title)
            result.notes = step.notes
            result.time = step.time.flatMap { calendar.date(byAdding: .day, value: offset, to: $0) }
            return result
        }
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
