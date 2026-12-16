import SwiftUI
import ZtodoCore

/// Keep the controls beside the clock when sharing a row with progress and weather.
/// With an inspector open the timer can have a full row, or as little as 216 pt.
struct TimerLayout {
    let width: CGFloat
    let expanded: Bool
    let short: Bool

    var stacked: Bool { width < 336 }
    var inline: Bool { !expanded && width >= 560 }
    var paired: Bool { !stacked && !inline }
    var compact: Bool { short || !expanded }
    var controlHeight: CGFloat { compact ? 28 : 32 }
    var gap: CGFloat { compact || width < 400 ? 6 : 8 }
    var controlsWidth: CGFloat {
        if stacked { return width }
        if inline { return min(500, width * 0.61) }
        return min(272, width * 0.46)
    }
    var fieldWidth: CGFloat {
        if paired { return controlsWidth }
        if stacked { return max(112, width * 0.5) }
        return min(214, controlsWidth * 0.48)
    }
    var actionsWidth: CGFloat { paired ? controlsWidth : controlsWidth - fieldWidth - gap }
    // Leave a 24 pt target at either end of the history row for paging.
    var recentPageSize: Int { max(1, Int((actionsWidth - 48 + gap) / (46 + gap))) }
    var diameter: CGFloat {
        if stacked { return 40 }
        if compact { return inline || width < 400 ? 50 : 58 }
        return width < 400 ? 62 : width < 480 ? 72 : 82
    }
    var digitSize: CGFloat {
        if stacked { return 26 }
        if compact { return width < 400 ? 30 : 36 }
        return width < 400 ? 37 : width < 480 ? 43 : 51
    }
}

struct TodayTimer: View {
    let workspace: Workspace
    let layout: TimerLayout
    @State private var input = ""
    @State private var invalid = false
    @State private var recentPage = 0
    @FocusState private var focused: Bool

    private var timer: CountdownModel { workspace.timer }
    private var accent: Color {
        switch timer.clock.phase {
        case .ready: Ink.blue
        case .running: Ink.green
        case .paused: Ink.amber
        case .finished: Ink.danger
        }
    }

    var body: some View {
        // Changing the layout, rather than replacing the input, preserves a draft on resize.
        let group = layout.stacked ? AnyLayout(VStackLayout(spacing: 7)) :
            AnyLayout(HStackLayout(spacing: layout.width < 400 ? 10 : 18))
        let controls = layout.paired ? AnyLayout(VStackLayout(spacing: layout.gap)) :
            AnyLayout(HStackLayout(spacing: layout.gap))
        VStack(spacing: 5) {
            group {
                HStack(spacing: layout.width < 400 ? 9 : 14) {
                    playButton
                    readout
                }
                .frame(maxWidth: layout.stacked ? nil : .infinity, alignment: .leading)
                controls {
                    if timer.active { actions }
                    commandField.frame(width: layout.fieldWidth)
                    if !timer.active { actions }
                }
            }
            if invalid {
                Text("Enter whole minutes, like 25 or +5 (max \((Countdown.limit / 60).formatted())).")
                    .font(.caption).foregroundStyle(Ink.danger)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .frame(maxWidth: layout.inline ? 740 : 580)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Today timer")
        .onChange(of: focused) { recentPage = 0 }
        .onChange(of: layout.recentPageSize) { recentPage = 0 }
        .onChange(of: timer.finished) { _, finished in
            // Make Continue and Dismiss available even if time ran out while editing.
            if finished { focused = false }
        }
        .onChange(of: workspace.isSearching) { _, searching in
            if searching { focused = false }
        }
    }

    private var actions: some View {
        Group {
            if focused { recentTimes }
            else if timer.active { sessionControls }
            else { quickTimes }
        }
        .frame(width: layout.actionsWidth, height: layout.controlHeight)
    }

    private var sessionControls: some View {
        let extend = timer.finished ? "Continue for 5 minutes with unfinished items" : "Add 5 minutes"
        let reset = timer.finished ? "Dismiss alert" : "Reset timer"
        return HStack(spacing: layout.gap) {
            smallButton(layout.stacked ? "+5m" : "+5 mins",
                        help: timer.canAddFiveMinutes ? extend : "Adding 5 minutes would exceed the timer limit") {
                timer.addFiveMinutes()
                closeEditor()
            }
            .disabled(!timer.canAddFiveMinutes)
            Button {
                timer.reset()
                closeEditor()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: timer.finished ? "xmark" : "arrow.counterclockwise")
                    if !layout.stacked {
                        Text(timer.finished ? "Dismiss" : "Reset")
                    }
                }
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Ink.secondary)
                .frame(maxWidth: layout.stacked ? layout.controlHeight : .infinity,
                       minHeight: layout.controlHeight)
                .glassControl(radius: layout.controlHeight / 2)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .actionHint(reset)
            .accessibilityLabel(reset)
        }
    }

    private var quickTimes: some View {
        let values = timer.durations.quick
        return ViewThatFits(in: .horizontal) {
            shortcuts(values.prefix(4))
            shortcuts(values.prefix(3))
            shortcuts(values.prefix(2))
            shortcuts(values.prefix(1))
        }
    }

    // Use the same space as the session buttons, keeping the input and task
    // list stationary while browsing recent times.
    private var recentTimes: some View {
        let values = timer.durations.recentChoices
        let size = layout.recentPageSize
        let last = max(0, values.count - 1) / size
        let page = min(recentPage, last)
        return HStack(spacing: 0) {
            if values.isEmpty {
                quickTimes
            } else {
                if page > 0 {
                    IconButton("chevron.left", "More recent times") { recentPage = page - 1 }
                } else {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Ink.muted)
                        .frame(width: 24)
                        .help("Recent times").accessibilityHidden(true)
                }
                shortcuts(values.dropFirst(page * size).prefix(size))
                if last > 0 {
                    IconButton("chevron.right", "Older times") { recentPage = page + 1 }
                        .disabled(page == last)
                        .opacity(page == last ? 0.3 : 1)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(values.isEmpty ? "Suggested times" : "Recent times")
    }

    private func shortcuts(_ values: ArraySlice<Int>) -> some View {
        HStack(spacing: layout.gap) {
            ForEach(values, id: \.self) { seconds in
                let verb = timer.preferences.startOnEntry ? "Start" : "Set"
                let purpose = timer.active ? "a new timer" : "a timer"
                smallButton(TimerDurations.label(seconds), help: "\(verb) \(purpose) for \(TimerDurations.spoken(seconds))",
                            selected: !timer.active && timer.clock.duration == seconds) {
                    timer.chooseDuration(seconds)
                    closeEditor()
                }
                .contextMenu {
                    if timer.durations.recent.contains(seconds) {
                        Button("Remove from Your Times") { timer.forgetDuration(seconds) }
                    }
                }
            }
        }
    }

    private var playButton: some View {
        let size = layout.diameter
        let stroke: CGFloat = layout.compact ? 2.5 : 3.5
        return Button { timer.toggle() } label: {
            ZStack {
                Circle().stroke(accent.opacity(0.16), lineWidth: stroke)
                if timer.active && !timer.finished {
                    Circle().trim(from: 0, to: timer.remainingFraction)
                        .stroke(accent, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Circle().fill(timer.active ? AnyShapeStyle(accent) : AnyShapeStyle(Ink.primaryFill))
                    .padding(layout.compact ? 4 : 7)
                    .shadow(color: accent.opacity(0.16), radius: 4, y: 2)
                Image(systemName: timer.finished ? "arrow.clockwise" : timer.running ? "pause.fill" : "play.fill")
                    .font(.system(size: size * 0.32, weight: .semibold))
                    .foregroundStyle(timer.active ? Ink.paper : .white)
                    .offset(x: timer.running || timer.finished ? 0 : 1)
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .actionHint("\(timer.playLabel) timer")
        .accessibilityLabel("\(timer.playLabel) timer")
    }

    private var status: String {
        switch timer.clock.phase {
        case .ready: "Countdown"
        case .running(let deadline): "Ends \(workspace.timeLabel(deadline))"
        case .paused: "Paused"
        case .finished: "Time’s up"
        }
    }

    private var readout: some View {
        Button(action: editTime) {
            VStack(alignment: .leading, spacing: 1) {
                Text(timer.label)
                    .font(.system(size: layout.digitSize, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(timer.finished ? Ink.danger : Ink.text)
                    .lineLimit(1).minimumScaleFactor(0.5)
                Text(status).font(.system(size: layout.compact ? 11.5 : 13, weight: .medium))
                    .foregroundStyle(timer.active ? accent : Ink.secondary)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .actionHint(timer.clock.links.isEmpty ? "Click to enter a time" : "Click to enter a time · Right-click for linked items")
        .accessibilityLabel("Edit timer")
        .accessibilityValue("\(timer.label), \(status)")
        .contextMenu {
            if !timer.clock.links.isEmpty {
                Section("Show linked items") { linkedItems }
            }
        }
        .accessibilityActions { linkedItems }
    }

    private var linkedItems: some View {
        ForEach(workspace.linkedTimerEntries) { entry in
            let title = entry.step == nil ? entry.title : "\(entry.title) · \(entry.task.title)"
            Button(title, systemImage: entry.step == nil ? "checklist" : "arrow.turn.down.right") {
                workspace.showTimerLink(entry.id)
            }
        }
    }

    private func smallButton(_ title: String, help: String, selected: Bool = false,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .monospacedDigit().foregroundStyle(selected ? Color.white : Ink.blue)
                .lineLimit(1).minimumScaleFactor(focused ? 0.67 : 1)
                .fixedSize(horizontal: !focused, vertical: true)
                .padding(.horizontal, focused ? 4 : 9)
                .frame(maxWidth: .infinity, minHeight: layout.controlHeight)
                .background {
                    if selected { Capsule().fill(Ink.primaryFill) }
                    else { Color.clear.glassControl(radius: layout.controlHeight / 2) }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .actionHint(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var commandField: some View {
        TimerInputField(model: timer, input: $input, focused: $focused, width: layout.fieldWidth,
                        submit: submitTime, cancel: closeEditor)
            .onChange(of: input) { invalid = false }
            .padding(.leading, 11).padding(.trailing, 6)
            .frame(height: layout.controlHeight)
            .background {
                Capsule(style: .circular).fill(Ink.paper.opacity(0.88))
                    .onTapGesture(perform: editTime)
            }
            .overlay {
                Capsule(style: .circular).strokeBorder(invalid ? Ink.danger : focused ? Ink.blue : Ink.border)
                    .allowsHitTesting(false)
            }
    }

    private func editTime() {
        focused = true
    }

    private func submitTime() {
        let command = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if command.isEmpty || timer.submit(command) {
            closeEditor()
        } else {
            invalid = true
            focused = true
        }
    }

    private func closeEditor() {
        input = ""
        invalid = false
        focused = false
    }
}
