import SwiftUI
import ZtodoCore

/// Uses all planned tasks and steps, including completions hidden by search or disclosure.
struct TodayProgress {
    let completed: Int
    let total: Int

    init(tasks: [PlanEntry]) {
        total = tasks.count
        completed = tasks.count(where: \.isDone)
    }

    var remaining: Int { total - completed }
    var fraction: Double { total == 0 ? 0 : Double(completed) / Double(total) }
    var percent: Int {
        guard total > 0 else { return 0 }
        return remaining == 0 ? 100 : min(99, Int((fraction * 100).rounded()))
    }

    var summary: String {
        total == 0 ? "No tasks yet" : "\(completed) of \(total) done"
    }
}

/// Split the available space equally between the two clocks. Narrow columns
/// keep both clocks in place and expose the duration controls on click.
struct TodayLayout {
    let margin: CGFloat
    let inset: CGFloat
    let gap: CGFloat
    let progressWidth: CGFloat
    let timer: TimerLayout

    init(width: CGFloat, height: CGFloat) {
        margin = width < 300 ? 4 : width < 480 ? 9 : 14
        inset = width < 360 ? 8 : width < 600 ? 12 : width < 980 ? 14 : 20
        gap = width < 360 ? 4 : width < 600 ? 8 : width < 980 ? 12 : 20
        let available = width - 2 * (margin + inset + gap + 1)
        // Reserve room for two rows of controls as soon as both can fit.
        let minimum = max(42, available * 0.15)
        progressWidth = min(available * 0.225, max(minimum, available - 2 * 216))
        let side = (available - progressWidth) / 2
        timer = TimerLayout(width: side, short: height < 480)
    }
}

struct TodayOverview: View {
    let workspace: Workspace
    let tasks: [PlanEntry]
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let layout = TodayLayout(width: width, height: height)
        let timer = layout.timer
        let shape = RoundedRectangle(cornerRadius: width < 360 ? 14 : 20, style: .continuous)
        let line = Rectangle().fill(Ink.secondary.opacity(0.15))
            .frame(width: 1, height: timer.short ? 54 : timer.popover ? 44 : 90)
            .accessibilityHidden(true)
        HStack(spacing: 0) {
            TodayTimer(workspace: workspace, mode: .focus, layout: timer)
                .frame(width: timer.width)
            line.padding(.leading, layout.gap)
            TaskProgressView(progress: TodayProgress(tasks: tasks), width: layout.progressWidth,
                             expanded: layout.progressWidth >= 196, short: timer.short)
                .frame(width: layout.progressWidth)
            line.padding(.trailing, layout.gap)
            TodayTimer(workspace: workspace, mode: .break, layout: timer)
                .frame(width: timer.width)
        }
        .padding(.horizontal, layout.inset)
        .padding(.vertical, timer.short ? 8 : timer.stacked ? 11 : 19)
        .background { TimerSurface(finished: workspace.timer.current.finished).clipShape(shape) }
        .overlay { shape.strokeBorder(Ink.highlight.opacity(0.5)).allowsHitTesting(false) }
        .padding(.horizontal, layout.margin)
        .padding(.bottom, width < 360 ? 5 : 10)
    }
}

private struct TaskProgressView: View {
    let progress: TodayProgress
    let width: CGFloat
    let expanded: Bool
    let short: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let mini = width < 145
        let vertical = width < 126
        let size: CGFloat = expanded ? (width >= 280 && !short ? 82 : 62) : (mini || short ? 30 : 46)
        let stroke: CGFloat = expanded ? 7 : mini || short ? 3 : 4.5
        let group = vertical ? AnyLayout(VStackLayout(spacing: 4)) :
            AnyLayout(HStackLayout(spacing: mini ? 6 : expanded && width >= 280 ? 17 : 10))
        group {
            ZStack {
                Circle().stroke(Ink.green.opacity(0.13), lineWidth: stroke)
                Circle()
                    .trim(from: 0, to: progress.fraction)
                    .stroke(LinearGradient(colors: [Ink.mint, Ink.green], startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: progress.fraction)
                if progress.total == 0 || progress.remaining == 0 {
                    Image(systemName: progress.total == 0 ? "checklist" : "checkmark")
                        .font(.system(size: size * 0.36, weight: .bold)).foregroundStyle(Ink.green)
                } else if size >= 46 {
                    Text("\(progress.percent)%")
                        .font(.system(size: size * 0.235, weight: .bold, design: .rounded))
                        .foregroundStyle(Ink.green)
                } else {
                    Image(systemName: "checkmark").font(.caption2.bold()).foregroundStyle(Ink.green)
                }
            }
            .frame(width: size, height: size)
            .padding(stroke / 2)
            VStack(alignment: vertical ? .center : .leading, spacing: expanded ? 5 : 2) {
                if expanded {
                    Text("Today’s tasks").font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.secondary)
                }
                Text(mini ? "\(progress.completed)/\(progress.total)" : progress.summary)
                    .font(.system(size: expanded ? (width >= 280 ? 22 : 17) : 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Ink.text)
                if mini && !vertical {
                    Text("Done").font(.system(size: 11)).foregroundStyle(Ink.secondary)
                } else if !vertical && progress.total > 0 {
                    Text(progress.remaining == 0 ? "All done" : "\(progress.remaining) remaining")
                        .font(.system(size: expanded ? 13 : 12, weight: .medium))
                        .foregroundStyle(progress.remaining == 0 ? Ink.green : Ink.secondary)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.8).monospacedDigit()
        }
        .padding(.horizontal, expanded ? 10 : vertical ? 0 : 6)
        .help("Counts tasks and individually planned steps for today")
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel("Today’s tasks and steps")
        .accessibilityValue(progress.summary)
    }
}
