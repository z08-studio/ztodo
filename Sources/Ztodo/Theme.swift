import SwiftUI

// Keep labels opaque even when the surfaces behind them are translucent.
enum Ink {
    static let window = adaptive(0xE1EDFF, 0x18223A)
    static let paper = pair(0xFFFFFF, 0x1C2233)
    static let sidebar = pair(0xF2F5FC, 0x171D2D)
    static let raised = pair(0xF7F8FE, 0x252E44)
    static let text = pair(0x17213B, 0xF3F6FF)
    static let secondary = pair(0x384565, 0xD4DEF5)
    static let muted = pair(0x596584, 0xA7B5D3)
    static let line = pair(0xE9ECF5, 0x343D54)
    static let border = pair(0xD6DEEF, 0x46516D)
    static let blue = pair(0x245BCE, 0x99C3FF)
    static let soft = pair(0xE9F1FF, 0x2B4066)
    static let accentBorder = pair(0xAAC8FF, 0x537FC3)
    static let danger = pair(0xB42B4F, 0xFF94AD)
    static let green = pair(0x08745A, 0x6AE3C2)
    static let mint = pair(0x0C9B79, 0x4FD2AB)
    static let violet = pair(0x6C45BF, 0xC7ACFF)
    static let timerViolet = pair(0x734BE0, 0xC7ACFF)
    static let amber = pair(0x9E4C03, 0xFFBE75)
    static let coral = pair(0xB2461A, 0xFFB288)
    static let breakFill = LinearGradient(colors: [pair(0xF58C48, 0xE57641), pair(0xE65D47, 0xCA5347)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing)
    static let sun = pair(0xF48A15, 0xFFBD58)
    static let highlight = Color.white.opacity(0.62)
    static let shadow = pair(0x243B84, 0x030614)
    static let primaryFill = LinearGradient(colors: [pair(0x2869DC, 0x2D6ADC), pair(0x3855D4, 0x4F51CF)],
                                            startPoint: .topLeading, endPoint: .bottomTrailing)

    static func pair(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: adaptive(light, dark))
    }

    private static func adaptive(_ light: Int, _ dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
    }
}

enum AppBrand {
    static let name = "zTodo"
}

struct BrandMark: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: size, weight: .semibold))
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, Ink.primaryFill)
            .accessibilityHidden(true)
    }
}

struct BrandTitle: View {
    var body: some View {
        HStack(spacing: 6) {
            BrandMark(size: 19)
            Text(AppBrand.name)
                .font(.system(size: 16.5, weight: .semibold))
                .tracking(-0.35)
                .foregroundStyle(Ink.text)
        }
        .padding(.leading, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct TitleControls: View {
    let workspace: Workspace

    var body: some View {
        let timer = workspace.timer.current
        HStack(spacing: 2) {
            if !workspace.hasInlineTimer && (timer.active || !timer.clock.links.isEmpty) {
                if workspace.loadError == nil {
                    Button(action: workspace.revealCountdown) {
                        HStack(spacing: 4) {
                            if case .paused = timer.clock.phase { Image(systemName: "pause.circle") }
                            else { Image(systemName: timer.mode == .break ? "cup.and.saucer.fill" : "timer") }
                            if timer.active { Text(timer.label).monospacedDigit() }
                        }
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 5).frame(height: 24)
                        .foregroundStyle(timer.finished ? Ink.danger : timer.mode == .break ? Ink.coral : Ink.blue)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Show \(timer.mode.rawValue) in Today")
                    .accessibilityValue(timer.active ? timer.label : "")
                    .actionHint("Show \(timer.mode.rawValue) in Today")
                }
                if timer.finished {
                    IconButton("xmark.circle", "Dismiss timer alert", color: Ink.danger) { workspace.timer.reset(timer.mode) }
                }
            }
            IconButton(workspace.floats ? "pin.fill" : "pin",
                       workspace.floats ? "Stop keeping window on top (⌥⌘P)" : "Keep window on top (⌥⌘P)",
                       color: workspace.floats ? Ink.blue : Ink.secondary) {
                workspace.floats.toggle()
            }
            IconButton("arrow.counterclockwise", "Reset window size and position (⌥⌘0)", action: workspace.resetWindow)
            IconButton("gearshape", "Open Settings (⌘,)") { workspace.showSettings(.general) }
        }
        .padding(3)
        .glassControl(radius: 16)
        .padding(.trailing, 8)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .frame(maxHeight: .infinity)
    }
}

struct IconButton: View {
    let icon: String
    let label: String
    let color: Color
    let action: () -> Void
    @State private var hover = false

    init(_ icon: String, _ label: String, color: Color = Ink.secondary, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.color = color
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 24, height: 24)
                .background(hover ? Ink.blue.opacity(0.12) : .clear, in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .actionHint(label)
        .accessibilityLabel(label)
    }
}

struct CheckButton: View {
    let done: Bool
    let title: String
    var small = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: done ? "checkmark.circle.fill" : hover ? "checkmark.circle" : "circle")
                .font(.system(size: small ? 15 : 18, weight: .regular))
                .foregroundStyle(done ? Ink.mint : hover ? Ink.green : Ink.muted.opacity(0.8))
                .frame(width: small ? 18 : 22, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityLabel(done ? "Reopen \(title)" : "Complete \(title)")
        .actionHint(done ? "Mark as incomplete" : "Mark as complete")
    }
}

struct Rule: View {
    var body: some View { Rectangle().fill(Ink.line).frame(height: 1) }
}

struct ToolLabel: View {
    let icon: String
    let text: String
    var active = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
            Text(text).lineLimit(1)
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(active ? Ink.blue : Ink.secondary)
        .padding(.horizontal, 9)
        .frame(height: 27)
        .background(active ? Ink.soft : Ink.paper, in: Capsule(style: .circular))
        .overlay { Capsule(style: .circular).strokeBorder(active ? Ink.blue.opacity(0.15) : Ink.border) }
        .contentShape(Rectangle())
    }
}
