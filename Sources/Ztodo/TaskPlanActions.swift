import SwiftUI
import ZtodoCore

extension PlanEntry {
    /// The same operation can be reached from the row, details or From Tasks.
    func planningHint(for destination: SectionID, schedule: Schedule) -> String {
        let day = day(in: schedule.calendar)
        guard belongs(to: destination, schedule: schedule) else {
            if destination == .week {
                return day == nil ? "Add to This Week · Any day" : "Add to This Week · Keep the existing date"
            }
            return day == nil ? "Add to Today" : "Move to Today"
        }
        let remove = day == schedule.today ? "Remove from Today and This Week" : "Remove from This Week"
        if weekDay(in: schedule) == nil {
            return day == nil ? remove : "\(remove) · Keep the existing date"
        }
        if step?.time != nil { return "\(remove) and clear the step time…" }
        if step == nil && task.rule != .never { return "\(remove) and turn off repeat…" }
        return day == schedule.today ? remove : "\(remove) and clear the date"
    }
}

struct TaskStarButton: View {
    let workspace: Workspace
    let task: Todo
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !task.isDone {
            let title = task.isStarred ? "Unstar and restore original order" : "Star to sort above unstarred tasks"
            IconButton(task.isStarred ? "star.fill" : "star", title,
                       color: task.isStarred ? Ink.sun : Ink.muted.opacity(0.8)) {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                    workspace.toggleStar(task.id)
                }
            }
            .imageScale(.large)
            .accessibilityLabel("\(title), \(task.title)")
            .accessibilityAddTraits(task.isStarred ? .isSelected : [])
        } else if task.isStarred {
            Image(systemName: "star.fill").foregroundStyle(Ink.sun)
                .frame(width: 24, height: 24).accessibilityLabel("Starred")
                .actionHint("Reopen this task to change its star")
        }
    }
}

struct TaskPlanActions: View {
    enum Style { case panel, row, menu }

    let workspace: Workspace
    let entry: PlanEntry
    let style: Style

    var body: some View {
        if style == .menu { actions }
        else {
            HStack(spacing: style == .panel ? 8 : 4) { actions }
                .accessibilityElement(children: .contain)
        }
    }

    @ViewBuilder private var actions: some View {
        let today = entry.belongs(to: .today, schedule: workspace.schedule)
        let week = entry.belongs(to: .week, schedule: workspace.schedule)
        let remove = today ? "Remove from Today and This Week" : "Remove from This Week"
        action(.today, "Add to today", icon: "sun.max", selectedIcon: "sun.max.fill", selectedTitle: "Today",
               color: Ink.amber, background: Ink.pair(0xFFF0D8, 0x493328),
               removal: today ? remove : nil)
        // Both highlighted buttons do the same thing. Show it only once in menus.
        if style != .menu || !today {
            action(.week, "Add to this week", icon: "calendar", selectedIcon: "calendar.badge.checkmark", selectedTitle: "This week",
                   color: Ink.violet, background: Ink.pair(0xEDE6FF, 0x392F58),
                   removal: week ? remove : nil)
        }
    }

    @ViewBuilder private func action(_ destination: SectionID, _ title: String, icon: String, selectedIcon: String,
                                     selectedTitle: String, color: Color, background: Color, removal: String?) -> some View {
        let selected = removal != nil
        let help = entry.planningHint(for: destination, schedule: workspace.schedule)
        let perform = { workspace.togglePlan(entry.id, in: destination) }
        switch style {
        case .menu:
            Button(removal ?? title, systemImage: selected ? "calendar.badge.minus" : icon, action: perform)
        case .row:
            IconButton(selected ? selectedIcon : icon, help, color: selected ? color : Ink.muted, action: perform)
                .background(selected ? background : .clear, in: RoundedRectangle(cornerRadius: 7))
                .accessibilityAddTraits(selected ? .isSelected : [])
        case .panel:
            Button(action: perform) {
                HStack(spacing: 5) {
                    Image(systemName: selected ? selectedIcon : icon)
                    Text(selected ? selectedTitle : title).lineLimit(1).minimumScaleFactor(0.89)
                    if selected { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }
                }
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(color)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(background, in: RoundedRectangle(cornerRadius: 11))
                .overlay {
                    RoundedRectangle(cornerRadius: 11).strokeBorder(color.opacity(selected ? 0.12 : 0.28))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .actionHint(help).accessibilityLabel(help)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}
