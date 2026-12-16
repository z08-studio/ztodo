import SwiftUI
import ZtodoCore

struct StepRow: View {
    let workspace: Workspace
    @Binding var item: Todo
    @Binding var step: Step
    @State private var notesVisible = false
    @State private var picker: SchedulePicker?
    @State private var confirmDelete = false
    @State private var replaceTimer = false
    @FocusState private var notesFocused: Bool

    private enum SchedulePicker: Identifiable {
        case date, time
        var id: Self { self }
    }

    private var entry: PlanEntry { PlanEntry(item, step: step) }
    private var day: Day? { step.day(in: workspace.schedule.calendar) }
    private var index: Int? { item.steps.firstIndex { $0.id == step.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 7) {
                CheckButton(done: step.isDone, title: step.title, small: true) {
                    workspace.toggle(entry)
                }
                StepLine {
                    TitleEditor(title: $step.title, placeholder: "Step name")
                        .font(.system(size: 13.5))
                        .strikethrough(step.isDone)
                        .foregroundStyle(step.isDone ? Ink.muted : Ink.text)
                        .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                    HStack(spacing: 4) {
                        if let status = workspace.timer.linkStatus(for: entry.id) {
                            TimerLinkTrack(timer: workspace.timer, status: status)
                            TimerLinkAction(workspace: workspace, id: entry.id, style: .icon)
                        }
                        if notesVisible || !step.notes.isEmpty {
                            IconButton("note.text", notesVisible ? "Hide step notes" : "Show step notes",
                                       color: Ink.amber, action: toggleNotes)
                                .accessibilityLabel(notesVisible ? "Hide notes for \(step.title)" : "Show notes for \(step.title)")
                        }
                        if entry.isOpen || step.time != nil { planning }
                    }
                    .fixedSize()
                }
                options
                    .popover(item: $picker) { picker in
                        switch picker {
                        case .date:
                            DayPicker(schedule: workspace.schedule, day: day) { workspace.plan(entry.id, on: $0) }
                        case .time:
                            let fallback = step.addedToWeek(in: workspace.schedule) ? nil : item.day
                            StepTimePicker(schedule: workspace.schedule, day: day ?? fallback, time: step.time) {
                                step.setTime($0, in: workspace.schedule.calendar)
                                workspace.checkVisibility(item.id)
                            }
                        }
                    }
            }
            if notesVisible {
                TextField("Add step notes", text: $step.notes, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .lineLimit(1...10)
                    .focused($notesFocused)
                    .padding(8)
                    .background(Ink.raised, in: RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8).strokeBorder(notesFocused ? Ink.blue : Ink.border)
                            .allowsHitTesting(false)
                    }
                    .padding(.leading, 25)
                    .accessibilityLabel("Step notes")
                    .onAppear { notesFocused = true }
                    .onSubmit { notesVisible = false }
                    .onExitCommand { notesVisible = false }
                    .onChange(of: notesFocused) { _, focused in
                        if !focused && step.notes.isEmpty { notesVisible = false }
                    }
            }
        }
        .padding(.vertical, 8)
        .alert("Delete this step?", isPresented: $confirmDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete Step", role: .destructive) {
                item.steps.removeAll { $0.id == step.id }
                workspace.checkVisibility(item.id)
            }
        } message: { Text(step.title) }
        .alert("Replace the current countdown?", isPresented: $replaceTimer) {
            Button("Cancel", role: .cancel) {}
            Button("Start New Timer") { countDownToStep() }
        } message: {
            Text("This will start a new countdown linked only to this step.")
        }
    }

    private func toggleNotes() {
        notesVisible.toggle()
    }

    private var planning: some View {
        let status = StepPlanStatus(step: step, workspace: workspace)
        return Menu {
            if entry.isOpen {
                TaskPlanActions(workspace: workspace, entry: entry, style: .menu)
                Divider()
                if step.time == nil {
                    Button("Choose Date…", systemImage: "calendar") { picker = .date }
                }
            }
            timeAction
            if let date = step.time {
                Divider()
                CalendarButton(workspace: workspace, title: step.title, date: date, allDay: false, inMenu: true)
            } else if day != nil && entry.weekDay(in: workspace.schedule) == nil {
                Button("Remove Date", systemImage: "calendar.badge.minus") { workspace.plan(entry.id, on: nil) }
            }
        } label: {
            status.accessibilityElement(children: .ignore)
        }
        .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain)
        .actionHint(status.help)
        .accessibilityLabel("Plan \(step.title)")
        .accessibilityValue(status.help)
    }

    private var timeAction: some View {
        Button(step.time == nil ? "Set Time…" : "Change Date and Time…", systemImage: "clock") { picker = .time }
    }

    private var options: some View {
        Menu {
            Button(notesVisible ? "Hide Notes" : step.notes.isEmpty ? "Add Notes" : "Show Notes",
                   systemImage: "note.text", action: toggleNotes)
            if entry.isOpen {
                Divider()
                TimerLinkAction(workspace: workspace, id: entry.id)
                if let date = step.time, date > Date(), date.timeIntervalSinceNow <= Double(Countdown.limit) {
                    Button("Count Down to \(workspace.timeLabel(date))") {
                        if workspace.timer.active && !workspace.timer.finished { replaceTimer = true }
                        else { countDownToStep() }
                    }
                    .disabled(!workspace.timer.canStartCountdown(to: entry.id))
                }
            } else if step.time == nil {
                timeAction
            }
            Divider()
            if let index {
                Button("Move Up") { item.moveStep(step.id, to: index - 1) }.disabled(index == 0)
                Button("Move Down") { item.moveStep(step.id, to: index + 1) }.disabled(index == item.steps.count - 1)
                Divider()
            }
            Button("Delete Step…", role: .destructive) { confirmDelete = true }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Ink.muted)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain)
        .actionHint(entry.isOpen ? "Step options · Notes, timer, move or delete" : "Step options · Notes, move or delete")
        .accessibilityLabel("Options for \(step.title)")
    }

    private func countDownToStep() {
        guard workspace.planner.entry(for: entry.id)?.isOpen == true else { return }
        guard workspace.timer.canStartCountdown(to: entry.id) else {
            workspace.message(CountdownModel.linkLimitMessage)
            return
        }
        guard let date = step.time, workspace.timer.start(until: date, linkedTo: entry.id) else {
            workspace.message("Choose a future time for this step.")
            return
        }
    }
}

// Reflow controls below narrow or long titles. Keeping the original field
// preserves keyboard focus and the insertion point while the panel resizes.
private struct StepLine: Layout {
    private func frames(width: CGFloat?, subviews: Subviews) -> (title: CGRect, controls: CGRect) {
        let controls = subviews[1].sizeThatFits(.unspecified)
        let gap: CGFloat = controls.width == 0 ? 0 : 6
        let available: CGFloat
        if let width, width.isFinite { available = width }
        else { available = subviews[0].sizeThatFits(.unspecified).width + gap + controls.width }

        var title = CGRect.zero
        title.size.width = max(0, available - gap - controls.width)
        title.size.height = subviews[0].sizeThatFits(.init(width: title.width, height: nil)).height
        var origin = CGPoint(x: title.maxX + gap, y: 0)
        if controls.width > 0 && (title.width < 60 || title.height > 36) {
            title.size.width = available
            title.size.height = subviews[0].sizeThatFits(.init(width: available, height: nil)).height
            origin = CGPoint(x: 0, y: title.maxY + gap)
        }
        return (title, CGRect(origin: origin, size: controls))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (title, controls) = frames(width: proposal.width, subviews: subviews)
        return title.union(controls).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (title, controls) = frames(width: bounds.width, subviews: subviews)
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(title.size))
        subviews[1].place(at: CGPoint(x: bounds.minX + controls.minX, y: bounds.minY + controls.minY),
                          proposal: .unspecified)
    }
}

// Keep one schedule control per step, even when today also places it in this week.
struct StepPlanStatus: View {
    let title: String
    let detail: String?
    let help: String
    private let icon: String
    private let color: Color
    private let planned: Bool

    init(step: Step, workspace: Workspace) {
        let schedule = workspace.schedule
        let day = step.day(in: schedule.calendar)
        let weekly = step.addedToWeek(in: schedule)
        planned = day != nil || weekly
        if let day {
            let today = day == schedule.today
            let label = workspace.label(day, relative: today)
            let time = step.time?.formatted(date: .omitted, time: .shortened)
            title = today ? (time ?? label) : label
            detail = today ? nil : time
            if weekly {
                // A manual weekly addition can also have a date outside the week.
                icon = "calendar.badge.checkmark"
                color = Ink.violet
            } else if today && time == nil {
                icon = "sun.max.fill"
                color = Ink.amber
            } else {
                icon = time == nil ? "calendar" : "clock"
                color = day < schedule.today ? Ink.danger : Ink.blue
            }
            help = ["Change schedule", weekly ? "This week" : nil, label, time].compactMap { $0 }.joined(separator: " · ")
        } else {
            title = weekly ? "This week" : "Plan"
            detail = nil
            icon = "calendar"
            color = weekly ? Ink.violet : Ink.muted
            help = weekly ? "Change schedule · This week · Any day" : "Plan for today, this week or a specific date and time"
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
            VStack(spacing: 0) {
                Text(title)
                if let detail { Text(detail).font(.system(size: 10.5, weight: .medium)) }
            }
        }
        .font(.system(size: 11.5, weight: .medium))
        .monospacedDigit()
        .lineLimit(1)
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .frame(minHeight: 24)
        .background(color.opacity(planned ? 0.11 : 0.06), in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
    }
}
