import SwiftUI
import ZtodoCore

struct TaskRow: View {
    let workspace: Workspace
    @Binding var item: Todo
    @State private var showDate = false
    @State private var hovering = false
    @State private var stepTitle = ""
    @FocusState private var addingStep: Bool

    private var expanded: Bool { workspace.expanded == item.id }
    private var calendar: Calendar { workspace.schedule.calendar }
    private var finished: Int { item.steps.filter(\.isDone).count }
    private var nextStep: Step? {
        let timed = item.steps.filter { !$0.isDone && $0.time != nil }.sorted {
            ($0.time ?? .distantFuture) < ($1.time ?? .distantFuture)
        }
        return timed.first { step in
            guard let time = step.time else { return false }
            return workspace.schedule.includes(Day(time, in: calendar), in: workspace.section)
        } ?? timed.first
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                CheckButton(done: item.isDone, title: item.title) { workspace.toggle(item) }
                if expanded {
                    TitleEditor(title: $item.title, placeholder: "Task name")
                        .font(.system(size: 14, weight: .semibold))
                    IconButton("trash", "Delete task", color: Ink.muted) { workspace.sheet = .removeTask(item) }
                    IconButton("chevron.up", "Collapse task", action: toggle)
                } else {
                    Button(action: toggle) {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title)
                                    .font(.system(size: 14, weight: .regular))
                                    .strikethrough(item.isDone)
                                    .foregroundStyle(item.isDone ? Ink.muted : Ink.text)
                                    .lineLimit(2)
                                metadata
                            }
                            Spacer(minLength: 2)
                            if !item.notes.isEmpty {
                                Image(systemName: "note.text").help("Has notes")
                            }
                            if !item.steps.isEmpty {
                                Label("\(finished)/\(item.steps.count)", systemImage: "checklist").monospacedDigit()
                            }
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .medium))
                                .frame(width: 24)
                        }
                        .font(.system(size: 11.5))
                        .foregroundStyle(Ink.muted)
                        .frame(minHeight: 26)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Show notes, schedule and steps")
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            if expanded { details }
            Rule()
        }
        .background(expanded ? Ink.raised : hovering ? Ink.sidebar.opacity(0.75) : .clear)
        .onHover { hovering = $0 }
        .contextMenu {
            Button(expanded ? "Collapse" : "Edit Task", action: toggle)
            Button(item.isDone ? "Reopen" : "Complete") { workspace.toggle(item) }
            if !item.isDone {
                Button("Plan for Today") { plan(workspace.schedule.today) }
                Button("Plan for Tomorrow") { plan(Day(workspace.schedule.todayInterval.end, in: calendar)) }
            }
            Divider()
            Button("Delete Task…", role: .destructive) { workspace.sheet = .removeTask(item) }
        }
    }

    @ViewBuilder private var metadata: some View {
        let showDay = item.day != nil && (workspace.section != .today || item.day != workspace.schedule.today)
        let showList = item.listID != nil && workspace.section.listID == nil
        let timed = !item.isDone ? nextStep : nil
        if showDay || showList || item.rule != .never || timed != nil {
            HStack(spacing: 10) {
                if let day = item.day, showDay {
                    Label(workspace.label(day), systemImage: "calendar")
                        .foregroundStyle(day < workspace.schedule.today && !item.isDone ? Ink.danger : Ink.muted)
                }
                if item.rule != .never { Label(item.rule.rawValue, systemImage: "repeat") }
                if let step = timed, let time = step.time {
                    Label("\(workspace.timeLabel(time))  \(step.title)", systemImage: "clock").foregroundStyle(Ink.blue)
                }
                if let id = item.listID, showList {
                    Label(workspace.title(for: .list(id)), systemImage: "list.bullet")
                }
            }
            .labelStyle(.titleAndIcon).lineLimit(1)
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 6) {
                Button { showDate = true } label: {
                    ToolLabel(icon: "calendar", text: item.day.map { workspace.label($0) } ?? "Date",
                              active: item.day != nil)
                }
                .buttonStyle(.plain).fixedSize().help("Set task date")
                .popover(isPresented: $showDate) {
                    DayPicker(schedule: workspace.schedule, day: item.day, save: plan)
                }
                if !item.isDone { repeatMenu }
                listMenu
                Spacer(minLength: 0)
                if let day = item.day {
                    CalendarButton(workspace: workspace, title: item.title, date: day.start(in: calendar), allDay: true)
                }
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "note.text").foregroundStyle(Ink.muted).padding(.top, 2)
                TextField("Add notes", text: $item.notes, axis: .vertical)
                    .textFieldStyle(.plain).lineLimit(1...12)
                    .font(.system(size: 13))
                    .accessibilityLabel("Task notes")
            }
            .padding(.vertical, 3)
            Rule()
            HStack(spacing: 8) {
                Text("Steps").font(.system(size: 12, weight: .semibold))
                if !item.steps.isEmpty {
                    Text("\(finished) of \(item.steps.count)").foregroundStyle(Ink.muted)
                    ProgressView(value: Double(finished), total: Double(item.steps.count))
                        .progressViewStyle(.linear).frame(width: 56).controlSize(.small)
                }
                Spacer()
            }
            .font(.system(size: 11))
            VStack(spacing: 2) {
                if !item.steps.isEmpty {
                    StepList(workspace: workspace, item: $item)
                }
                HStack(spacing: 7) {
                    Image(systemName: "plus").foregroundStyle(Ink.blue).frame(width: 18)
                    TextField("Add a step", text: $stepTitle)
                        .textFieldStyle(.plain).focused($addingStep).onSubmit { addStep() }
                        .onExitCommand { stepTitle = ""; addingStep = false }
                    if !stepTitle.isEmpty {
                        IconButton("return", "Save step", color: Ink.blue, action: addStep)
                    }
                }
                .padding(.leading, 25)
                .frame(minHeight: 28)
                .contentShape(Rectangle())
                .onTapGesture { addingStep = true }
            }
        }
        .padding(.leading, 38).padding(.trailing, 12).padding(.bottom, 12)
    }

    private var repeatMenu: some View {
        Menu {
            ForEach(RepeatRule.allCases, id: \.self) { rule in
                Button {
                    item.repeatEvery(rule, starting: workspace.schedule.today)
                } label: {
                    if rule == item.rule { Label(rule.rawValue, systemImage: "checkmark") }
                    else { Text(rule.rawValue) }
                }
            }
        } label: {
            ToolLabel(icon: "repeat", text: item.rule == .never ? "Repeat" : item.rule.rawValue,
                      active: item.rule != .never)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Repeat")
    }

    private var listMenu: some View {
        Menu {
            Button { move(to: nil) } label: {
                if item.listID == nil { Label("Tasks", systemImage: "checkmark") } else { Text("Tasks") }
            }
            ForEach(workspace.planner.lists) { list in
                Button { move(to: list.id) } label: {
                    if item.listID == list.id { Label(list.name, systemImage: "checkmark") }
                    else { Text(list.name) }
                }
            }
        } label: {
            ToolLabel(icon: "list.bullet", text: workspace.title(for: item.listID.map(SectionID.list) ?? .tasks),
                      active: item.listID != nil)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .frame(maxWidth: 135, alignment: .leading)
        .help("Move to list")
    }

    private func toggle() { workspace.expanded = expanded ? nil : item.id }

    private func plan(_ date: Day?) {
        if item.rule != .never && date == nil { workspace.message("Removed date and repeat schedule.") }
        item.schedule(on: date)
        workspace.checkVisibility(item.id)
    }

    private func move(to id: UUID?) {
        item.listID = id
        workspace.checkVisibility(item.id)
    }

    private func addStep() {
        let title = stepTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        item.steps.append(Step(title))
        stepTitle = ""
        addingStep = true
    }
}

struct CalendarButton: View {
    let workspace: Workspace
    let title: String
    let date: Date
    let allDay: Bool

    var body: some View {
        let needsSetup = workspace.calendars.writable.isEmpty
        IconButton("calendar.badge.plus", needsSetup ? "Choose a writable calendar in Settings" : "Add to calendar") {
            if needsSetup {
                workspace.showSettings(.calendars)
            } else {
                workspace.sheet = .calendar(EventDraft(title: title, date: date,
                                                       allDay: allDay, calendar: workspace.schedule.calendar))
            }
        }
    }
}

struct TitleEditor: View {
    @Binding var title: String
    let placeholder: String
    @State private var text: String
    @FocusState private var focused: Bool

    init(title: Binding<String>, placeholder: String) {
        _title = title
        self.placeholder = placeholder
        _text = State(initialValue: title.wrappedValue)
    }

    var body: some View {
        TextField(placeholder, text: $text, axis: .vertical)
            .lineLimit(1...5)
            .textFieldStyle(.plain)
            .focused($focused)
            .onChange(of: text) { _, new in
                let name = new.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty && name != title { title = name }
            }
            .onChange(of: focused) { _, editing in if !editing { text = title } }
            .onSubmit { focused = false }
    }
}
