import SwiftUI
import ZtodoCore

struct TaskBoard: View {
    @Bindable var workspace: Workspace
    let compact: Bool
    @State private var isComposing = false
    @State private var createdTaskID: UUID?
    @State private var newTitle = ""
    @State private var planned: Day?
    @State private var showDate = false
    @FocusState private var focus: Field?
    @AppStorage("showAgenda") private var showAgenda = true
    private enum Field { case composer, search }

    private var dated: Bool { workspace.section == .today || workspace.section == .week }

    private var events: [AgendaEntry] {
        guard dated, !workspace.isSearching else { return [] }
        if workspace.section == .week { return workspace.calendars.entries }
        let today = workspace.schedule.todayInterval
        return workspace.calendars.entries.filter { $0.overlaps(today) }
    }

    var body: some View {
        let items = workspace.planner.items.filter {
            $0.belongs(to: workspace.section, schedule: workspace.schedule)
                && ($0.id == workspace.selectedTaskID || $0.matches(workspace.query))
        }
        let open = items.filter { !$0.isDone }
        let done = items.filter(\.isDone).sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
        VStack(spacing: 0) {
            header
            Rule()
            if workspace.isSearching { search }
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if !events.isEmpty { agenda }
                        if open.isEmpty && events.isEmpty {
                            EmptyBoard(section: workspace.section, hasCompleted: !done.isEmpty,
                                       searching: workspace.isSearching)
                        }
                        if workspace.section == .week {
                            weekRows(open)
                        } else {
                            ForEach(open) { item in row(item) }
                        }
                        if !workspace.isSearching {
                            newTaskControl.id(Field.composer)
                        }
                        if !done.isEmpty {
                            completedHeader(done.count)
                            if workspace.showCompleted {
                                ForEach(done) { item in row(item) }
                            }
                        }
                    }
                    .padding(.bottom, 16)
                }
                .onChange(of: workspace.selectedTaskID) { _, id in
                    guard let id else { return }
                    scroll.scrollTo(id)
                }
                .onChange(of: workspace.focusComposer) { _, _ in
                    isComposing = true
                    // Leaving search replaces the filtered rows and the scroll target.
                    DispatchQueue.main.async { scroll.scrollTo(Field.composer) }
                }
                .onChange(of: createdTaskID) { _, id in
                    if let id { DispatchQueue.main.async { scroll.scrollTo(id) } }
                }
                .id(workspace.section)
            }
            if let notice = workspace.notice {
                Rule()
                HStack(spacing: 8) {
                    Text(notice).lineLimit(1)
                    if let id = workspace.revealID {
                        Button("Show") {
                            workspace.select(.tasks)
                            workspace.selectedTaskID = id
                        }
                        .buttonStyle(.plain).foregroundStyle(Ink.blue)
                    }
                    Spacer()
                    IconButton("xmark", "Dismiss") { workspace.notice = nil }
                }
                .font(.system(size: 12))
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .background(Ink.sidebar)
            }
        }
        .onAppear { planned = workspace.schedule.defaultDay(in: workspace.section) }
        .onChange(of: workspace.section) { _, section in
            if cleanTitle.isEmpty { isComposing = false }
            planned = workspace.schedule.defaultDay(in: section)
        }
        .onChange(of: workspace.schedule.today) { previous, _ in
            if dated && planned == previous { planned = workspace.schedule.today }
        }
        .onChange(of: workspace.query) { _, query in
            if let task = workspace.selectedTask, !task.matches(query) { workspace.selectedTaskID = nil }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(workspace.title(for: workspace.section)).font(.system(size: 16, weight: .semibold)).lineLimit(1)
            if !compact && workspace.section == .today {
                Text(workspace.schedule.today.start(in: workspace.schedule.calendar)
                    .formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .foregroundStyle(Ink.muted).lineLimit(1)
            } else if !compact && workspace.section == .week {
                let week = workspace.schedule.week
                Text((week.start..<week.end.addingTimeInterval(-1)).formatted(.interval.month().day()))
                    .foregroundStyle(Ink.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
            if let list = workspace.planner.lists.first(where: { $0.id == workspace.section.listID }) {
                Menu {
                    Button("Rename List…") { workspace.sheet = .list(list) }
                    Button("Delete List…", role: .destructive) { workspace.sheet = .removeList(list) }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 24, height: 24)
                }
                .menuIndicator(.hidden).menuStyle(.borderlessButton).fixedSize()
                .help("List options")
            }
            if dated && !workspace.calendars.enabled.isEmpty {
                IconButton("calendar", "Manage calendars") { workspace.showSettings(.calendars) }
            }
            IconButton(workspace.isSearching ? "xmark" : "magnifyingglass",
                       workspace.isSearching ? "Close search" : "Find in list (⌘F)") {
                workspace.query = ""
                workspace.isSearching.toggle()
            }
        }
        .font(.system(size: 12))
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .frame(height: 44)
    }

    private var search: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Ink.muted)
            TextField("Search tasks, steps and notes", text: $workspace.query)
                .textFieldStyle(.plain).focused($focus, equals: .search)
                .task { await focusField(.search) }
                .onExitCommand { workspace.query = ""; workspace.isSearching = false }
            if !workspace.query.isEmpty {
                IconButton("xmark.circle.fill", "Clear search") { workspace.query = "" }
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 46)
        .background(Ink.raised)
    }

    private var newTaskControl: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            if isComposing {
                composer
            } else {
                Button(action: workspace.newTask) {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                        Text("New task")
                        Text("⌘N").font(.system(size: 11, design: .monospaced)).opacity(0.7)
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Ink.blue)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Ink.soft, in: RoundedRectangle(cornerRadius: 5))
                    .overlay { RoundedRectangle(cornerRadius: 5).stroke(Ink.accentBorder) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("New task (⌘N)")
                .accessibilityLabel("New task")
            }
        }
        .frame(height: 40)
        .padding(.leading, compact ? 8 : 14)
        .padding(.trailing, compact ? 14 : 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private func focusField(_ field: Field) async {
        // Let AppKit attach the new text field before it becomes first responder.
        await Task.yield()
        guard !Task.isCancelled else { return }
        focus = field
    }

    private var composer: some View {
        HStack(spacing: 8) {
            TextField("Add a task", text: $newTitle)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($focus, equals: .composer)
                .task(id: workspace.focusComposer) { await focusField(.composer) }
                .onSubmit { createTask() }
                .onExitCommand(perform: closeComposer)
            Button { showDate = true } label: {
                if compact {
                    Image(systemName: planned == nil ? "calendar" : "calendar.badge.checkmark")
                        .foregroundStyle(planned == nil ? Ink.muted : Ink.blue)
                        .frame(width: 24, height: 24)
                        .accessibilityLabel(planned.map { workspace.label($0) } ?? "Date")
                } else {
                    ToolLabel(icon: "calendar", text: planned.map { workspace.label($0) } ?? "Date", active: planned != nil)
                }
            }
            .buttonStyle(.plain)
            .help(planned.map { workspace.label($0) } ?? "Plan for a day")
            .popover(isPresented: $showDate) {
                DayPicker(schedule: workspace.schedule, day: planned) { planned = $0; focus = .composer }
            }
            IconButton("return", "Save task", color: Ink.blue, action: createTask)
                .disabled(cleanTitle.isEmpty)
            IconButton("xmark", "Cancel new task", action: closeComposer)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: 480)
        .frame(height: 40)
        .background(Ink.raised, in: RoundedRectangle(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).stroke(focus == .composer ? Ink.blue.opacity(0.6) : Ink.border) }
    }

    private var cleanTitle: String { newTitle.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func createTask() {
        guard !cleanTitle.isEmpty else { return }
        let item = Todo(cleanTitle, listID: workspace.section.listID, day: planned)
        workspace.planner.items.insert(item, at: 0)
        createdTaskID = item.id
        workspace.checkVisibility(item.id)
        closeComposer()
    }

    private func closeComposer() {
        focus = nil
        isComposing = false
        newTitle = ""
        planned = workspace.schedule.defaultDay(in: workspace.section)
    }

    private func row(_ item: Todo) -> some View {
        TaskRow(workspace: workspace, item: item, compact: compact)
            .padding(.horizontal, compact ? 8 : 14)
            .id(item.id)
    }

    private func weekRows(_ items: [Todo]) -> some View {
        let schedule = workspace.schedule
        let groups = Dictionary(grouping: items) { $0.visibleDay(in: .week, schedule: schedule) ?? schedule.today }
        return ForEach(groups.keys.sorted(), id: \.self) { day in
            let date = day.start(in: schedule.calendar)
            Text(date.formatted(.dateTime.weekday(.wide).month().day()))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(day == schedule.today ? Ink.blue : Ink.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 22).padding(.vertical, 9)
            ForEach(groups[day] ?? []) { item in row(item) }
        }
    }

    private func completedHeader(_ count: Int) -> some View {
        Button {
            workspace.showCompleted.toggle()
            if !workspace.showCompleted && workspace.selectedTask?.isDone == true {
                workspace.selectedTaskID = nil
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: workspace.showCompleted ? "chevron.down" : "chevron.right").font(.caption2)
                Text("Completed").fontWeight(.medium)
                Text("\(count)").monospacedDigit()
                Spacer()
            }
            .font(.system(size: 12))
            .foregroundStyle(Ink.muted)
            .padding(.horizontal, 22).frame(height: 37)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 6)
    }

    private var agenda: some View {
        VStack(spacing: 5) {
            Button { showAgenda.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: showAgenda ? "chevron.down" : "chevron.right").font(.caption2)
                    Text("Calendar").fontWeight(.medium)
                    Text("\(events.count)").monospacedDigit()
                    Spacer()
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(Ink.muted)
            if showAgenda {
                ForEach(events) { event in
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 1.5).fill(Color(cgColor: event.calendar.color))
                            .frame(width: 3, height: 15)
                        if workspace.section == .week {
                            Text(max(event.start, workspace.schedule.week.start).formatted(.dateTime.weekday()))
                                .foregroundStyle(Ink.muted).frame(minWidth: 30, alignment: .leading)
                        }
                        Text(event.allDay ? "All day" : (event.start..<event.end).formatted(.interval.hour().minute()))
                            .monospacedDigit().foregroundStyle(Ink.secondary)
                        Text(event.title).lineLimit(1)
                        Spacer()
                    }
                    .frame(minHeight: 21)
                    .help("\(event.title) · \(event.calendar.label)")
                }
            }
            Rule().padding(.top, 4)
        }
        .font(.system(size: 12)).padding(.horizontal, 22).padding(.bottom, 6)
    }
}

private struct EmptyBoard: View {
    let section: SectionID
    let hasCompleted: Bool
    let searching: Bool

    private var title: String {
        if searching { return "No matching tasks" }
        if hasCompleted { return "All tasks complete" }
        switch section {
        case .today: return "What’s on for today?"
        case .week: return "Plan your week"
        case .tasks, .list: return "No tasks yet"
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: searching ? "magnifyingglass" : hasCompleted ? "checkmark.seal" :
                    section == .today ? "sunrise.fill" : section == .week ? "calendar" : "checklist")
                .symbolRenderingMode(.palette)
                .foregroundStyle(Ink.blue, .orange)
                .font(.system(size: 34, weight: .light))
                .frame(height: 42)
                .accessibilityHidden(true)
            Text(title).font(.system(size: 15, weight: .semibold))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 42)
    }
}
