import SwiftUI
import ZtodoCore

struct SheetView: View {
    let workspace: Workspace
    let sheet: EditorSheet
    @State private var title = ""
    @State private var color = ListColor.ocean

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch sheet {
            case .list(let list):
                HStack {
                    ListMarker(color: color.swatch, size: 14)
                    Text(list == nil ? "New List" : "Edit List").font(.title3.bold())
                }
                TextField("List name", text: $title)
                    .onAppear {
                        title = list?.name ?? ""
                        color = list?.tint ?? ListColor.suggested(for: workspace.planner.lists)
                    }
                    .textFieldStyle(.roundedBorder)
                ListColorPicker(selection: $color)
                actions(list == nil ? "Create" : "Save", disabled: name.isEmpty) {
                    if let list, let i = workspace.planner.lists.firstIndex(where: { $0.id == list.id }) {
                        workspace.planner.lists[i].name = name
                        workspace.planner.lists[i].colorName = color.rawValue
                    } else {
                        let new = TaskList(name: name, colorName: color.rawValue)
                        workspace.planner.lists.append(new)
                        workspace.select(.list(new.id))
                    }
                }
            case .removeList(let list):
                Text("Delete “\(list.name)”?").font(.title3.bold()).lineLimit(3)
                Text("Its tasks will stay in Tasks, along with their steps and notes.")
                    .fixedSize(horizontal: false, vertical: true)
                actions("Delete List", destructive: true) {
                    workspace.removeList(list.id)
                }
            case .removeTask(let item):
                Text("Delete “\(item.title)”?").font(.title3.bold()).lineLimit(3)
                Text("This also deletes all steps and notes for this task.")
                actions("Delete Task", destructive: true) {
                    workspace.deleteTask(item.id)
                }
            case .calendar(let draft):
                CalendarSheet(workspace: workspace, draft: draft)
            }
        }
        .padding(20)
        .frame(width: 380)
        .background(InspectorSurface())
        .tint(Ink.blue)
    }

    private var name: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func actions(_ title: String, destructive: Bool = false, disabled: Bool = false,
                         action: @escaping () -> Void) -> some View {
        HStack {
            Spacer()
            Button("Cancel") { workspace.sheet = nil }.keyboardShortcut(.cancelAction)
            Button(title, role: destructive ? .destructive : nil) {
                action()
                workspace.sheet = nil
            }
            .keyboardShortcut(destructive ? nil : .defaultAction)
            .disabled(disabled)
        }
    }
}

private struct CalendarSheet: View {
    let workspace: Workspace
    let draft: EventDraft
    @State private var calendarID = ""
    @State private var error: String?
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add to Calendar").font(.title3.bold())
            Text(draft.title).lineLimit(3)
            Text(draft.allDay ? draft.start.formatted(date: .long, time: .omitted) + " · All day"
                 : draft.start.formatted(date: .abbreviated, time: .shortened) + " · 30 min")
                .font(.callout).foregroundStyle(.secondary)
            Picker("Calendar", selection: $calendarID) {
                Text("Choose calendar").tag("")
                ForEach(workspace.calendars.writable) { choice in
                    Text(choice.label).tag(choice.id)
                }
            }
            .disabled(saving)
            Text("Adds a one-time copy of the title and time. Notes stay private. Later changes in \(AppBrand.name) won’t update the event.")
                .fixedSize(horizontal: false, vertical: true)
                .font(.callout).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(Ink.danger) }
            HStack {
                Spacer()
                Button("Cancel") { workspace.sheet = nil }.keyboardShortcut(.cancelAction)
                Button("Add Event") {
                    saving = true
                    Task {
                        defer { saving = false }
                        do {
                            try await workspace.calendars.add(draft, to: calendarID)
                            workspace.sheet = nil
                            workspace.message("Event added.")
                            workspace.calendars.refresh(for: workspace.schedule.week)
                        } catch { self.error = error.localizedDescription }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!workspace.calendars.writable.contains { $0.id == calendarID })
            }
            .disabled(saving)
        }
        .interactiveDismissDisabled(saving)
    }
}

struct DayPicker: View {
    let schedule: Schedule
    let noDateTitle: String
    let save: (Day?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date

    init(schedule: Schedule, day: Day?, noDateTitle: String = "No date", save: @escaping (Day?) -> Void) {
        self.schedule = schedule
        self.noDateTitle = noDateTitle
        self.save = save
        _date = State(initialValue: (day ?? schedule.today).start(in: schedule.calendar))
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button("Today") { choose(schedule.today) }
                Button("Tomorrow") {
                    let tomorrow = schedule.todayInterval.end
                    choose(Day(tomorrow, in: schedule.calendar))
                }
                Button(noDateTitle) { choose(nil) }
            }
            DatePicker("Task date", selection: $date, displayedComponents: .date)
                .environment(\.calendar, schedule.calendar)
                .datePickerStyle(.graphical).labelsHidden()
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Set Date") { choose(Day(date, in: schedule.calendar)) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
        .fixedSize()
    }

    private func choose(_ day: Day?) {
        dismiss()
        save(day)
    }
}

struct StepTimePicker: View {
    let schedule: Schedule
    let save: (Date?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date

    init(schedule: Schedule, day: Day?, time: Date?, save: @escaping (Date?) -> Void) {
        self.schedule = schedule
        self.save = save
        let start = (day ?? schedule.today).start(in: schedule.calendar)
        let nextHour = schedule.calendar.dateInterval(of: .hour, for: Date())?.end ?? Date()
        let morning = schedule.calendar.date(bySettingHour: 9, minute: 0, second: 0, of: start) ?? start
        let nextHourDay = Day(nextHour, in: schedule.calendar)
        _date = State(initialValue: time ?? (day == nil || day == nextHourDay ? nextHour : morning))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Schedule step").font(.headline)
            DatePicker("Date and time", selection: $date, displayedComponents: [.date, .hourAndMinute])
                .labelsHidden().environment(\.calendar, schedule.calendar)
            HStack {
                Button("Clear") { dismiss(); save(nil) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Set Time") { dismiss(); save(date) }.keyboardShortcut(.defaultAction)
            }
        }.padding(14).fixedSize()
    }
}
