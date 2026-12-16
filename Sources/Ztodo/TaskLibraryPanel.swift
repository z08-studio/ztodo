import SwiftUI
import ZtodoCore

/// Keep the library order steady as each addition changes the current plan.
struct TaskLibraryResults {
    let open: [Todo]
    let completed: [Todo]
    let term: String

    init(planner: Planner, query: String, weekFirst: Set<UUID>) {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        term = search
        let matching = planner.prioritizedItems.filter { search.isEmpty || $0.matches(search) }
        let active = matching.filter { !$0.isDone }
        open = weekFirst.isEmpty ? active :
            active.filter { weekFirst.contains($0.id) } + active.filter { !weekFirst.contains($0.id) }
        completed = matching.filter(\.isDone).sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
    }

    func steps(in task: Todo, expanded: Bool) -> [Step] {
        if term.isEmpty { return expanded ? task.steps : [] }
        return task.steps.filter { PlanEntry(task, step: $0).matches(term) }
    }

    /// Return adds the first eligible visible match, never a hidden step or an already planned item.
    func firstCandidate(in planner: Planner, for section: SectionID, schedule: Schedule,
                        expanded: Set<UUID>) -> PlanID? {
        let eligible = Set(planner.candidates(for: section, schedule: schedule, query: term).map(\.id))
        for task in open {
            let parent = PlanID(taskID: task.id)
            if eligible.contains(parent) { return parent }
            for step in steps(in: task, expanded: expanded.contains(task.id)) {
                let id = PlanID(taskID: task.id, stepID: step.id)
                if eligible.contains(id) { return id }
            }
        }
        return nil
    }
}

struct TaskLibraryPanel: View {
    let workspace: Workspace
    @State private var query = ""
    @State private var weekFirst: Set<UUID> = []
    @State private var expanded: Set<UUID> = []
    @State private var showCompleted = false
    @FocusState private var searching: Bool

    var body: some View {
        let results = TaskLibraryResults(planner: workspace.planner, query: query, weekFirst: weekFirst)
        VStack(spacing: 0) {
            header
            Rule()
            search(results)
                .padding(12)
            if results.open.isEmpty && results.completed.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: results.term.isEmpty ? "tray" : "magnifyingglass")
                        .font(.system(size: 23))
                    Text(results.term.isEmpty ? "No tasks yet" : "No matching tasks or steps")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(Ink.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        group(results.open, results: results)
                        if !results.completed.isEmpty {
                            CompletedDisclosure(count: results.completed.count, list: "From Tasks",
                                                expanded: showCompleted) { showCompleted.toggle() }
                            if showCompleted { group(results.completed, results: results) }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
                .id(results.term)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("From Tasks")
        .onAppear {
            if workspace.section == .today {
                let week = workspace.planner.entries(in: .week, schedule: workspace.schedule)
                weekFirst = Set(week.filter { !$0.isDone }.map { $0.task.id })
            }
        }
        .task {
            await Task.yield()
            if !Task.isCancelled { searching = true }
        }
    }

    private var header: some View {
        let today = workspace.section == .today
        return HStack(spacing: 6) {
            Image(systemName: "tray.fill").foregroundStyle(Ink.blue)
            Text("From Tasks").accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Image(systemName: today ? "sun.max.fill" : "calendar")
                Text(today ? "Today" : "This Week")
            }
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(today ? Ink.amber : Ink.violet)
            .padding(.horizontal, 7).frame(height: 25)
            .fixedSize(horizontal: true, vertical: false)
            .background((today ? Ink.sun : Ink.violet).opacity(0.11), in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(today ? "Add to Today" : "Add to This Week")
            IconButton("xmark", "Close From Tasks (Esc)", action: workspace.toggleTaskLibrary)
                .keyboardShortcut(.cancelAction)
        }
        .lineLimit(1)
        .font(.system(size: 15, weight: .semibold))
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .frame(height: 50)
    }

    private func search(_ results: TaskLibraryResults) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(Ink.muted)
            TextField("Search tasks and steps", text: $query)
                .textFieldStyle(.plain).focused($searching)
                .onExitCommand(perform: workspace.toggleTaskLibrary)
                .onSubmit {
                    if let id = results.firstCandidate(in: workspace.planner, for: workspace.section,
                                                       schedule: workspace.schedule, expanded: expanded) {
                        workspace.addExisting(id)
                    }
                }
            if !query.isEmpty {
                IconButton("xmark.circle.fill", "Clear search") { query = ""; searching = true }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(Ink.paper, in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(searching ? Ink.accentBorder : Ink.border) }
    }

    @ViewBuilder private func group(_ tasks: [Todo], results: TaskLibraryResults) -> some View {
        if !tasks.isEmpty {
            let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
            LazyVStack(spacing: 0) {
                ForEach(tasks) { task in
                    if task.id != tasks.first?.id { Rule().padding(.horizontal, 10) }
                    LibraryRow(workspace: workspace, entry: PlanEntry(task),
                               disclosure: results.term.isEmpty && !task.steps.isEmpty ? disclosure(for: task.id) : nil)
                    ForEach(results.steps(in: task, expanded: expanded.contains(task.id))) { step in
                        LibraryRow(workspace: workspace, entry: PlanEntry(task, step: step))
                    }
                }
            }
            .padding(5)
            .background(Ink.paper.opacity(0.82), in: shape)
            .overlay { shape.strokeBorder(Ink.border.opacity(0.65)).allowsHitTesting(false) }
        }
    }

    private func disclosure(for id: UUID) -> Binding<Bool> {
        Binding(get: { expanded.contains(id) }, set: { show in
            if show { expanded.insert(id) } else { expanded.remove(id) }
        })
    }
}

private struct LibraryRow: View {
    let workspace: Workspace
    let entry: PlanEntry
    var disclosure: Binding<Bool>?
    @State private var hoveringAction = false
    private var timerStatus: TimerLinkStatus? { workspace.timer.linkStatus(for: entry.id) }

    var body: some View {
        HStack(spacing: 2) {
            if let disclosure {
                Button { disclosure.wrappedValue.toggle() } label: {
                    HStack(spacing: 0) {
                        Image(systemName: disclosure.wrappedValue ? "chevron.down" : "chevron.right")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Ink.muted)
                            .frame(width: 24)
                        label
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityValue(disclosure.wrappedValue ? "Expanded" : "Collapsed")
                .actionHint("\(disclosure.wrappedValue ? "Hide" : "Show") steps for \(entry.title)")
            } else {
                label.padding(.leading, 24).help(entry.title)
            }
            if entry.isOpen { planButton }
        }
        .buttonStyle(.plain)
        .lineLimit(1)
    }

    private var label: some View {
        HStack(spacing: 7) {
            if entry.step != nil {
                Image(systemName: "arrow.turn.down.right").foregroundStyle(Ink.violet)
            } else if entry.task.isStarred {
                Image(systemName: "star.fill").foregroundStyle(Ink.sun)
            }
            Text(entry.title)
                .font(.system(size: entry.step == nil ? 13.5 : 12.5, weight: entry.step == nil ? .medium : .regular))
                .foregroundStyle(entry.isOpen ? Ink.text : Ink.muted)
                .strikethrough(entry.isDone)
            Spacer(minLength: 0)
            if let timerStatus {
                TimerLinkTrack(timer: workspace.timer, status: timerStatus)
                TimerLinkLabel(timer: workspace.timer, status: timerStatus, iconOnly: true)
            }
            if entry.step == nil, !entry.task.steps.isEmpty {
                Label("\(entry.task.completedStepCount)/\(entry.task.steps.count)", systemImage: "checklist")
                    .monospacedDigit().foregroundStyle(Ink.muted).fixedSize()
            }
            if let day = entry.day(in: workspace.schedule.calendar) {
                Text(workspace.label(day)).foregroundStyle(day == workspace.schedule.today ? Ink.amber : Ink.muted)
            } else if entry.addedToWeek(in: workspace.schedule) {
                Text("Any day").foregroundStyle(Ink.violet)
            }
        }
        .font(.system(size: 11.5))
        .frame(maxWidth: .infinity, minHeight: entry.step == nil ? 41 : 34, alignment: .leading)
        .padding(.leading, 5)
    }

    private var planButton: some View {
        let listed = entry.belongs(to: workspace.section, schedule: workspace.schedule)
        let name = entry.step == nil ? entry.title : "\(entry.title) · \(entry.task.title)"
        let action = entry.planningHint(for: workspace.section, schedule: workspace.schedule)
        return Button {
            if listed { workspace.togglePlan(entry.id, in: workspace.section) }
            else { workspace.addExisting(entry.id) }
        } label: {
            Image(systemName: listed ? (hoveringAction ? "minus.circle.fill" : "checkmark.circle.fill") : "plus.circle")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(listed ? (workspace.section == .today ? Ink.amber : Ink.violet) : Ink.blue)
                .frame(width: 34, height: 34)
                .background(hoveringAction ? Ink.soft : .clear, in: Circle())
                .contentShape(Rectangle())
        }
        .onHover { hoveringAction = $0 }
        .actionHint(action)
        .accessibilityLabel("\(action), \(name)")
        .accessibilityAddTraits(listed ? .isSelected : [])
    }
}
