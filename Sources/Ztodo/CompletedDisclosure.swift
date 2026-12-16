import SwiftUI

/// The week board and list share the same disclosure, including its saved state.
struct CompletedDisclosure: View {
    enum Layout { case list, compactList, board }

    let count: Int
    let layout: Layout
    let list: String
    let expanded: Bool
    let toggle: () -> Void
    let remembersChoice: Bool
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(workspace: Workspace, count: Int, layout: Layout) {
        self.init(count: count, list: workspace.title(for: workspace.section), expanded: workspace.showCompleted,
                  layout: layout, remembersChoice: true, toggle: workspace.toggleCompletedVisibility)
    }

    init(count: Int, list: String, expanded: Bool, layout: Layout = .compactList, remembersChoice: Bool = false,
         toggle: @escaping () -> Void) {
        self.count = count
        self.layout = layout
        self.list = list
        self.expanded = expanded
        self.toggle = toggle
        self.remembersChoice = remembersChoice
    }

    private var action: String { expanded ? "Hide" : "Show" }

    var body: some View {
        Button(action: toggle) {
            if layout == .board {
                ViewThatFits(in: .horizontal) {
                    label(showTitle: true).fixedSize()
                    label(showTitle: false).fixedSize()
                }
            } else {
                label(showTitle: true)
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("\(action) completed items in \(list)." + (remembersChoice ? " \(AppBrand.name) remembers this choice for each list." : ""))
        .accessibilityLabel("Completed in \(list), \(count)")
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        .accessibilityHint("\(action) completed items in this list")
    }

    private func label(showTitle: Bool) -> some View {
        HStack(spacing: layout == .list ? 7 : 5) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: layout == .list ? 15 : 13))
            if showTitle { Text("Completed") }
            Text("\(count)")
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .padding(.horizontal, 5).frame(minWidth: 19, minHeight: 19)
                .background(Ink.mint.opacity(0.13), in: Capsule())
            if layout != .board {
                Spacer(minLength: 0)
                Text(action).font(.system(size: 12, weight: .medium))
            }
            Image(systemName: "chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .rotationEffect(.degrees(expanded ? 180 : 0))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: expanded)
        }
        .font(.system(size: layout == .list ? 13 : 12, weight: .semibold))
        .lineLimit(1)
        .foregroundStyle(Ink.green)
        .padding(.horizontal, layout == .list ? 12 : 7)
        .frame(height: layout == .board ? 27 : 35)
        .background(Ink.mint.opacity(hovering ? 0.14 : expanded ? 0.1 : 0.065),
                    in: RoundedRectangle(cornerRadius: layout == .board ? 7 : 9))
        .contentShape(Rectangle())
    }
}
