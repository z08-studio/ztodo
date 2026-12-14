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

enum SettingsPage: Hashable { case general, calendars }

enum EditorSheet: Identifiable {
    case list(TaskList?)
    case removeList(TaskList)
    case removeTask(Todo)
    case calendar(EventDraft)

    var id: String {
        switch self {
        case .list(let list): "list-\(list?.id.uuidString ?? "new")"
        case .removeList(let list): "remove-\(list.id)"
        case .removeTask(let item): "remove-\(item.id)"
        case .calendar(let draft): "event-\(draft.id)"
        }
    }
}

@MainActor @Observable
final class Workspace {
    var planner: Planner { didSet { queueSave() } }
    private(set) var loadError: String?
    private(set) var saveError: String?
    private(set) var schedule: Schedule
    let calendars = Calendars()
    var section = SectionID.today
    var selectedTaskID: UUID?
    var selectedTask: Todo? {
        guard let selectedTaskID else { return nil }
        return planner.items.first { $0.id == selectedTaskID }
    }
    var stepDrafts: [UUID: String] = [:]
    var sheet: EditorSheet?
    var settingsPage = SettingsPage.general
    var isSearching = false
    var query = ""
    var focusComposer = 0
    var showCompleted = false
    var notice: String?
    var revealID: UUID?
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

    @ObservationIgnored var updateLevel: () -> Void = {}
    @ObservationIgnored var resetWindow: () -> Void = {}
    @ObservationIgnored var showSettings: (SettingsPage) -> Void = { _ in }
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private var dismissNotice: Task<Void, Never>?
    @ObservationIgnored private var dirty = false
    @ObservationIgnored private let defaults = UserDefaults.standard
    let storage: Storage

    init(storage: Storage = Storage(url: URL.applicationSupportDirectory.appending(path: "Ztodo/tasks.json"))) {
        self.storage = storage
        let defaults = UserDefaults.standard
        floats = defaults.bool(forKey: "floats")
        appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        let weekday = defaults.integer(forKey: "firstWeekday") == 1 ? 1 : 2
        firstWeekday = weekday
        schedule = Self.makeSchedule(firstWeekday: weekday)
        do {
            planner = try storage.load()
        } catch {
            planner = Planner()
            loadError = error.localizedDescription
        }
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
            planner = try storage.load()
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
        selectedTaskID = nil
        notice = nil
        isSearching = false
        query = ""
        showCompleted = false
    }

    func newTask() {
        isSearching = false
        query = ""
        focusComposer += 1
    }

    func message(_ text: String, reveal: UUID? = nil) {
        notice = text
        revealID = reveal
        dismissNotice?.cancel()
        dismissNotice = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            self?.notice = nil
        }
    }

    func checkVisibility(_ id: UUID) {
        guard let item = planner.items.first(where: { $0.id == id }),
              !item.belongs(to: section, schedule: schedule) else { return }
        // A date or step edit can move the task out of the current list mid-edit.
        // Keep its inspector available until the user closes it or changes selection.
        message("Saved in \(title(for: item.listID.map(SectionID.list) ?? .tasks)).", reveal: item.id)
    }

    func deleteTask(_ id: UUID) {
        if selectedTaskID == id { selectedTaskID = nil }
        if revealID == id { notice = nil; revealID = nil }
        stepDrafts[id] = nil
        planner.items.removeAll { $0.id == id }
    }

    func toggle(_ item: Todo) {
        if selectedTaskID == item.id { selectedTaskID = nil }
        if let id = planner.toggle(item.id, at: Date(), calendar: schedule.calendar),
           let next = planner.items.first(where: { $0.id == id }), let day = next.day {
            message("Next occurrence on \(label(day, relative: false)).", reveal: id)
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
