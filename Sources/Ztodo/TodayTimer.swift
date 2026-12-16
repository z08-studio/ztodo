import SwiftUI
import ZtodoCore

/// Stays above Today's scrolling list. Only the command draft belongs to this view.
struct TodayTimer: View {
    let workspace: Workspace
    let width: CGFloat
    let expanded: Bool
    let short: Bool
    @State private var input = ""
    @State private var invalid = false
    @FocusState private var focused: Bool

    private var timer: CountdownModel { workspace.timer }
    private var compact: Bool { !expanded && width < 560 }
    private var compactInput: Bool { width < 320 }
    private var showsHours: Bool { timer.label.count > 5 }

    var body: some View {
        let linked = workspace.linkedTimerEntries
        let narrow = width < 300 && !linked.isEmpty
        let singleRow = !expanded && !compact && (linked.isEmpty || width >= 650)
        let gap: CGFloat = compact || width < 410 ? 5 : 11
        let clockLayout = narrow && showsHours ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(spacing: gap))
        VStack(alignment: .leading, spacing: expanded && !short ? 14 : 6) {
            HStack(spacing: gap) {
                clockLayout {
                    playButton
                    readout
                }
                .fixedSize()
                if singleRow && timer.active { sessionControls }
                if !linked.isEmpty {
                    TimerLinkedItems(entries: linked, compact: narrow, reveal: workspace.showTimerLink)
                }
                if !narrow { Spacer(minLength: 0) }
                if singleRow {
                    if !timer.active { quickTimes }
                    commandField.frame(width: width >= 785 ? 220 : 150)
                }
                if !narrow { options }
            }
            if !singleRow {
                HStack(spacing: expanded ? 10 : narrow ? 4 : 7) {
                    if timer.active { sessionControls }
                    else { quickTimes.layoutPriority(1) }
                    commandField.frame(minWidth: narrow ? 84 : compactInput ? 110 : 150)
                    if narrow { options }
                }
            }
            if invalid {
                Text("Use \(TimerInputField.examples).")
                    .font(.caption).foregroundStyle(Ink.danger)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Today timer")
        .onChange(of: workspace.isSearching) { _, searching in
            if searching { focused = false }
        }
    }

    @ViewBuilder private var sessionControls: some View {
        let extend = timer.finished ? "Start a new 5-minute timer" : "Add 5 minutes"
        smallButton("+5mins", help: timer.canAddFiveMinutes ? extend : "Adding 5 minutes would exceed the timer limit") {
            timer.addFiveMinutes()
        }
            .disabled(!timer.canAddFiveMinutes)
        IconButton(timer.finished ? "xmark" : "arrow.counterclockwise",
                   timer.finished ? "Dismiss alert" : "Reset timer") {
            timer.reset()
            closeEditor()
        }
    }

    private var quickTimes: some View {
        let values = timer.durations.quick
        return ViewThatFits(in: .horizontal) {
            shortcuts(values.prefix(4))
            shortcuts(values.prefix(3))
            shortcuts(values.prefix(2))
            shortcuts(values.prefix(1))
            Color.clear.frame(width: 0, height: 0)
        }
    }

    private func shortcuts(_ values: ArraySlice<Int>) -> some View {
        HStack(spacing: expanded && width >= 440 ? 7 : 5) {
            ForEach(values, id: \.self) { seconds in
                let verb = timer.preferences.startOnEntry ? "Start" : "Set"
                smallButton(TimerDurations.label(seconds), help: "\(verb) timer for \(TimerDurations.spoken(seconds))",
                            selected: timer.clock.duration == seconds) {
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
        .fixedSize()
    }

    private var playButton: some View {
        let size: CGFloat = expanded ? (short || width < 400 ? 54 : 68) : (compact || short ? 38 : 50)
        let color = timer.finished ? Ink.danger : timer.running ? Ink.green : Ink.blue
        return Button { timer.toggle() } label: {
            ZStack {
                Circle().stroke(color.opacity(0.16), lineWidth: expanded ? 3.5 : 2.5)
                if timer.active && !timer.finished {
                    Circle().trim(from: 0, to: timer.remainingFraction)
                        .stroke(color, style: StrokeStyle(lineWidth: expanded ? 3.5 : 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Circle().fill(timer.finished ? AnyShapeStyle(Ink.danger) :
                                timer.running ? AnyShapeStyle(Ink.green) : AnyShapeStyle(Ink.primaryFill))
                    .padding(expanded ? 6 : 4)
                    .shadow(color: color.opacity(0.16), radius: 4, y: 2)
                Image(systemName: timer.finished ? "arrow.clockwise" : timer.running ? "pause.fill" : "play.fill")
                    .font(.system(size: size * 0.32, weight: .semibold))
                    .foregroundStyle(timer.finished || timer.running ? Ink.paper : .white)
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

    private var digitSize: CGFloat {
        if width < 316 && showsHours { return 21 }
        if expanded && showsHours && width < 485 {
            return width < 405 ? 32 : 37
        }
        if expanded { return short || width < 400 ? 38 : 48 }
        return compact || short ? 24 : 33
    }

    private var readout: some View {
        Button(action: editTime) {
            VStack(alignment: .leading, spacing: 1) {
                Text(timer.label)
                    .font(.system(size: digitSize, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(timer.finished ? Ink.danger : Ink.text)
                    .lineLimit(1).minimumScaleFactor(0.65)
                Text(status).font(.system(size: expanded ? 13 : 11.5, weight: .medium))
                    .foregroundStyle(timer.finished ? Ink.danger : timer.running ? Ink.green : Ink.secondary)
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .frame(maxWidth: compactInput ? 96 : nil, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .actionHint("Click to enter a time · 50 mins or +5mins")
        .accessibilityLabel("Edit timer")
        .accessibilityValue("\(timer.label), \(status)")
    }

    private func smallButton(_ title: String, help: String, selected: Bool = false,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .monospacedDigit().foregroundStyle(selected ? Color.white : Ink.blue)
                .padding(.horizontal, expanded && width >= 440 ? 11 : 8).frame(minWidth: 39, minHeight: expanded ? 32 : 26)
                .background {
                    if selected { Capsule().fill(Ink.primaryFill) }
                    else { Color.clear.glassControl(radius: expanded ? 16 : 13) }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .actionHint(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var commandField: some View {
        HStack(spacing: 5) {
            Image(systemName: "clock").foregroundStyle(Ink.muted)
                .actionHint(TimerInputField.helpText).accessibilityHidden(true)
            TimerInputField(model: timer, input: $input, invalid: $invalid, focused: $focused, compact: compactInput)
        }
        .font(.system(size: 12.5))
        .padding(.horizontal, 10).frame(height: expanded ? 32 : 30)
        .background(Ink.paper.opacity(0.86), in: Capsule(style: .circular))
        .overlay {
            Capsule(style: .circular).strokeBorder(invalid ? Ink.danger : focused ? Ink.blue : Ink.border)
                .allowsHitTesting(false)
        }
        .contentShape(Capsule())
        .onTapGesture(perform: editTime)
    }

    private var options: some View {
        Menu {
            Button("Set Time…", action: editTime)
            Menu("Durations") { TimerPresets(model: timer, onSelect: closeEditor) }
            Divider()
            Button("Timer Settings…") { workspace.showSettings(.timer) }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 13, weight: .medium))
                .foregroundStyle(Ink.secondary).frame(width: 24, height: 24)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .actionHint("Set time, choose a duration or open timer settings")
        .accessibilityLabel("Timer options")
    }

    private func editTime() {
        focused = true
    }

    private func closeEditor() {
        input = ""
        invalid = false
        focused = false
    }
}
