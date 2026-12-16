import SwiftUI
import ZtodoCore

struct StepDestination: Equatable {
    let target: UUID
    let after: Bool
}

// A drag belongs to the selected task. Row heights include wrapped titles and expanded notes.
struct StepDrag {
    let taskID: UUID
    let stepID: UUID
    let location: CGPoint

    func destination(in item: Todo, frames: [UUID: CGRect]) -> StepDestination? {
        guard taskID == item.id, let source = item.steps.firstIndex(where: { $0.id == stepID }) else { return nil }
        for (index, step) in item.steps.enumerated() {
            guard let frame = frames[step.id] else { continue }
            var hit = frame.insetBy(dx: -12, dy: -1)
            if index == 0 { hit.origin.y -= 12; hit.size.height += 12 }
            if index == item.steps.count - 1 { hit.size.height += 12 }
            if hit.contains(location) {
                guard index != source else { return nil }
                return StepDestination(target: step.id, after: index > source)
            }
        }
        return nil
    }
}

private struct StepFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct StepList: View {
    static let handleWidth: CGFloat = 16
    let workspace: Workspace
    @Binding var item: Todo
    @GestureState private var drag: StepDrag?
    @State private var hovered: UUID?
    @State private var frames: [UUID: CGRect] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let destination = drag?.destination(in: item, frames: frames)
        VStack(spacing: 0) {
            ForEach(item.steps) { step in
                let selected = workspace.selectedEntryID?.stepID == step.id
                HStack(alignment: .top, spacing: 0) {
                    if item.steps.count > 1 {
                        handle(for: step)
                    } else {
                        Color.clear.frame(width: Self.handleWidth, height: 40)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    StepRow(workspace: workspace, item: $item, step: binding(for: step))
                }
                .padding(.trailing, 8)
                .contentShape(Rectangle())
                .onHover { inside in
                    if inside { hovered = step.id }
                    else if hovered == step.id { hovered = nil }
                }
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(key: StepFrames.self, value: [step.id: proxy.frame(in: .named(item.id))])
                    }
                }
                .background {
                    if selected || hovered == step.id {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(selected ? Ink.soft : Ink.sidebar)
                            .padding(2)
                    }
                }
                .overlay(alignment: .bottom) {
                    Rule().padding(.leading, Self.handleWidth + 25).padding(.trailing, 12)
                        .allowsHitTesting(false)
                }
                .id(step.id)
                .opacity(drag?.stepID == step.id ? 0.45 : 1)
                .overlay(alignment: destination?.after == true ? .bottom : .top) {
                    if destination?.target == step.id {
                        Capsule().fill(Ink.blue).frame(height: 2).allowsHitTesting(false)
                    }
                }
            }
        }
        .coordinateSpace(name: item.id)
        .onPreferenceChange(StepFrames.self) { frames = $0 }
        .overlay(alignment: .topLeading) {
            if let drag, let step = item.steps.first(where: { $0.id == drag.stepID }) {
                Label(step.title, systemImage: "circle.grid.2x3.fill")
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .foregroundStyle(Ink.blue)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Ink.soft, in: RoundedRectangle(cornerRadius: 6))
                    .offset(x: 24, y: drag.location.y - 14)
                    .allowsHitTesting(false)
            }
        }
    }

    private func handle(for step: Step) -> some View {
        Image(systemName: "circle.grid.2x3.fill")
            .font(.system(size: 9))
            .foregroundStyle(hovered == step.id || drag?.stepID == step.id ? Ink.muted : .clear)
            .frame(width: Self.handleWidth, height: 40)
            .contentShape(Rectangle())
            .actionHint("Drag to reorder steps")
            .accessibilityLabel("Drag to reorder \(step.title)")
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named(item.id))
                .updating($drag) { value, state, _ in
                    state = StepDrag(taskID: item.id, stepID: step.id, location: value.location)
                }
                .onEnded { value in
                    let drop = StepDrag(taskID: item.id, stepID: step.id, location: value.location)
                    guard let destination = drop.destination(in: item, frames: frames),
                          let index = item.steps.firstIndex(where: { $0.id == destination.target }) else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                        item.moveStep(step.id, to: index)
                    }
                })
    }

    private func binding(for step: Step) -> Binding<Step> {
        Binding(get: { item.steps.first(where: { $0.id == step.id }) ?? step }, set: { updated in
            guard let index = item.steps.firstIndex(where: { $0.id == step.id }) else { return }
            item.steps[index] = updated
        })
    }
}
