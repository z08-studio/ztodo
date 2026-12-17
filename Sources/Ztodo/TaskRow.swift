import SwiftUI
import ZtodoCore

struct TaskRow: View {
    enum Presentation: Equatable { case list(width: CGFloat), card }

    let workspace: Workspace
    let entry: PlanEntry
    let presentation: Presentation
    private var item: Todo { entry.task }
    @State private var hovering = false

    private var compact: Bool {
        if case .list(let width) = presentation { return width < 390 }
        return false
    }

    private var selected: Bool { workspace.selectedRowID == entry.id }
    private var timerStatus: TimerLinkStatus? { workspace.timer.linkStatus(for: entry.id) }
    private var calendar: Calendar { workspace.schedule.calendar }
    private var repeatSummary: String { item.recurrence(in: calendar)?.summary(in: calendar) ?? item.rule.rawValue }
    private var hasProgress: Bool { entry.step == nil && !item.steps.isEmpty }
    private var hasNotes: Bool { !(entry.step?.notes ?? item.notes).isEmpty }
    private var nextStep: Step? {
        guard !entry.isDone, workspace.section != .week && workspace.section != .today else { return nil }
        return item.steps.lazy.filter { !$0.isDone && $0.time != nil }.min {
            ($0.time ?? .distantFuture) < ($1.time ?? .distantFuture)
        }
    }

    var body: some View {
        Group {
            switch presentation {
            case .card: card
            case .list(let width): row(width: width)
            }
        }
        .onHover { hovering = $0 }
        .contextMenu { menu }
    }

    private func row(width: CGFloat) -> some View {
        let gap: CGFloat = compact ? 5 : 9
        let today = workspace.section == .today
        let showTimer = entry.isOpen && (timerStatus != nil || today)
        let layout = TimerLinkLayout(width: width, today: today, status: timerStatus)
        let timerGap: CGFloat = compact ? 2 : (layout.showsReadout && timerStatus != nil ? 11 : 4)
        let reserveStar = entry.step != nil && !entry.isDone && (!compact || layout.trackWidth > 0)
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                CheckButton(done: entry.isDone, title: entry.title) { workspace.toggle(entry) }
                    .padding(.trailing, gap)
                rowTitle(width: width, layout: layout)
                if showTimer {
                    TimerLinkAction(workspace: workspace, id: entry.id, style: layout.showsReadout ? .row : .icon)
                        .padding(.leading, layout.compact ? gap : 16)
                }
                rowActions
                    .padding(.leading, showTimer ? timerGap : gap)
                    .padding(.trailing, reserveStar ? (today ? 24 : 28) : 0)
            }
            .padding(.horizontal, compact ? 5 : 9)
            .background(selected ? Ink.soft : hovering ? Ink.sidebar : .clear,
                        in: RoundedRectangle(cornerRadius: 12))
            .overlay(alignment: .leading) {
                if selected { Capsule().fill(Ink.blue).frame(width: 3).padding(.vertical, 9) }
            }
            Rule().padding(.leading, compact ? 32 : 40).opacity(selected ? 0 : 1)
        }
    }

    private func rowTitle(width: CGFloat, layout: TimerLinkLayout) -> some View {
        // Only reserve a fixed date column when the timer also fits beside it.
        let wide = width - layout.trackWidth >= 760
        let hideDetails = width < 310 && workspace.section != .today && timerStatus != nil
        let timing = timerStatus?.showsTime == true && !entry.isDone
        let tight = compact || (timing && layout.compact)
        return Button { workspace.selectedEntryID = entry.id } label: {
            HStack(spacing: tight ? 6 : 12) {
                Text(entry.title)
                    .font(.system(size: compact ? 14 : 15, weight: selected ? .semibold : timing ? .medium : .regular))
                    .strikethrough(entry.isDone)
                    .foregroundStyle(entry.isDone ? Ink.muted : Ink.text)
                    .frame(minWidth: wide ? width * 0.37 : nil, alignment: .leading)
                    .layoutPriority(timing && tight && entry.step == nil ? 1 : 0)
                    .help(rowHelp)
                if let step = entry.step {
                    stepMetadata(step, compact: tight)
                } else if width >= 310 {
                    metadata(wide: wide)
                        .layoutPriority(wide ? 1 : 0)
                }
                Spacer(minLength: 0)
                if !hideDetails {
                    if hasNotes && (width >= 310 || !hasProgress) {
                        notesIndicator.foregroundStyle(Ink.amber)
                    }
                    if hasProgress { stepProgress(compact: tight) }
                }
                if let timerStatus, layout.trackWidth > 0 {
                    TimerLinkTrack(timer: workspace.timer, status: timerStatus, width: layout.trackWidth)
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(Ink.muted)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: compact ? 38 : 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(entry.step == nil ? "Show task details" : "Show step in parent task")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var rowActions: some View {
        HStack(spacing: compact ? 2 : 4) {
            if workspace.section != .today && !entry.isDone {
                TaskPlanActions(workspace: workspace, entry: entry, style: .row)
            }
            if entry.step == nil {
                TaskStarButton(workspace: workspace, task: item)
            }
        }
        .fixedSize()
    }

    private var notesIndicator: some View {
        Image(systemName: "note.text")
            .fixedSize()
            .actionHint(entry.step == nil ? "Open task details to view notes" : "Open this step to view notes")
            .accessibilityLabel("Has notes")
    }

    private func stepProgress(compact: Bool = false) -> some View {
        let count = item.steps.count
        let done = item.completedStepCount
        let description = "\(done) of \(count) steps complete"
        return HStack(spacing: 5) {
            if !compact { Image(systemName: "checklist") }
            Text("\(done)/\(count)").monospacedDigit().font(.system(size: compact ? 11 : 12))
        }
        .foregroundStyle(done == count ? Ink.green : Ink.muted)
        .fixedSize()
        .actionHint("\(description) · Open task details")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(description)
    }

    private var card: some View {
        let shape = RoundedRectangle(cornerRadius: 11)
        return HStack(alignment: .top, spacing: 7) {
            CheckButton(done: entry.isDone, title: entry.title, small: true) { workspace.toggle(entry) }
                .padding(.top, 6)
            Button { workspace.selectedEntryID = entry.id } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(selected ? Ink.blue : entry.isDone ? Ink.muted : Ink.text)
                        .strikethrough(entry.isDone)
                        .multilineTextAlignment(.leading)
                        .lineLimit(4).fixedSize(horizontal: false, vertical: true)
                        .padding(.trailing, entry.step == nil && (!entry.isDone || item.isStarred) ? 22 : 0)
                        .help(rowHelp)
                    if let timerStatus {
                        TimerLinkLabel(timer: workspace.timer, status: timerStatus)
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        TimerLinkTrack(timer: workspace.timer, status: timerStatus, width: nil)
                            .frame(maxWidth: TimerLinkLayout.maxWidth)
                    }
                    if let step = entry.step { stepMetadata(step) } else { cardDetails }
                }
                .frame(maxWidth: .infinity, minHeight: 16, alignment: .leading)
                .padding(.trailing, 8).padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(entry.step == nil ? "Show task details" : "Show step in parent task")
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
        .padding(.leading, 8)
        .overlay(alignment: .topTrailing) {
            if entry.step == nil {
                TaskStarButton(workspace: workspace, task: item).padding(5)
            }
        }
        .background {
            shape.fill(selected ? Ink.soft : Ink.paper)
                .shadow(color: Ink.shadow.opacity(0.055), radius: 2, y: 1)
        }
        .overlay { shape.strokeBorder(selected ? Ink.blue : hovering ? Ink.accentBorder : Ink.line) }
    }

    private func stepMetadata(_ step: Step, compact: Bool = false) -> some View {
        let card = presentation == .card
        let layout = card
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Group {
                if compact && step.time != nil {
                    Image(systemName: "arrow.turn.down.right").accessibilityLabel(item.title)
                } else {
                    Label(item.title, systemImage: "arrow.turn.down.right")
                        .lineLimit(card ? 2 : 1).fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(Ink.violet)
            .actionHint("Show this step in \(item.title)")
            if let date = step.time {
                let time = entry.weekDay(in: workspace.schedule) == nil ? workspace.timeLabel(date)
                    : date.formatted(date: .omitted, time: .shortened)
                ViewThatFits(in: .horizontal) {
                    Label(time, systemImage: "clock").fixedSize()
                    Image(systemName: "clock").accessibilityLabel(time)
                }
                .foregroundStyle(Ink.blue).actionHint("Step scheduled for \(workspace.timeLabel(date))").layoutPriority(1)
            } else if let day = step.day(in: calendar),
                      (day < workspace.schedule.today || entry.weekDay(in: workspace.schedule) == nil) {
                Label(workspace.label(day), systemImage: "calendar").foregroundStyle(dateColor(day))
            }
        }
        .font(.system(size: card ? 11.5 : 12, weight: .medium))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var cardDetails: some View {
        let visible = entry.weekDay(in: workspace.schedule)
        Group {
            if let day = item.day, day != visible || (day < workspace.schedule.today && !entry.isDone) {
                Label(workspace.label(day), systemImage: "calendar")
                    .foregroundStyle(day < workspace.schedule.today && !entry.isDone ? Ink.danger : Ink.muted)
            }
            if let id = item.listID {
                listLabel(id)
            }
            if !item.steps.isEmpty || !item.notes.isEmpty || item.rule != .never {
                HStack(spacing: 8) {
                    if hasProgress { stepProgress() }
                    if hasNotes { notesIndicator }
                    if item.rule != .never { Image(systemName: "repeat").actionHint("Repeats · \(repeatSummary)") }
                }
            }
        }
        .font(.system(size: 11.5)).lineLimit(1).foregroundStyle(Ink.muted)
    }

    private func listLabel(_ id: UUID) -> some View {
        HStack(spacing: 5) {
            ListMarker(color: workspace.planner.tint(for: id), size: 7)
            Text(workspace.title(for: .list(id)))
        }
        .help(workspace.title(for: .list(id)))
    }

    @ViewBuilder private var menu: some View {
        if !entry.isDone {
            if entry.step == nil {
                Button(item.isStarred ? "Unstar Task" : "Star Task", systemImage: item.isStarred ? "star.slash" : "star") {
                    workspace.toggleStar(item.id)
                }
                Divider()
            }
            TaskPlanActions(workspace: workspace, entry: entry, style: .menu)
            Button("Plan for Tomorrow") {
                workspace.plan(entry.id, on: Day(workspace.schedule.todayInterval.end, in: calendar))
            }
            if workspace.section == .week {
                Menu("Move to Day") {
                    let current = entry.weekDay(in: workspace.schedule)
                    ForEach(WeekColumn.days(in: workspace.schedule), id: \.self) { day in
                        let title = day.map { $0.start(in: calendar).formatted(.dateTime.weekday(.wide).month().day()) }
                            ?? "Any day"
                        Button {
                            if workspace.moveWeekEntry(entry.id, to: day) { workspace.message("Moved to \(title).") }
                        } label: {
                            if day == current { Label(title, systemImage: "checkmark") } else { Text(title) }
                        }
                        .disabled(day == current)
                    }
                }
            }
            Divider()
        }
        Button(entry.step == nil ? "Edit Task" : "Show Step in Task") { workspace.selectedEntryID = entry.id }
        if entry.isOpen {
            TimerLinkAction(workspace: workspace, id: entry.id)
        }
        Button(entry.isDone ? "Reopen" : "Complete") { workspace.toggle(entry) }
        if entry.step == nil {
            Divider()
            Button(item.steps.isEmpty ? "Delete Task" : "Delete Task…", role: .destructive) {
                workspace.requestTaskDeletion(item.id)
            }
        } else if !entry.isDone && entry.day(in: calendar) != nil && entry.step?.time == nil
                    && entry.weekDay(in: workspace.schedule) == nil {
            Button("Remove Step Date") { workspace.plan(entry.id, on: nil) }
        }
    }

    private var rowHelp: String {
        var details = [entry.title]
        if let timerStatus { details.append("Timer · \(timerStatus.rawValue)") }
        if entry.addedToWeek(in: workspace.schedule) { details.append("This week") }
        if let time = entry.step?.time { details.append(workspace.timeLabel(time)) }
        else if let day = entry.day(in: calendar) { details.append(workspace.label(day)) }
        if entry.step != nil {
            details.append("Step of \(item.title)")
        } else {
            if item.rule != .never { details.append(repeatSummary) }
            if let step = nextStep, let time = step.time {
                details.append("\(workspace.timeLabel(time))  \(step.title)")
            }
            if let list = item.listID { details.append(workspace.title(for: .list(list))) }
        }
        if hasNotes { details.append("Has notes") }
        return details.joined(separator: "\n")
    }

    private enum DetailLevel { case full, abbreviated, icons }

    private func metadata(wide: Bool) -> some View {
        let showDay = item.day.map { day in
            if workspace.section == .today { return day != workspace.schedule.today }
            if workspace.section == .week && !entry.isDone {
                return day < workspace.schedule.today || day != entry.weekDay(in: workspace.schedule)
            }
            return true
        } ?? false
        let showWeek = workspace.section != .week && item.addedToWeek(in: workspace.schedule)
        let list = workspace.section.listID == nil ? item.listID : nil
        let timed = nextStep
        let recurrence = item.recurrence(in: calendar)

        func labels(_ level: DetailLevel) -> some View {
            let columns = wide && level == .full
            return HStack(spacing: columns ? 16 : 8) {
                if showDay || showWeek {
                    HStack(spacing: 8) {
                        if showWeek { Label("This week", systemImage: "calendar").foregroundStyle(Ink.violet) }
                        if let day = item.day, showDay {
                            Label(workspace.label(day), systemImage: "calendar").foregroundStyle(dateColor(day))
                        }
                    }
                    .frame(minWidth: columns ? 90 : nil, alignment: .leading)
                }
                if let recurrence {
                    if level == .icons {
                        Image(systemName: "repeat").accessibilityLabel(repeatSummary)
                            .actionHint("Repeats · \(repeatSummary)")
                    } else {
                        Label(level == .full ? repeatSummary : recurrence.frequency, systemImage: "repeat")
                            .help(repeatSummary)
                    }
                }
                if let step = timed, let time = step.time {
                    let clock = workspace.timeLabel(time)
                    Label(level == .full ? "\(clock)  \(step.title)" : clock, systemImage: "clock")
                        .foregroundStyle(Ink.blue)
                        .help("Next step · \(clock)  \(step.title)")
                }
                if let list {
                    if level == .icons {
                        let title = workspace.title(for: .list(list))
                        ListMarker(color: workspace.planner.tint(for: list), size: 7)
                            .accessibilityLabel(title).actionHint("List · \(title)")
                    } else { listLabel(list) }
                }
            }
            .fixedSize()
        }

        return ViewThatFits(in: .horizontal) {
            labels(.full)
            if timed != nil || recurrence != nil { labels(.abbreviated) }
            labels(.icons)
            if let day = item.day, showDay {
                Text(workspace.label(day)).foregroundStyle(dateColor(day)).fixedSize()
            }
            Color.clear.frame(width: 0, height: 0)
        }
        .labelStyle(.titleAndIcon)
    }

    private func dateColor(_ day: Day) -> Color {
        if entry.isDone { return Ink.muted }
        if day < workspace.schedule.today { return Ink.danger }
        return day == workspace.schedule.today ? Ink.amber : Ink.muted
    }
}
