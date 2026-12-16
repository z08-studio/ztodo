import SwiftUI
import ZtodoCore

enum TimerLinkStatus: String {
    case linked = "Linked"
    case running = "Running"
    case paused = "Paused"

    var color: Color {
        switch self {
        case .linked: Ink.violet
        case .running: Ink.timerViolet
        case .paused: Ink.amber
        }
    }

    var symbol: String {
        switch self {
        case .linked: "link"
        case .running: "stopwatch"
        case .paused: "pause.circle"
        }
    }

    var showsTime: Bool { self != .linked }
}

extension CountdownModel {
    // Match the exact row, so timing a step never marks its parent or siblings.
    func linkStatus(for id: PlanID) -> TimerLinkStatus? {
        guard clock.links.contains(id) else { return nil }
        switch clock.phase {
        case .ready: return .linked
        case .running: return .running
        case .paused: return .paused
        case .finished: return nil
        }
    }
}

// Only the readout and track observe seconds. The task and its metadata stay
// on the slower link/phase updates, even when several rows share a countdown.
struct TimerLinkLabel: View {
    let timer: CountdownModel
    let status: TimerLinkStatus
    var iconOnly = false
    var hovering = false

    var readout: String? {
        guard !iconOnly else { return nil }
        return status.showsTime ? timer.label : status.rawValue
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: hovering ? "xmark" : status.symbol)
                .frame(width: 16)
            if let readout { Text(readout).monospacedDigit() }
        }
        .lineLimit(1)
        .foregroundStyle(status.color)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Timer")
        .accessibilityValue(status.showsTime
            ? "\(status.rawValue), \(TimerDurations.spoken(timer.seconds)) remaining"
            : status.rawValue)
    }
}

// Rows sharing a countdown should line up even when their titles and notes differ.
struct TimerLinkLayout {
    static let shortWidth: CGFloat = 32
    static let maxWidth: CGFloat = 100
    let showsReadout: Bool
    let trackWidth: CGFloat
    var compact: Bool { trackWidth < Self.maxWidth }

    init(width: CGFloat, today: Bool, status: TimerLinkStatus?) {
        // Other lists reserve space for a date and both planning actions.
        let available = today ? width : width - 130
        let extra = available - 390
        showsReadout = extra >= 0
        guard status?.showsTime == true, available >= 310 else {
            trackWidth = 0
            return
        }
        // Keep most of the extra room for the title and metadata.
        trackWidth = min(Self.maxWidth, Self.shortWidth + floor(max(0, extra) / 3))
    }
}

struct TimerLinkTrack: View {
    let timer: CountdownModel
    let status: TimerLinkStatus
    var width: CGFloat? = TimerLinkLayout.shortWidth

    var body: some View {
        if status.showsTime {
            let fraction = timer.remainingFraction
            GeometryReader { proxy in
                let diameter = proxy.size.height
                let offset = max(0, proxy.size.width - diameter) * fraction
                ZStack(alignment: .leading) {
                    Capsule().fill(status.color.opacity(0.18)).frame(height: diameter / 2)
                    Capsule().fill(status.color).frame(width: offset + diameter / 2, height: diameter / 2)
                    Circle().fill(status.color).frame(width: diameter, height: diameter).offset(x: offset)
                }
            }
            .frame(width: width, height: 6)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

struct TimerLinkAction: View {
    enum Style { case menu, icon, row }

    let workspace: Workspace
    let id: PlanID
    var style: Style = .menu
    @State private var hovering = false

    var body: some View {
        let status = workspace.timer.linkStatus(for: id)
        let blocked = !workspace.timer.canLink(id)
        let name = id.stepID == nil ? "Task" : "Step"
        let title = status == nil ? "Link Timer to \(name)" : "Unlink \(name) from Timer"
        if style == .menu {
            Button(blocked ? "\(title) (\(workspace.timer.clock.links.count)/\(Countdown.linkLimit))" : title, action: toggle)
                .disabled(blocked)
        } else if let status {
            Button(action: toggle) {
                TimerLinkLabel(timer: workspace.timer, status: status, iconOnly: style == .icon, hovering: hovering)
                    .font(.system(size: style == .row && status.showsTime ? 15 : 13, weight: .semibold, design: .rounded))
                    .frame(minWidth: 24, minHeight: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .onHover { hovering = $0 }
            .onDisappear { hovering = false }
            .actionHint("\(status.rawValue) · Unlink \(name.lowercased()) from this timer")
            .accessibilityLabel(title)
        } else {
            let hint = "Link \(name.lowercased()) to this timer"
            IconButton("timer", blocked ? CountdownModel.linkLimitMessage : hint, color: Ink.muted, action: toggle)
                .accessibilityLabel(blocked ? "\(title). \(CountdownModel.linkLimitMessage)" : title)
                .disabled(blocked)
        }
    }

    private func toggle() {
        if workspace.timer.clock.links.contains(id) { workspace.timer.unlink(id) }
        else { workspace.linkTimer(to: id) }
    }
}
