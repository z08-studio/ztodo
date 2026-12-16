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

/// Keep the timer's draft alive when opening an inspector changes the layout.
struct TodayOverview: View {
    let workspace: Workspace
    let tasks: [PlanEntry]
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let wide = width >= 976
        let short = height < 480
        let margin: CGFloat = width < 300 ? 4 : width < 480 ? 9 : 14
        let inset: CGFloat = width < 360 ? 8 : width < 600 ? 12 : wide ? 20 : 16
        let available = width - 2 * (margin + inset)
        let progressWidth = wide ? available * 0.245 : min(235, available * 0.38)
        let weatherWidth = wide ? available * 0.35 : available - progressWidth - 1
        let gap: CGFloat = wide ? inset : 0
        let timerWidth = wide ? available - progressWidth - weatherWidth - gap - 2 : available
        let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: short ? 6 : 10))
        let shape = RoundedRectangle(cornerRadius: width < 360 ? 14 : 20, style: .continuous)
        layout {
            TodayTimer(workspace: workspace, layout: TimerLayout(width: timerWidth, expanded: wide, short: short))
                .frame(width: timerWidth)
            if wide {
                separator.frame(width: 1, height: short ? 74 : 90).padding(.leading, gap)
            } else {
                separator.frame(height: 1)
            }
            HStack(spacing: 0) {
                TaskProgressView(progress: TodayProgress(tasks: tasks), width: progressWidth, expanded: wide, short: short)
                    .frame(width: progressWidth, alignment: wide ? .center : .leading)
                separator.frame(width: 1, height: wide ? (short ? 74 : 90) : (short ? 30 : 42))
                WeatherSummary(model: workspace.weather, width: weatherWidth, expanded: wide, short: short)
                    .frame(width: weatherWidth)
            }
        }
        .padding(.horizontal, inset)
        .padding(.vertical, short ? 8 : wide ? 19 : width < 360 ? 9 : 13)
        .background { TimerSurface(finished: workspace.timer.finished).clipShape(shape) }
        .overlay { shape.strokeBorder(Ink.highlight.opacity(0.5)).allowsHitTesting(false) }
        .padding(.horizontal, margin)
        .padding(.bottom, width < 360 ? 5 : 10)
    }

    private var separator: some View {
        Rectangle().fill(Ink.secondary.opacity(0.15)).accessibilityHidden(true)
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
        let size: CGFloat = expanded ? (width >= 280 && !short ? 82 : 62) : (mini || short ? 30 : 46)
        let stroke: CGFloat = expanded ? 7 : mini || short ? 3 : 4.5
        HStack(spacing: mini ? 6 : expanded && width >= 280 ? 17 : 10) {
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
            VStack(alignment: .leading, spacing: expanded ? 5 : 2) {
                if expanded {
                    Text("Today’s tasks").font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.secondary)
                }
                Text(mini ? "\(progress.completed)/\(progress.total)" : progress.summary)
                    .font(.system(size: expanded ? (width >= 280 ? 22 : 17) : 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Ink.text)
                if mini {
                    Text("Done").font(.system(size: 11)).foregroundStyle(Ink.secondary)
                } else if progress.total > 0 {
                    Text(progress.remaining == 0 ? "All done" : "\(progress.remaining) remaining")
                        .font(.system(size: expanded ? 13 : 12, weight: .medium))
                        .foregroundStyle(progress.remaining == 0 ? Ink.green : Ink.secondary)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.8).monospacedDigit()
        }
        .padding(.horizontal, expanded ? 10 : 0)
        .padding(.trailing, expanded ? 0 : 5)
        .help("Counts tasks and individually planned steps for today")
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel("Today’s tasks and steps")
        .accessibilityValue(progress.summary)
    }
}
