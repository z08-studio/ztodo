import AppKit
import Observation
import ZtodoCore

enum Appearance: String, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var native: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

enum SettingsPage: CaseIterable { case general, calendars, timer }

private extension SectionID {
    var completedVisibilityKey: String {
        switch self {
        case .today: "showCompleted.today"
        case .week: "showCompleted.week"
        case .tasks: "showCompleted.tasks"
        case .list(let id): "showCompleted.list.\(id.uuidString)"
        }
    }
}

enum EditorSheet: Identifiable {
    case list(TaskList?)
    case removeList(TaskList)
    case removeTask(Todo)
    case calendar(EventDraft)
    case followUp(AgendaEntry)

    var id: String {
        switch self {
        case .list(let list): "list-\(list?.id.uuidString ?? "new")"
        case .removeList(let list): "remove-\(list.id)"
        case .removeTask(let item): "remove-\(item.id)"
        case .calendar(let draft): "event-\(draft.id)"
        case .followUp(let event): "follow-up-\(event.id)"
        }
    }
}

@MainActor @Observable
final class Workspace {
    var planner: Planner {
        didSet {
            timer.reconcileLinks(in: planner)
            queueSave()
        }
    }
    private(set) var loadError: String?
    private(set) var saveError: String?
    private(set) var schedule: Schedule
    let calendars: Calendars
    let weather = WeatherModel()
    let timer: CountdownModel
    private(set) var section = SectionID.today
    private enum Inspector {
        case task(PlanID)
        case fromTasks
    }
    private var inspector: Inspector?
    private(set) var addedEntryID: PlanID?
    var showingTaskLibrary: Bool {
        if case .fromTasks = inspector { return true }
        return false
    }
    var selectedEntryID: PlanID? {
        get {
            guard case .task(let id) = inspector else { return nil }
            return id
        }
        set { inspector = newValue.map(Inspector.task) }
    }
    var selectedTaskID: UUID? {
        get { selectedEntryID?.taskID }
        set { selectedEntryID = newValue.map { PlanID(taskID: $0) } }
    }
    // A step outside the current list is shown inside its parent task.
    var selectedRowID: PlanID? {
        guard let id = selectedEntryID, id.stepID != nil else { return selectedEntryID }
        if planner.entry(for: id)?.belongs(to: section, schedule: schedule) == true { return id }
        return PlanID(taskID: id.taskID)
    }
    var selectedTask: Todo? {
        guard let selectedTaskID else { return nil }
        return planner.items.first { $0.id == selectedTaskID }
    }
    var stepDrafts: [UUID: String] = [:]
    var sheet: EditorSheet?
    var pendingPlanRemoval: PlanEntry?
    var settingsPage = SettingsPage.general
    var isSearching = false
    var query = ""
    var focusComposer = 0
    private(set) var revealSelection = 0
    private(set) var showCompleted: Bool
    struct Notice {
        let text: String
        let revealID: UUID?
        let undo: (() -> Void)?
    }
    var notice: Notice?
    var floats: Bool {
        didSet {
            defaults.set(floats, forKey: "floats")
            updateLevel()
        }
    }
    var appearance: Appearance {
        didSet {
            defaults.set(appearance.rawValue, forKey: "appearance")
            NSApp.appearance = appearance.native
        }
    }
    var firstWeekday: Int {
        didSet {
            defaults.set(firstWeekday, forKey: "firstWeekday")
            refreshDay()
        }
    }
    var taskCompletionSoundEnabled: Bool {
        didSet { defaults.set(taskCompletionSoundEnabled, forKey: "taskCompletionSoundEnabled") }
    }

    @ObservationIgnored var playTaskCompletionSound: () -> Void = {}
    @ObservationIgnored var updateLevel: () -> Void = {}
    @ObservationIgnored var resetWindow: () -> Void = {}
    @ObservationIgnored var showSettings: (SettingsPage) -> Void = { _ in }
    @ObservationIgnored var showTaskWindow: () -> Void = {}
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private var dismissNotice: Task<Void, Never>?
    @ObservationIgnored private var dirty = false
    @ObservationIgnored private let defaults: UserDefaults
    let storage: Storage

    init(storage: Storage = Storage(url: URL.applicationSupportDirectory.appending(path: "Ztodo/tasks.json")),
         timer: CountdownModel = CountdownModel(), defaults: UserDefaults = .standard,
         calendarService: any CalendarService = CalendarClient()) {
        self.timer = timer
        calendars = Calendars(client: calendarService, defaults: defaults)
        self.storage = storage
        self.defaults = defaults
        showCompleted = defaults.bool(forKey: SectionID.today.completedVisibilityKey)
        floats = defaults.bool(forKey: "floats")
        taskCompletionSoundEnabled = defaults.object(forKey: "taskCompletionSoundEnabled") as? Bool ?? true
        appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        let weekday = defaults.integer(forKey: "firstWeekday") == 1 ? 1 : 2
        firstWeekday = weekday
        schedule = Self.makeSchedule(firstWeekday: weekday)
        do {
            planner = try Self.loadPlanner(from: storage)
            timer.reconcileLinks(in: planner)
        } catch {
            planner = Planner()
            loadError = error.localizedDescription
        }
    }

    var hasInlineTimer: Bool { section == .today && loadError == nil }

    private static func loadPlanner(from storage: Storage) throws -> Planner {
        // Complete migration before assigning to the observed property so opening a file never queues a save.
        var result = try storage.load()
        result.assignMissingListColors()
        return result
    }

    var linkedTimerEntries: [PlanEntry] {
        planner.entries(for: timer.clock.links)
    }

    func linkTimer(to target: PlanID) {
        guard planner.entry(for: target)?.isOpen == true else { return }
        timer.link(target)
    }

    /// Only an explicit request from an indicator or notification changes the current list.
    func revealCountdown() {
        if section != .today && sheet == nil && pendingPlanRemoval == nil { select(.today) }
        showTaskWindow()
    }

    static func makeSchedule(firstWeekday: Int) -> Schedule {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        calendar.firstWeekday = firstWeekday
        return Schedule(now: Date(), calendar: calendar)
    }

    func refreshDay() {
        let updated = Self.makeSchedule(firstWeekday: firstWeekday)
        if updated != schedule { schedule = updated }
    }

    func retryLoad() {
        do {
            planner = try Self.loadPlanner(from: storage)
            pendingSave?.cancel()
            dirty = false
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func queueSave() {
        guard loadError == nil else { return }
        dirty = true
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            self?.flush()
        }
    }

    @discardableResult func flush() -> Bool {
        pendingSave?.cancel()
        guard dirty, loadError == nil else { return true }
        do {
            try storage.save(planner)
            dirty = false
            saveError = nil
            return true
        } catch {
            saveError = error.localizedDescription
            return false
        }
    }

    func title(for section: SectionID) -> String {
        switch section {
        case .today: "Today"
        case .week: "This Week"
        case .tasks: "Tasks"
        case .list(let id): planner.lists.first(where: { $0.id == id })?.name ?? "Tasks"
        }
    }

    func select(_ next: SectionID) {
        section = next
        inspector = nil
        addedEntryID = nil
        notice = nil
        isSearching = false
        query = ""
        showCompleted = defaults.bool(forKey: next.completedVisibilityKey)
    }

    func toggleTaskLibrary() {
        guard section == .today || section == .week else { return }
        inspector = showingTaskLibrary ? nil : .fromTasks
    }

    func showTaskInLibrary(_ id: UUID) {
        reveal(PlanID(taskID: id), in: .tasks)
    }

    func showTimerLink(_ id: PlanID) {
        guard timer.clock.links.contains(id), let entry = planner.entry(for: id) else { return }
        let inToday = entry.belongs(to: .today, schedule: schedule)
            || entry.task.belongs(to: .today, schedule: schedule)
        reveal(id, in: inToday ? .today : .tasks)
    }

    private func reveal(_ id: PlanID, in destination: SectionID) {
        select(destination)
        selectedEntryID = id
        // Reveal the actual list row (sometimes a step's parent) without changing the saved preference.
        if let row = selectedRowID, planner.entry(for: row)?.isDone == true { showCompleted = true }
        // Repeated clicks must scroll back even when the same item is still selected.
        revealSelection += 1
    }

    func newTask() {
        isSearching = false
        query = ""
        focusComposer += 1
    }

    func toggleCompletedVisibility() {
        showCompleted.toggle()
        defaults.set(showCompleted, forKey: section.completedVisibilityKey)
        if !showCompleted, let id = selectedRowID, planner.entry(for: id)?.isDone == true { selectedTaskID = nil }
    }

    func removeList(_ id: UUID) {
        planner.removeList(id)
        defaults.removeObject(forKey: SectionID.list(id).completedVisibilityKey)
        if section == .list(id) { select(.tasks) }
    }

    func message(_ text: String, reveal: UUID? = nil, undo: (() -> Void)? = nil) {
        notice = Notice(text: text, revealID: reveal, undo: undo)
        dismissNotice?.cancel()
        dismissNotice = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            self?.notice = nil
        }
    }

    func checkVisibility(_ id: UUID) {
        guard let item = planner.items.first(where: { $0.id == id }) else { return }
        if let selectedEntryID, selectedEntryID.taskID == id, selectedEntryID.stepID != nil {
            if let entry = planner.entry(for: selectedEntryID) {
                if entry.belongs(to: section, schedule: schedule) { return }
            } else {
                selectedTaskID = id
            }
        }
        guard !item.belongs(to: section, schedule: schedule) else { return }
        // Keep the inspector available when a date edit moves its row out of the current list.
        message("Saved in \(title(for: item.listID.map(SectionID.list) ?? .tasks)).", reveal: item.id)
    }

    @discardableResult
    func createTask(_ title: String, on day: Day?) -> PlanID {
        var item = Todo(title, listID: section.listID, day: day)
        if section == .week && day == nil { item.setAddedToWeek(true, in: schedule) }
        planner.items.insert(item, at: 0)
        checkVisibility(item.id)
        let id = PlanID(taskID: item.id)
        addedEntryID = id
        return id
    }

    private func edit(_ id: PlanID, task: (inout Todo) -> Void, step: (inout Step) -> Void) {
        guard let index = planner.items.firstIndex(where: { $0.id == id.taskID }) else { return }
        if let stepID = id.stepID {
            guard let i = planner.items[index].steps.firstIndex(where: { $0.id == stepID }) else { return }
            step(&planner.items[index].steps[i])
        } else {
            task(&planner.items[index])
        }
        if addedEntryID == id { addedEntryID = nil }
        // The library keeps the original item visible even when only a step is planned.
        if !showingTaskLibrary { checkVisibility(id.taskID) }
    }

    func plan(_ id: PlanID, on day: Day?) {
        // "No date" in details and the plan shortcuts must protect the same data.
        if day == nil, let entry = planner.entry(for: id),
           entry.step?.time != nil || (entry.step == nil && entry.task.rule != .never) {
            pendingPlanRemoval = entry
            return
        }
        applyPlan(id, on: day)
    }

    private func applyPlan(_ id: PlanID, on day: Day?) {
        edit(id) { task in
            if task.rule != .never && day == nil { message("Removed date and repeat schedule.") }
            task.schedule(on: day)
        } step: {
            $0.schedule(on: day, in: schedule.calendar)
        }
    }

    func setWeek(_ id: PlanID, added: Bool) {
        guard let entry = planner.entry(for: id), entry.isOpen,
              entry.weekDay(in: schedule) == nil else { return }
        edit(id) { $0.setAddedToWeek(added, in: schedule) } step: {
            $0.setAddedToWeek(added, in: schedule)
        }
    }

    private func addToPlan(_ id: PlanID, in destination: SectionID) {
        switch destination {
        case .today: plan(id, on: schedule.today)
        case .week: setWeek(id, added: true)
        case .tasks, .list: return
        }
    }

    func togglePlan(_ id: PlanID, in destination: SectionID) {
        guard destination == .today || destination == .week,
              let entry = planner.entry(for: id), entry.isOpen else { return }
        if !entry.belongs(to: destination, schedule: schedule) {
            addToPlan(id, in: destination)
        } else if entry.weekDay(in: schedule) == nil {
            // An Any day pin can coexist with a date outside this week.
            setWeek(id, added: false)
        } else {
            // Today's date supplies both memberships. Clear them together.
            plan(id, on: nil)
        }
    }

    func confirmPlanRemoval(_ entry: PlanEntry) {
        pendingPlanRemoval = nil
        guard planner.entry(for: entry.id) == entry else { return }
        applyPlan(entry.id, on: nil)
    }

    func addExisting(_ id: PlanID) {
        guard section == .today || section == .week,
              let entry = planner.entry(for: id), entry.isOpen,
              !entry.belongs(to: section, schedule: schedule) else { return }
        addToPlan(id, in: section)
        isSearching = false
        query = ""
        addedEntryID = id
    }

    func moveWeekEntry(_ id: PlanID, to day: Day?) -> Bool {
        guard let entry = planner.entry(for: id), entry.isOpen,
              entry.belongs(to: .week, schedule: schedule), entry.weekDay(in: schedule) != day else { return false }
        if let day {
            guard schedule.includes(day, in: .week) else { return false }
            plan(id, on: day)
        } else {
            if entry.step == nil && entry.task.rule != .never {
                message("Repeating tasks need a date. Turn off Repeat to move to Any day.")
                return false
            }
            if entry.step?.time != nil {
                message("Clear the step’s execution time to move it to Any day.")
                return false
            }
            edit(id) {
                $0.schedule(on: nil)
                $0.setAddedToWeek(true, in: schedule)
            } step: {
                $0.schedule(on: nil, in: schedule.calendar)
                $0.setAddedToWeek(true, in: schedule)
            }
        }
        return true
    }

    func toggleStar(_ id: UUID) {
        guard let index = planner.items.firstIndex(where: { $0.id == id }), !planner.items[index].isDone else { return }
        planner.items[index].isStarred.toggle()
    }

    func toggle(_ entry: PlanEntry) {
        guard let step = entry.step else { return toggle(entry.task) }
        guard let taskIndex = planner.items.firstIndex(where: { $0.id == entry.task.id }),
              let stepIndex = planner.items[taskIndex].steps.firstIndex(where: { $0.id == step.id }) else { return }
        if planner.items[taskIndex].isDone {
            message("Reopen the task to change its steps.", reveal: entry.task.id)
            return
        }
        planner.items[taskIndex].steps[stepIndex].isDone.toggle()
    }

    func requestTaskDeletion(_ id: UUID) {
        guard let index = planner.items.firstIndex(where: { $0.id == id }) else { return }
        let item = planner.items[index]
        guard item.steps.isEmpty else {
            sheet = .removeTask(item)
            return
        }

        let nextID = planner.items.dropFirst(index + 1).first?.id
        let draft = stepDrafts[id]
        let link = PlanID(taskID: id)
        let wasLinked = timer.clock.links.contains(link)
        deleteTask(id)
        let unlinkedClock = wasLinked ? timer.clock : nil
        message("Deleted “\(item.title)”.") { [weak self] in
            guard let self, !planner.items.contains(where: { $0.id == id }) else { return }
            notice = nil
            var restored = item
            if let listID = item.listID, !planner.lists.contains(where: { $0.id == listID }) {
                restored.listID = nil
            }
            let position = planner.items.firstIndex { $0.id == nextID } ?? planner.items.endIndex
            planner.items.insert(restored, at: position)
            stepDrafts[id] = draft
            // Restore the link only if the countdown is unchanged and still valid.
            let now = Date()
            if let unlinkedClock, timer.clock == unlinkedClock, (unlinkedClock.deadline ?? .distantFuture) > now {
                timer.link(link, at: now)
            }
        }
    }

    func deleteTask(_ id: UUID) {
        if selectedTaskID == id { selectedTaskID = nil }
        if notice?.revealID == id { notice = nil }
        stepDrafts[id] = nil
        planner.items.removeAll { $0.id == id }
    }

    func toggle(_ item: Todo) {
        if selectedTaskID == item.id { selectedTaskID = nil }
        if let id = planner.toggle(item.id, at: Date(), calendar: schedule.calendar),
           let next = planner.items.first(where: { $0.id == id }), let day = next.day {
            message("Next occurrence on \(label(day, relative: false)).", reveal: id)
        }
        if taskCompletionSoundEnabled, planner.items.first(where: { $0.id == item.id })?.isDone == true {
            playTaskCompletionSound()
        }
    }

    func label(_ day: Day, relative: Bool = true) -> String {
        let cal = schedule.calendar
        let date = day.start(in: cal)
        if relative {
            if day == schedule.today { return "Today" }
            if cal.isDateInTomorrow(date) { return "Tomorrow" }
            if cal.isDateInYesterday(date) { return "Yesterday" }
        }
        return day.year == schedule.today.year ? date.formatted(.dateTime.month(.abbreviated).day())
            : date.formatted(date: .abbreviated, time: .omitted)
    }

    func timeLabel(_ date: Date) -> String {
        let day = Day(date, in: schedule.calendar)
        let time = date.formatted(date: .omitted, time: .shortened)
        return day == schedule.today ? time : "\(label(day)) · \(time)"
    }
}
