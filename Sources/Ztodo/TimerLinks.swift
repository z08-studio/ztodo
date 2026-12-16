import SwiftUI
import ZtodoCore

/// Names navigate to the original items. Linking and unlinking stay in the planner.
struct TimerLinkedItems: View {
    let entries: [PlanEntry]
    let compact: Bool
    let reveal: (PlanID) -> Void
    @State private var hovered: PlanID?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(entries) { entry in
                let name = entry.step == nil ? entry.title : "\(entry.title) · \(entry.task.title)"
                let highlighted = hovered == entry.id
                Button { reveal(entry.id) } label: {
                    HStack(spacing: 6) {
                        if !compact {
                            Image(systemName: entry.step == nil ? "link" : "arrow.turn.down.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(entry.step == nil ? Ink.blue : Ink.violet)
                                .frame(width: 13)
                        }
                        Text(entry.title)
                            .lineLimit(1)
                            .strikethrough(entry.isDone)
                            .underline(highlighted)
                            .foregroundStyle(highlighted ? Ink.blue : entry.isDone ? Ink.muted : Ink.text)
                    }
                    .frame(minHeight: 20)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside { hovered = entry.id }
                    else if hovered == entry.id { hovered = nil }
                }
                .actionHint("Open \(name)")
                .accessibilityLabel(entry.isDone ? "\(name), completed" : name)
                .accessibilityHint(entry.step == nil ? "Show task details" : "Show step in its task")
            }
        }
        .font(.system(size: 12.5, weight: .medium))
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, compact ? 5 : 12)
        .overlay(alignment: .leading) {
            Rectangle().fill(Ink.secondary.opacity(0.16)).frame(width: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Linked tasks")
    }
}

/// The same add/remove action is available in the inspector, list and week board.
struct TimerLinkAction: View {
    let workspace: Workspace
    let id: PlanID
    var asIcon = false
    var tint = Ink.muted

    var body: some View {
        let linked = workspace.timer.clock.links.contains(id)
        let blocked = !workspace.timer.canLink(id)
        let name = id.stepID == nil ? "Task" : "Step"
        let title = linked ? "Unlink \(name) from Timer" : "Link Timer to \(name)"
        if asIcon {
            let item = name.lowercased()
            let hint = linked ? "Unlink \(item) from this timer" : "Link \(item) to this timer"
            IconButton(linked ? "link" : "timer", blocked ? CountdownModel.linkLimitMessage : hint,
                       color: linked ? Ink.blue : tint, action: toggle)
                .accessibilityLabel(blocked ? "\(title). \(CountdownModel.linkLimitMessage)" : title)
                .disabled(blocked)
        } else {
            Button(blocked ? "\(title) (\(workspace.timer.clock.links.count)/\(Countdown.linkLimit))" : title, action: toggle)
                .disabled(blocked)
        }
    }

    private func toggle() {
        if workspace.timer.clock.links.contains(id) { workspace.timer.unlink(id) }
        else { workspace.linkTimer(to: id) }
    }
}
