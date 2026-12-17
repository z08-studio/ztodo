import SwiftUI
import ZtodoCore

struct TaskBoard: View {
    @Bindable var workspace: Workspace
    let width: CGFloat
    let height: CGFloat
    private var compact: Bool { width < 310 }
    @State private var newTitle = ""
    @State private var planned: Day?
    @State private var showDate = false
    @FocusState private var focus: Field?
    @AppStorage("showAgenda") private var showAgenda = true
    @AppStorage("weekView") private var weekView = WeekViewMode.list
    private enum Field { case composer, search }

    private var dated: Bool { workspace.section == .today || workspace.section == .week }
    private var showingBoard: Bool { workspace.section == .week && weekView == .board }

    private var events: [AgendaEntry] {
        guard dated, !workspace.isSearching else { return [] }
        if workspace.section == .week { return workspace.calendars.entries }
        let today = workspace.schedule.todayInterval
        return workspace.calendars.entries.filter { $0.overlaps(today) }
    }

    var body: some View {
        let sectionItems = workspace.planner.entries(in: workspace.section, schedule: workspace.schedule)
        let items = workspace.query.isEmpty ? sectionItems : sectionItems.filter {
            $0.id == workspace.selectedRowID || $0.matches(workspace.query)
        }
        let open = items.filter { !$0.isDone }
        let done = items.filter(\.isDone).sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
        VStack(spacing: 0) {
            header
            if workspace.hasInlineTimer {
                TodayOverview(workspace: workspace, tasks: sectionItems, width: width, height: height)
            }
            taskTools
            if dated && !workspace.isSearching && !workspace.calendars.accountErrors.isEmpty {
                HStack(spacing: 6) {
                    Button { workspace.showSettings(.calendars) } label: {
                        Label("Some calendars couldn’t refresh. Events may be out of date.", systemImage: "exclamationmark.triangle")
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    IconButton("arrow.clockwise", "Retry calendar refresh") {
                        workspace.calendars.refresh(for: workspace.schedule.week)
                    }.disabled(workspace.calendars.refreshing)
                }
                .font(.callout).foregroundStyle(Ink.amber)
                .padding(.horizontal, 16).padding(.bottom, 4)
            }
            if showingBoard {
                if workspace.isSearching && items.isEmpty {
                    EmptyBoard(section: .week, hasCompleted: false, searching: true)
                    Spacer()
                } else {
                    let columns = WeekColumn.group(schedule: workspace.schedule, open: open, done: done, events: events)
                    WeekBoard(workspace: workspace, columns: columns,
                              showAgenda: $showAgenda, addedEntryID: workspace.addedEntryID) { day in
                        planned = day
                        workspace.newTask()
                    }
                }
            } else {
                list(open: open, done: done)
            }
            if let notice = workspace.notice {
                Rule()
                HStack(spacing: 8) {
                    Text(notice.text).lineLimit(3)
                    if let undo = notice.undo {
                        Button("Undo", action: undo)
                            .buttonStyle(.plain).foregroundStyle(Ink.blue).fixedSize()
                    } else if let id = notice.revealID {
                        Button("Show") { workspace.showTaskInLibrary(id) }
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
        .onChange(of: workspace.focusComposer) { _, _ in focus = .composer }
        .onChange(of: workspace.section) { _, section in
            focus = nil
            planned = workspace.schedule.defaultDay(in: section)
        }
        .onChange(of: workspace.schedule.today) { previous, _ in
            if workspace.section == .today && planned == previous { planned = workspace.schedule.today }
        }
        .alert("Remove from the plan?", isPresented: Binding(
            get: { workspace.pendingPlanRemoval != nil },
            set: { if !$0 { workspace.pendingPlanRemoval = nil } }
        ), presenting: workspace.pendingPlanRemoval) { entry in
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { workspace.confirmPlanRemoval(entry) }
        } message: { entry in
            if entry.step != nil {
                Text("This clears the date and time for “\(entry.title)”. The step stays in its task.")
            } else {
                Text("This clears the date and repeat rule for “\(entry.title)”. The task stays in Tasks.")
            }
        }
        .onChange(of: workspace.query) { _, query in
            if let id = workspace.selectedRowID, let entry = workspace.planner.entry(for: id), !entry.matches(query) {
                workspace.selectedEntryID = nil
            }
        }
    }

    private func list(open: [PlanEntry], done: [PlanEntry]) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    if !events.isEmpty { agenda }
                    if workspace.section == .week {
                        weekRows(open)
                    } else {
                        ForEach(open) { item in row(item) }
                    }
                    if !done.isEmpty {
                        Section {
                            if workspace.showCompleted {
                                ForEach(done) { item in row(item) }
                            }
                        } header: {
                            CompletedDisclosure(workspace: workspace, count: done.count,
                                                layout: compact ? .compactList : .list)
                                .padding(.horizontal, compact ? 6 : 14)
                                .padding(.top, 6).padding(.bottom, 2)
                                .background(Ink.paper)
                        }
                    }
                    if open.isEmpty && events.isEmpty &&
                        (done.isEmpty || (!workspace.showCompleted && !workspace.isSearching)) {
                        EmptyBoard(section: workspace.section, hasCompleted: !done.isEmpty,
                                   searching: workspace.isSearching)
                    }
                }
                .padding(.bottom, 16)
            }
            .onChange(of: workspace.selectedRowID, initial: true) { _, id in
                guard let id else { return }
                scroll.scrollTo(id)
            }
            .onChange(of: workspace.revealSelection) { _, _ in
                focus = nil
                if let id = workspace.selectedRowID { scroll.scrollTo(id, anchor: .center) }
            }
            .onChange(of: workspace.addedEntryID) { _, id in
                if let id { DispatchQueue.main.async { scroll.scrollTo(id) } }
            }
            .onChange(of: workspace.showCompleted) { _, expanded in
                guard expanded, let first = done.first else { return }
                if let id = workspace.selectedRowID, done.contains(where: { $0.id == id }) { return }
                scroll.scrollTo(first.id)
            }
            .id(workspace.section)
        }
    }

    private var header: some View {
        HStack(spacing: compact ? 5 : 10) {
            if width >= 360 { sectionSymbol }
            if workspace.section == .week {
                WeekHeader(week: workspace.schedule.week, selection: $weekView)
            } else {
                Text(workspace.title(for: workspace.section))
                    .font(.system(size: compact ? 18 : 22, weight: .bold, design: .rounded))
                    .lineLimit(1).accessibilityAddTraits(.isHeader)
                    .layoutPriority(workspace.section == .today ? 1 : 0)
                if width >= 460 && workspace.section == .today {
                    let fullDate = width >= 610
                    Text(workspace.schedule.today.start(in: workspace.schedule.calendar)
                        .formatted(.dateTime.weekday(fullDate ? .wide : .abbreviated).month(fullDate ? .wide : .abbreviated).day()))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Ink.muted).lineLimit(1).layoutPriority(1)
                }
                Spacer(minLength: 0)
                if workspace.section == .today {
                    WeatherSummary(model: workspace.weather, width: width)
                }
            }
            if let list = workspace.planner.lists.first(where: { $0.id == workspace.section.listID }) {
                Menu {
                    Button("Edit List…") { workspace.sheet = .list(list) }
                    Button("Delete List…", role: .destructive) { workspace.sheet = .removeList(list) }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 24, height: 24)
                }
                .menuIndicator(.hidden).menuStyle(.borderlessButton).fixedSize()
                .actionHint("Edit or delete this list")
                .accessibilityLabel("List options")
            }
            if !compact && dated && !workspace.calendars.enabled.isEmpty {
                IconButton("calendar", "Manage calendars") { workspace.showSettings(.calendars) }
            }
        }
        .font(.system(size: 13))
        .padding(.leading, compact ? 12 : 21)
        .padding(.trailing, compact ? 10 : 16)
        .frame(height: compact ? 48 : 62)
    }

    @ViewBuilder private var sectionSymbol: some View {
        Group {
            switch workspace.section {
            case .today:
                Image(systemName: "sun.max.fill").foregroundStyle(Ink.sun)
            case .week:
                Image(systemName: "calendar").foregroundStyle(Ink.violet)
            case .tasks:
                Image(systemName: "tray.fill").foregroundStyle(Ink.blue)
            case .list(let id):
                Image(systemName: "list.bullet.circle.fill").foregroundStyle(workspace.planner.tint(for: id))
            }
        }
        .font(.system(size: 22, weight: .medium)).accessibilityHidden(true)
    }

    private var taskTools: some View {
        HStack(spacing: compact ? 4 : 8) {
            if workspace.isSearching {
                search
                IconButton("plus", "New task (⌘N)", color: Ink.blue, action: workspace.newTask)
            } else {
                composer
            }
            if dated && (workspace.isSearching || !isComposing || width >= 400) {
                AddExistingButton(workspace: workspace, width: width)
            }
            if workspace.isSearching || !isComposing || !compact {
                IconButton(workspace.isSearching ? "xmark" : "magnifyingglass",
                           workspace.isSearching ? "Close search (⌘F)" : "Find in list (⌘F)") {
                    workspace.query = ""
                    workspace.isSearching.toggle()
                }
            }
        }
        .padding(.horizontal, compact ? 6 : 14)
        .padding(.bottom, height < 480 ? 3 : 6)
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
        .padding(.horizontal, 10)
        .frame(height: toolHeight)
        .background(Ink.sidebar, in: RoundedRectangle(cornerRadius: 11))
    }

    private func focusField(_ field: Field) async {
        // Let AppKit attach the new text field before it becomes first responder.
        await Task.yield()
        guard !Task.isCancelled else { return }
        focus = field
    }

    private var toolHeight: CGFloat { height < 480 ? 35 : 40 }

    private var isComposing: Bool {
        focus == .composer || !newTitle.isEmpty || showDate || planned != workspace.schedule.defaultDay(in: workspace.section)
    }

    private var composer: some View {
        let shape = RoundedRectangle(cornerRadius: 11)
        let prompt = Text("Add a task").foregroundStyle(isComposing ? Ink.muted : Ink.blue)
        return HStack(spacing: compact ? 4 : 8) {
            Image(systemName: "plus")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Ink.blue)
                .frame(width: 24, height: 28)
                .actionHint("New task (⌘N)")
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            TextField("Add a task", text: $newTitle, prompt: prompt)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($focus, equals: .composer)
                .onSubmit(createTask)
                .onExitCommand(perform: closeComposer)
            if isComposing {
                dateButton
                IconButton("xmark", "Cancel new task (Esc)", action: closeComposer)
                saveButton
            } else if width >= 340 {
                Text("⌘N")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.muted)
                    .padding(.horizontal, 5).frame(height: 20)
                    .background(Ink.paper, in: RoundedRectangle(cornerRadius: 5))
                    .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Ink.border) }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .padding(.leading, compact ? 3 : 8)
        .padding(.trailing, 7)
        .frame(height: toolHeight)
        .background {
            // The full row, including the plus and shortcut hint, focuses the same text field.
            Button { focus = .composer } label: {
                shape.fill(focus == .composer ? Ink.paper : Ink.raised)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHidden(true)
        }
        .overlay {
            shape.strokeBorder(focus == .composer ? Ink.blue : Ink.border)
                .allowsHitTesting(false)
        }
    }

    private var saveButton: some View {
        Button(action: createTask) {
            HStack(spacing: 5) {
                if width >= 490 { Text("Add") }
                Image(systemName: "return")
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, width >= 490 ? 10 : 7)
            .frame(height: 27)
            .background(Ink.primaryFill, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .actionHint(cleanTitle.isEmpty ? "Enter a task name first" : "Add task (Return)")
        .accessibilityLabel("Add task")
        .disabled(cleanTitle.isEmpty)
    }

    private var dateButton: some View {
        Button { showDate = true } label: {
            if width < 500 {
                Image(systemName: planned == nil ? "calendar" : "calendar.badge.checkmark")
                    .foregroundStyle(planned == nil ? Ink.muted : Ink.blue)
                    .frame(width: 24, height: 24)
                    .accessibilityLabel(planned.map { workspace.label($0) } ?? undatedTitle)
            } else {
                ToolLabel(icon: "calendar", text: planned.map { workspace.label($0) } ?? undatedTitle,
                          active: planned != nil || workspace.section == .week)
            }
        }
        .buttonStyle(.plain)
        .actionHint(planned.map { "Change task date · \(workspace.label($0))" } ?? "Choose a task date")
        .accessibilityHint("Choose a task date")
        .popover(isPresented: $showDate) {
            DayPicker(schedule: workspace.schedule, day: planned,
                      noDateTitle: workspace.section == .week ? "Any day" : "No date") {
                planned = $0
                focus = .composer
            }
        }
    }

    private var cleanTitle: String { newTitle.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var undatedTitle: String { workspace.section == .week ? "Any day" : "Date" }

    private func createTask() {
        guard !cleanTitle.isEmpty else { return }
        workspace.createTask(cleanTitle, on: planned)
        newTitle = ""
        planned = workspace.schedule.defaultDay(in: workspace.section)
        focus = .composer
    }

    private func closeComposer() {
        focus = nil
        newTitle = ""
        planned = workspace.schedule.defaultDay(in: workspace.section)
    }

    private func row(_ item: PlanEntry) -> some View {
        TaskRow(workspace: workspace, entry: item, presentation: .list(width: width))
            .padding(.horizontal, compact ? 6 : 14)
            .id(item.id)
    }

    @ViewBuilder private func weekRows(_ items: [PlanEntry]) -> some View {
        let schedule = workspace.schedule
        let columns = WeekColumn.group(schedule: schedule, open: items)
        ForEach(columns.filter { !$0.open.isEmpty }) { column in
            if let day = column.day {
                let date = day.start(in: schedule.calendar)
                weekHeading(date.formatted(.dateTime.weekday(.wide).month().day()), today: day == schedule.today)
            } else {
                weekHeading("Any day", flexible: true)
            }
            ForEach(column.open) { item in row(item) }
        }
    }

    private func weekHeading(_ title: String, today: Bool = false, flexible: Bool = false) -> some View {
        HStack(spacing: 7) {
            if today { Image(systemName: "sun.max.fill").foregroundStyle(Ink.sun) }
            if flexible { Image(systemName: "calendar") }
            Text(title)
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(today ? Ink.amber : flexible ? Ink.violet : Ink.secondary)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
        .background(today ? Ink.sun.opacity(0.12) : flexible ? Ink.violet.opacity(0.09) : Ink.sidebar,
                    in: RoundedRectangle(cornerRadius: 9))
        .padding(.horizontal, compact ? 6 : 14).padding(.top, 5)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }

    private var agenda: some View {
        VStack(spacing: 5) {
            Button { showAgenda.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: showAgenda ? "chevron.down" : "chevron.right").font(.caption2)
                    Image(systemName: "calendar.badge.clock").foregroundStyle(Ink.danger)
                    Text("Calendar").fontWeight(.semibold)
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
                        IconButton("plus.circle", "Create follow-up task") {
                            workspace.sheet = .followUp(event)
                        }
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
                .foregroundStyle(hasCompleted ? Ink.green : section == .week ? Ink.violet : Ink.blue, Ink.sun)
                .font(.system(size: 34, weight: .light))
                .frame(height: 42)
                .accessibilityHidden(true)
            Text(title).font(.system(size: 15, weight: .semibold))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 42)
    }
}
