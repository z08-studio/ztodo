import SwiftUI
import ZtodoCore

struct TaskRow: View {
    let workspace: Workspace
    let item: Todo
    let compact: Bool
    @State private var hovering = false

    private var selected: Bool { workspace.selectedTaskID == item.id }
    private var calendar: Calendar { workspace.schedule.calendar }
    private var finished: Int { item.steps.filter(\.isDone).count }
    private var nextStep: Step? {
        let timed = item.steps.filter { !$0.isDone && $0.time != nil }.sorted {
            ($0.time ?? .distantFuture) < ($1.time ?? .distantFuture)
        }
        return timed.first { step in
            guard let time = step.time else { return false }
            return workspace.schedule.includes(Day(time, in: calendar), in: workspace.section)
        } ?? timed.first
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                CheckButton(done: item.isDone, title: item.title) { workspace.toggle(item) }
                Button { workspace.selectedTaskID = item.id } label: {
                    HStack(spacing: 7) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title)
                                .font(.system(size: 14, weight: selected ? .medium : .regular))
                                .strikethrough(item.isDone)
                                .foregroundStyle(selected ? Ink.blue : item.isDone ? Ink.muted : Ink.text)
                                .lineLimit(2)
                            metadata
                        }
                        Spacer(minLength: 0)
                        if !item.notes.isEmpty && (!compact || item.steps.isEmpty) {
                            Image(systemName: "note.text").help("Has notes")
                        }
                        if !item.steps.isEmpty {
                            Label("\(finished)/\(item.steps.count)", systemImage: "checklist")
                                .monospacedDigit().fixedSize()
                        }
                    }
                    .foregroundStyle(selected ? Ink.blue : Ink.muted)
                    .font(.system(size: 11.5))
                    .frame(minHeight: 26)
                    .padding(.vertical, 8)
                    .padding(.trailing, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Show task details")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            .padding(.leading, 9)
            .background(selected ? Ink.soft.opacity(0.72) : hovering ? Ink.sidebar : .clear,
                        in: RoundedRectangle(cornerRadius: 5))
            .overlay(alignment: .leading) {
                if selected { Rectangle().fill(Ink.blue).frame(width: 2).padding(.vertical, 7) }
            }
            Rule()
        }
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Edit Task") { workspace.selectedTaskID = item.id }
            Button(item.isDone ? "Reopen" : "Complete") { workspace.toggle(item) }
            if !item.isDone {
                Button("Plan for Today") { plan(workspace.schedule.today) }
                Button("Plan for Tomorrow") { plan(Day(workspace.schedule.todayInterval.end, in: calendar)) }
            }
            Divider()
            Button("Delete Task…", role: .destructive) { workspace.sheet = .removeTask(item) }
        }
    }

    @ViewBuilder private var metadata: some View {
        let showDay = item.day != nil && (workspace.section != .today || item.day != workspace.schedule.today)
        let showList = item.listID != nil && workspace.section.listID == nil
        let timed = !item.isDone ? nextStep : nil
        if showDay || showList || item.rule != .never || timed != nil {
            HStack(spacing: 8) {
                if let day = item.day, showDay {
                    Label(workspace.label(day), systemImage: "calendar")
                        .foregroundStyle(day < workspace.schedule.today && !item.isDone ? Ink.danger : Ink.muted)
                        .layoutPriority(1)
                }
                if item.rule != .never {
                    if compact { Image(systemName: "repeat").help(item.rule.rawValue) }
                    else { Label(item.rule.rawValue, systemImage: "repeat") }
                }
                if let step = timed, let time = step.time {
                    Label(compact ? workspace.timeLabel(time) : "\(workspace.timeLabel(time))  \(step.title)",
                          systemImage: "clock")
                        .foregroundStyle(Ink.blue)
                }
                if let id = item.listID, showList && (!compact || (timed == nil && !showDay)) {
                    Label(workspace.title(for: .list(id)), systemImage: "list.bullet")
                }
            }
            .labelStyle(.titleAndIcon).lineLimit(1)
        }
    }

    private func plan(_ date: Day) {
        guard let index = workspace.planner.items.firstIndex(where: { $0.id == item.id }) else { return }
        workspace.planner.items[index].schedule(on: date)
        workspace.checkVisibility(item.id)
    }
}
