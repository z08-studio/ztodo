import SwiftUI
import ZtodoCore

struct TaskPanel: View {
    let workspace: Workspace
    @Binding private var item: Todo
    @State private var showDate = false
    @State private var showRepeat = false
    @FocusState private var addingStep: Bool
    @FocusState private var editingNotes: Bool

    init(workspace: Workspace, task: Todo) {
        self.workspace = workspace
        // Pin edits to this identity even while the list is reordered or the next task is selected.
        _item = Binding(get: { workspace.planner.items.first { $0.id == task.id } ?? task }, set: { edit in
            guard edit.id == task.id, let index = workspace.planner.items.firstIndex(where: { $0.id == task.id }) else { return }
            workspace.planner.items[index] = edit
        })
    }

    private var calendar: Calendar { workspace.schedule.calendar }
    private var stepDraft: Binding<String> {
        let id = item.id
        return Binding(get: { workspace.stepDrafts[id] ?? "" }, set: { text in
            workspace.stepDrafts[id] = text.isEmpty ? nil : text
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                if let id = item.listID { ListMarker(color: workspace.planner.tint(for: id), size: 10) }
                else { Image(systemName: "tray.fill").foregroundStyle(Ink.blue) }
                listMenu
                Spacer(minLength: 0)
                if !item.isDone {
                    TimerLinkAction(workspace: workspace, id: PlanID(taskID: item.id), style: .icon)
                }
                IconButton("trash", "Delete task", color: Ink.muted) { workspace.requestTaskDeletion(item.id) }
                IconButton("xmark", "Close task details (Esc)") { workspace.selectedTaskID = nil }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .frame(height: 50)
            Rule()
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(alignment: .top, spacing: 8) {
                            CheckButton(done: item.isDone, title: item.title) { workspace.toggle(item) }
                            TitleEditor(title: $item.title, placeholder: "Task name")
                                .font(.system(size: 19, weight: .semibold, design: .rounded))
                                .strikethrough(item.isDone)
                            TaskStarButton(workspace: workspace, task: item)
                        }
                        .id("task-title")
                        if !item.isDone {
                            TaskPlanActions(workspace: workspace, entry: PlanEntry(item), style: .panel)
                        }
                        schedule
                        Rule().opacity(0.8)
                        steps
                        notes
                    }
                    .padding(16)
                }
                .onChange(of: workspace.selectedEntryID?.stepID, initial: true) { previous, id in
                    if let id { scroll.scrollTo(id, anchor: .center) }
                    else if previous != nil { scroll.scrollTo("task-title", anchor: .top) }
                }
                .onChange(of: workspace.revealSelection) { _, _ in
                    if let id = workspace.selectedEntryID?.stepID { scroll.scrollTo(id, anchor: .center) }
                    else { scroll.scrollTo("task-title", anchor: .top) }
                }
                .onChange(of: item.steps.count) { previous, count in
                    if count > previous { scroll.scrollTo("add-step") }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Task details")
    }

    private var schedule: some View {
        HStack(spacing: 10) {
            Button { showDate = true } label: {
                ToolLabel(icon: "calendar", text: item.day.map { workspace.label($0) } ?? "Date",
                          active: item.day != nil)
            }
            .buttonStyle(.plain).actionHint(item.day == nil ? "Set task date" : "Change task date")
            .accessibilityHint("Choose a task date")
            .popover(isPresented: $showDate) {
                DayPicker(schedule: workspace.schedule, day: item.day) { workspace.plan(PlanID(taskID: item.id), on: $0) }
            }
            if !item.isDone { repeatButton }
            Spacer(minLength: 0)
            if let day = item.day {
                CalendarButton(workspace: workspace, title: item.title, date: day.start(in: calendar), allDay: true)
            }
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checklist").foregroundStyle(Ink.green)
                Text("Steps").font(.system(size: 14, weight: .semibold))
                Spacer()
                if !item.steps.isEmpty {
                    let count = item.steps.count
                    let done = item.completedStepCount
                    Text("\(done) of \(count)").monospacedDigit().foregroundStyle(Ink.green)
                        .accessibilityLabel("\(done) of \(count) steps complete")
                    Capsule().fill(Ink.mint.opacity(0.16))
                        .frame(width: 62, height: 5)
                        .overlay(alignment: .leading) {
                            Capsule().fill(Ink.mint).frame(width: 62 * CGFloat(done) / CGFloat(count))
                        }
                        .accessibilityHidden(true)
                }
            }
            .font(.system(size: 12.5, weight: .medium))
            let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
            VStack(spacing: 0) {
                if !item.steps.isEmpty {
                    StepList(workspace: workspace, item: $item)
                }
                addStepField
            }
            .background(Ink.paper.opacity(0.8), in: shape)
            .overlay { shape.strokeBorder(Ink.border.opacity(0.65)).allowsHitTesting(false) }
        }
    }

    private var addStepField: some View {
        HStack(spacing: 7) {
            Image(systemName: "plus").foregroundStyle(Ink.blue).frame(width: 18)
                .actionHint("Type a step and press Return to add it")
            TextField("Add a step", text: stepDraft, prompt: Text("Add a step").foregroundStyle(Ink.muted))
                .textFieldStyle(.plain).focused($addingStep).onSubmit { addStep() }
                .onExitCommand { workspace.selectedTaskID = nil }
            if !stepDraft.wrappedValue.isEmpty {
                IconButton("return", "Add step (Return)", color: Ink.blue, action: addStep)
            }
        }
        .padding(.leading, StepList.handleWidth)
        .padding(.trailing, 8)
        .frame(minHeight: 38)
        .contentShape(Rectangle())
        .onTapGesture { addingStep = true }
        .id("add-step")
        .overlay {
            if addingStep {
                RoundedRectangle(cornerRadius: 9).strokeBorder(Ink.blue).padding(2)
                    .allowsHitTesting(false)
            }
        }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "note.text").foregroundStyle(Ink.amber)
                Text("Notes").font(.system(size: 14, weight: .semibold))
            }
            TextField("Add notes", text: $item.notes, prompt: Text("Add notes").foregroundStyle(Ink.muted),
                      axis: .vertical)
                .textFieldStyle(.plain).lineLimit(3...12)
                .focused($editingNotes)
                .font(.system(size: 13.5))
                .padding(12)
                .background(Ink.paper, in: RoundedRectangle(cornerRadius: 11))
                .overlay {
                    RoundedRectangle(cornerRadius: 11).strokeBorder(editingNotes ? Ink.blue : Ink.border)
                        .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
                .onTapGesture { editingNotes = true }
                .accessibilityLabel("Task notes")
        }
    }

    private var repeatButton: some View {
        let recurrence = item.recurrence(in: calendar)
        let summary = recurrence?.summary(in: calendar) ?? "Repeat"
        return Button { showRepeat = true } label: {
            ViewThatFits(in: .horizontal) {
                ToolLabel(icon: "repeat", text: summary, active: item.rule != .never).fixedSize()
                if let recurrence {
                    ToolLabel(icon: "repeat", text: recurrence.frequency, active: true).fixedSize()
                }
                ToolLabel(icon: "repeat", text: item.rule == .never ? "Repeat" : item.rule.rawValue,
                          active: item.rule != .never)
            }
        }
        .buttonStyle(.plain)
        .actionHint(recurrence == nil ? "Set a repeat schedule" : "Change repeat schedule · \(summary)")
        .accessibilityLabel("Repeat")
        .accessibilityValue(item.rule == .never ? "Never" : summary)
        .popover(isPresented: $showRepeat) {
            RepeatEditor(task: item, schedule: workspace.schedule) { pattern, start in
                if item.setRecurrence(pattern, starting: start, in: calendar) {
                    workspace.checkVisibility(item.id)
                }
            }
        }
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
            Text(workspace.title(for: item.listID.map(SectionID.list) ?? .tasks))
                .font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .fixedSize(horizontal: false, vertical: true)
        .actionHint("Move task to another list")
        .accessibilityHint("Move task to another list")
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func move(to id: UUID?) {
        item.listID = id
        workspace.checkVisibility(item.id)
    }

    private func addStep() {
        let title = stepDraft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        item.steps.append(Step(title))
        workspace.stepDrafts[item.id] = nil
        addingStep = true
    }
}

struct CalendarButton: View {
    let workspace: Workspace
    let title: String
    let date: Date
    let allDay: Bool
    var inMenu = false

    var body: some View {
        let needsSetup = workspace.calendars.exportDestinations.isEmpty
        let add = {
            if needsSetup {
                workspace.showSettings(.calendars)
            } else {
                workspace.sheet = .calendar(EventDraft(title: title, date: date,
                                                       allDay: allDay, calendar: workspace.schedule.calendar))
            }
        }
        if inMenu {
            Button(needsSetup ? "Set Up Calendar…" : "Add to Calendar…", systemImage: "calendar.badge.plus", action: add)
        } else {
            IconButton("calendar.badge.plus", needsSetup ? "Choose a writable calendar in Settings" : "Add to calendar",
                       action: add)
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
