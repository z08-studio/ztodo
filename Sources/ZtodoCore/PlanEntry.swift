import Foundation

/// A step ID only has to be unique within its task. The same pair identifies
/// the original item in lists, the inspector, the board and a linked timer.
public struct PlanID: Codable, Hashable, Sendable {
    public let taskID: UUID
    public let stepID: UUID?

    public init(taskID: UUID, stepID: UUID? = nil) {
        self.taskID = taskID
        self.stepID = stepID
    }

    public func title(in planner: Planner) -> String? {
        planner.entry(for: self)?.title
    }
}

/// A read-only row. Only the task and its nested steps are persisted.
public struct PlanEntry: Identifiable, Equatable, Sendable {
    public let task: Todo
    public let step: Step?

    public init(_ task: Todo, step: Step? = nil) {
        self.task = task
        self.step = step
    }

    public var id: PlanID { PlanID(taskID: task.id, stepID: step?.id) }
    public var title: String { step?.title ?? task.title }
    public var isDone: Bool { step?.isDone ?? task.isDone }
    /// An unfinished step in a completed task stays unchecked but cannot be planned or timed.
    public var isOpen: Bool { !task.isDone && step?.isDone != true }
    public var completedAt: Date? { step == nil ? task.completedAt : step?.completedAt }

    public func day(in calendar: Calendar) -> Day? {
        if let step { return step.day(in: calendar) }
        return task.day
    }

    public func addedToWeek(in schedule: Schedule) -> Bool {
        step?.addedToWeek(in: schedule) ?? task.addedToWeek(in: schedule)
    }

    public func weekDay(in schedule: Schedule) -> Day? {
        guard let day = day(in: schedule.calendar), schedule.includes(day, in: .week) else { return nil }
        return day
    }

    public func belongs(to section: SectionID, schedule: Schedule) -> Bool {
        guard let step else { return task.belongs(to: section, schedule: schedule) }
        // Closing a task retires its unfinished steps. Keep finished steps in history.
        guard !task.isDone || step.isDone else { return false }
        switch section {
        case .today: return step.day(in: schedule.calendar) == schedule.today
        case .week: return step.addedToWeek(in: schedule) || weekDay(in: schedule) != nil
        case .tasks, .list: return false
        }
    }

    public func matches(_ query: String) -> Bool {
        guard let step else { return task.matches(query) }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || task.title.localizedStandardContains(term)
            || step.title.localizedStandardContains(term) || step.notes.localizedStandardContains(term)
    }
}

extension Planner {
    /// Keep each task's steps together and preserve library order within each
    /// priority. The stored order never changes when a star is toggled.
    public var prioritizedItems: [Todo] {
        let starred = items.filter { $0.isStarred && !$0.isDone }
        guard !starred.isEmpty else { return items }
        return starred + items.filter { !$0.isStarred || $0.isDone }
    }

    public func entry(for id: PlanID) -> PlanEntry? {
        guard let task = items.first(where: { $0.id == id.taskID }) else { return nil }
        guard let stepID = id.stepID else { return PlanEntry(task) }
        guard let step = task.steps.first(where: { $0.id == stepID }) else { return nil }
        return PlanEntry(task, step: step)
    }

    /// Resolve many links in their original order without scanning the library for each one.
    public func entries(for ids: [PlanID]) -> [PlanEntry] {
        guard ids.count > 1 else { return ids.compactMap(entry(for:)) }
        let requested = Set(ids)
        let parents = Set(ids.lazy.filter { $0.stepID != nil }.map(\.taskID))
        var matches = [PlanID: PlanEntry]()
        for task in items {
            let id = PlanID(taskID: task.id)
            if requested.contains(id) { matches[id] = PlanEntry(task) }
            if parents.contains(task.id) {
                for step in task.steps {
                    let entry = PlanEntry(task, step: step)
                    if requested.contains(entry.id) { matches[entry.id] = entry }
                }
            }
            if matches.count == requested.count { break }
        }
        return ids.compactMap { matches[$0] }
    }

    public func entries(in section: SectionID, schedule: Schedule) -> [PlanEntry] {
        var result: [PlanEntry] = []
        for task in prioritizedItems {
            if task.belongs(to: section, schedule: schedule) { result.append(PlanEntry(task)) }
            guard section == .week || section == .today else { continue }
            for step in task.steps {
                let entry = PlanEntry(task, step: step)
                if entry.belongs(to: section, schedule: schedule) { result.append(entry) }
            }
        }
        return result
    }

    /// Existing items that can be added to the destination without duplicating a row.
    public func candidates(for section: SectionID, schedule: Schedule, query: String) -> [PlanEntry] {
        guard section == .today || section == .week else { return [] }
        var result: [PlanEntry] = []
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        for task in prioritizedItems where !task.isDone {
            let parent = PlanEntry(task)
            if !parent.belongs(to: section, schedule: schedule),
               term.isEmpty || task.title.localizedStandardContains(term) || task.notes.localizedStandardContains(term) {
                result.append(parent)
            }
            for step in task.steps where !step.isDone {
                let row = PlanEntry(task, step: step)
                if !row.belongs(to: section, schedule: schedule) && row.matches(query) { result.append(row) }
            }
        }
        return result
    }
}
