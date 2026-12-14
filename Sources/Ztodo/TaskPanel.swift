import SwiftUI
import ZtodoCore

struct TaskPanel: View {
    let workspace: Workspace
    @Binding private var item: Todo
    @State private var showDate = false
    @FocusState private var addingStep: Bool

    init(workspace: Workspace, task: Todo) {
        self.workspace = workspace
        // Pin edits to this identity even while the list is reordered or the next task is selected.
        _item = Binding(get: { workspace.planner.items.first { $0.id == task.id } ?? task }, set: { edit in
            guard edit.id == task.id, let index = workspace.planner.items.firstIndex(where: { $0.id == task.id }) else { return }
            workspace.planner.items[index] = edit
        })
    }

    private var calendar: Calendar { workspace.schedule.calendar }
    private var finished: Int { item.steps.filter(\.isDone).count }
    private var stepDraft: Binding<String> {
        let id = item.id
        return Binding(get: { workspace.stepDrafts[id] ?? "" }, set: { text in
            workspace.stepDrafts[id] = text.isEmpty ? nil : text
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                listMenu
                Spacer(minLength: 0)
                IconButton("trash", "Delete task", color: Ink.muted) { workspace.sheet = .removeTask(item) }
                IconButton("xmark", "Close task details") { workspace.selectedTaskID = nil }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .frame(height: 44)
            Rule()
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top, spacing: 8) {
                            CheckButton(done: item.isDone, title: item.title) { workspace.toggle(item) }
                            TitleEditor(title: $item.title, placeholder: "Task name")
                                .font(.system(size: 16, weight: .semibold))
                                .padding(.top, 2)
                                .strikethrough(item.isDone)
                        }
                        schedule
                        Rule()
                        steps
                        Rule()
                        notes
                    }
                    .padding(16)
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
            .buttonStyle(.plain).help("Set task date")
            .popover(isPresented: $showDate) {
                DayPicker(schedule: workspace.schedule, day: item.day, save: plan)
            }
            if !item.isDone { repeatMenu }
            Spacer(minLength: 0)
            if let day = item.day {
                CalendarButton(workspace: workspace, title: item.title, date: day.start(in: calendar), allDay: true)
            }
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Steps").font(.system(size: 12.5, weight: .semibold))
                Spacer()
                if !item.steps.isEmpty {
                    Text("\(finished) of \(item.steps.count)").monospacedDigit().foregroundStyle(Ink.muted)
                    ProgressView(value: Double(finished), total: Double(item.steps.count))
                        .progressViewStyle(.linear).frame(width: 56).controlSize(.small)
                }
            }
            .font(.system(size: 11))
            if !item.steps.isEmpty {
                StepList(workspace: workspace, item: $item)
            }
            HStack(spacing: 7) {
                Image(systemName: "plus").foregroundStyle(Ink.blue).frame(width: 18)
                TextField("Add a step", text: stepDraft)
                    .textFieldStyle(.plain).focused($addingStep).onSubmit { addStep() }
                    .onExitCommand { workspace.selectedTaskID = nil }
                if !stepDraft.wrappedValue.isEmpty {
                    IconButton("return", "Save step", color: Ink.blue, action: addStep)
                }
            }
            .padding(.leading, item.steps.isEmpty ? 0 : 25)
            .frame(minHeight: 28)
            .contentShape(Rectangle())
            .onTapGesture { addingStep = true }
            .id("add-step")
        }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notes").font(.system(size: 12.5, weight: .semibold))
            TextField("Add notes", text: $item.notes, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(2...12)
                .font(.system(size: 13))
                .padding(9)
                .background(Ink.paper, in: RoundedRectangle(cornerRadius: 5))
                .overlay { RoundedRectangle(cornerRadius: 5).stroke(Ink.border) }
                .accessibilityLabel("Task notes")
        }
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
            Label(workspace.title(for: item.listID.map(SectionID.list) ?? .tasks), systemImage: "list.bullet")
                .font(.system(size: 13, weight: .semibold)).lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help("Move to list")
    }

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
