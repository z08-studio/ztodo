import SwiftUI
import ZtodoCore

/// Keep both timers visible, even with the task inspector open.
struct TimerLayout {
    let width: CGFloat
    let short: Bool

    var popover: Bool { width < 216 }
    var mini: Bool { width < 138 }
    var stacked: Bool { width < 336 }
    var paired: Bool { !stacked || popover }
    var compact: Bool { short || stacked }
    var controlHeight: CGFloat { compact ? 28 : 32 }
    var gap: CGFloat { compact || width < 400 ? 6 : 8 }
    var controlsWidth: CGFloat {
        if popover { return 230 }
        if stacked { return width }
        return min(272, width * 0.46)
    }
    var fieldWidth: CGFloat { paired ? controlsWidth : max(112, width * 0.5) }
    var actionsWidth: CGFloat { paired ? controlsWidth : controlsWidth - fieldWidth - gap }
    // Leave a 24 pt target at either end of the history row for paging.
    var recentPageSize: Int { max(1, Int((actionsWidth - 48 + gap) / (46 + gap))) }
    var diameter: CGFloat {
        if mini { return 32 }
        if stacked { return short ? 38 : 46 }
        if compact { return width < 400 ? 50 : 58 }
        return width < 400 ? 62 : width < 480 ? 72 : 82
    }
    var digitSize: CGFloat {
        if mini { return 19 }
        if stacked { return width < 180 ? 22 : 28 }
        if compact { return width < 400 ? 30 : 36 }
        return width < 400 ? 37 : width < 480 ? 43 : 51
    }
}

struct TodayTimer: View {
    let workspace: Workspace
    let mode: TimerMode
    let layout: TimerLayout
    @State private var showControls = false
    @State private var input = ""
    @State private var invalid = false
    @State private var recentPage = 0
    @FocusState private var focused: Bool

    private var model: CountdownModel { workspace.timer }
    private var timer: TimerSession { model.session(mode) }
    private var tint: Color { mode == .focus ? Ink.blue : Ink.coral }
    private var fill: LinearGradient { mode == .focus ? Ink.primaryFill : Ink.breakFill }
    private var accent: Color { timer.finished ? Ink.danger : tint }

    var body: some View {
        let group = layout.stacked ? AnyLayout(VStackLayout(spacing: 7)) :
            AnyLayout(HStackLayout(spacing: layout.width < 400 ? 10 : 18))
        let clockLayout = layout.mini ? AnyLayout(VStackLayout(spacing: 4)) :
            AnyLayout(HStackLayout(spacing: layout.width < 400 ? 9 : 14))
        group {
            clockLayout {
                playButton
                readout
            }
            .frame(maxWidth: layout.stacked ? nil : .infinity, alignment: .leading)
            .popover(isPresented: $showControls) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(mode.rawValue).font(.headline).foregroundStyle(tint)
                    controls
                    if mode == .focus && !model.durations.recent.isEmpty {
                        recentTimes.frame(width: layout.actionsWidth, height: layout.controlHeight)
                    }
                }
                .padding(14)
            }
            if !layout.popover { controls }
        }
        .frame(maxWidth: 580)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(mode.rawValue)
        .onChange(of: layout.popover) { _, enabled in
            if !enabled { showControls = false }
        }
        .onChange(of: focused) { recentPage = 0 }
        .onChange(of: layout.recentPageSize) { recentPage = 0 }
        .onChange(of: timer.finished) { _, finished in
            // Keep the extension and dismissal controls available when time runs out.
            if finished { focused = false }
        }
        .onChange(of: workspace.isSearching) { _, searching in
            if searching { focused = false }
        }
    }

    private var controls: some View {
        let row = layout.paired ? AnyLayout(VStackLayout(spacing: layout.gap)) :
            AnyLayout(HStackLayout(spacing: layout.gap))
        return VStack(spacing: 4) {
            row {
                if timer.active { actions }
                commandField.frame(width: layout.fieldWidth)
                if !timer.active { actions }
            }
            if invalid {
                Text("Enter whole minutes from 1 to \(Countdown.limit / 60).")
                    .font(.caption).foregroundStyle(Ink.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: layout.controlsWidth)
    }

    private var actions: some View {
        Group {
            if focused && mode == .focus && !layout.popover { recentTimes }
            else if timer.active { sessionControls }
            else { quickTimes }
        }
        .frame(width: layout.actionsWidth, height: layout.controlHeight)
    }

    private var sessionControls: some View {
        let extend = timer.finished ? "Continue \(mode.rawValue) for 5 minutes" : "Add 5 minutes to \(mode.rawValue)"
        let reset = timer.finished ? "Dismiss \(mode.rawValue) alert" : mode == .break ? "End break" : "Reset Focus"
        let tight = layout.actionsWidth < 140
        return HStack(spacing: layout.gap) {
            smallButton(tight ? "+5m" : "+5 mins",
                        help: timer.canAddFiveMinutes ? extend : "Adding 5 minutes would exceed the timer limit") {
                model.addFiveMinutes(to: mode)
                closeEditor()
            }
            .disabled(!timer.canAddFiveMinutes)
            Button {
                model.reset(mode)
                closeEditor()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: timer.finished ? "xmark" : mode == .break ? "stop.fill" : "arrow.counterclockwise")
                    if !tight {
                        Text(timer.finished ? "Dismiss" : mode == .break ? "End" : "Reset").lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Ink.secondary)
                .frame(maxWidth: tight ? layout.controlHeight : .infinity,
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
        let values = mode == .focus ? model.durations.quick : TimerDurations.breakPresets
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
        let values = model.durations.recentChoices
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
                let verb = model.preferences.startOnEntry ? "Start" : "Set"
                let purpose = mode.rawValue
                smallButton(TimerDurations.label(seconds), help: "\(verb) \(purpose) for \(TimerDurations.spoken(seconds))",
                            selected: !timer.active && timer.clock.duration == seconds) {
                    model.chooseDuration(seconds, for: mode)
                    closeEditor()
                }
                .contextMenu {
                    if mode == .focus && model.durations.recent.contains(seconds) {
                        Button("Remove from Your Times") { model.forgetDuration(seconds) }
                    }
                }
            }
        }
    }

    private var playButton: some View {
        let size = layout.diameter
        let stroke: CGFloat = layout.compact ? 2.5 : 3.5
        return Button { model.toggle(mode) } label: {
            ZStack {
                Circle().stroke(accent.opacity(0.16), lineWidth: stroke)
                if timer.active && !timer.finished {
                    Circle().trim(from: 0, to: timer.remainingFraction)
                        .stroke(accent, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Circle().fill(timer.finished ? AnyShapeStyle(accent) : AnyShapeStyle(fill))
                    .padding(layout.compact ? 4 : 7)
                    .shadow(color: accent.opacity(0.16), radius: 4, y: 2)
                Image(systemName: timer.finished ? "arrow.clockwise" : timer.running ? "pause.fill" : "play.fill")
                    .font(.system(size: size * 0.32, weight: .semibold))
                    .foregroundStyle(.white)
                    .offset(x: timer.running || timer.finished ? 0 : 1)
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .actionHint("\(timer.playLabel) \(mode.rawValue)")
        .accessibilityLabel("\(timer.playLabel) \(mode.rawValue)")
    }

    private var status: String {
        let name = mode.rawValue
        switch timer.clock.phase {
        case .ready: return name
        case .running(let deadline):
            return "\(name) · Ends \(workspace.timeLabel(deadline))"
        case .paused: return "\(name) · Paused"
        case .finished: return mode == .focus ? "Time for a break" : "Back to focus"
        }
    }

    private var readout: some View {
        Button(action: editTime) {
            VStack(alignment: layout.mini ? .center : .leading, spacing: 1) {
                Text(timer.label)
                    .font(.system(size: layout.digitSize, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(timer.finished ? Ink.danger : Ink.text)
                    .lineLimit(1).minimumScaleFactor(0.5)
                HStack(spacing: 3) {
                    ViewThatFits(in: .horizontal) {
                        Text(status).fixedSize()
                        Text(timer.finished ? "Time’s up" : mode.rawValue)
                    }
                    if layout.popover { Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)) }
                }
                .font(.system(size: layout.compact ? 11.5 : 13, weight: .semibold))
                .foregroundStyle(accent)
                .lineLimit(1).minimumScaleFactor(0.75)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .actionHint(timer.clock.links.isEmpty ? "Click to enter a time" : "Click to enter a time · Right-click for linked items")
        .accessibilityLabel("Edit \(mode.rawValue)")
        .accessibilityValue("\(timer.label), \(status)")
        .contextMenu {
            if !timer.clock.links.isEmpty {
                Section("Show linked items") { linkedItems }
            }
        }
        .accessibilityActions { if mode == .focus { linkedItems } }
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
        let dense = layout.actionsWidth < 120
        return Button(action: action) {
            Text(title)
                .font(.system(size: dense ? 11.5 : 12.5, weight: .semibold, design: .rounded))
                .monospacedDigit().foregroundStyle(selected ? Color.white : tint)
                .lineLimit(1).minimumScaleFactor(focused ? 0.67 : 1)
                .fixedSize(horizontal: !focused, vertical: true)
                .padding(.horizontal, dense ? 2 : focused || layout.actionsWidth < 185 ? 4 : 9)
                .frame(maxWidth: .infinity, minHeight: layout.controlHeight)
                .background {
                    if selected { Capsule().fill(fill) }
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
        TimerInputField(session: timer, startOnEntry: model.preferences.startOnEntry, accent: tint,
                        input: $input, focused: $focused, width: layout.fieldWidth,
                        submit: submitTime, cancel: closeEditor)
            .onChange(of: input) { invalid = false }
            .padding(.leading, 11).padding(.trailing, 6)
            .frame(height: layout.controlHeight)
            .background {
                Capsule(style: .circular).fill(Ink.paper.opacity(0.88))
                    .onTapGesture(perform: editTime)
            }
            .overlay {
                Capsule(style: .circular).strokeBorder(invalid ? Ink.danger : focused ? tint : Ink.border)
                    .allowsHitTesting(false)
            }
    }

    private func editTime() {
        if layout.popover { showControls = true }
        else { focused = true }
    }

    private func submitTime() {
        let command = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if command.isEmpty || model.submit(command, for: mode) {
            closeEditor()
        } else {
            invalid = true
            focused = true
        }
    }

    private func closeEditor() {
        showControls = false
        input = ""
        invalid = false
        focused = false
    }
}
