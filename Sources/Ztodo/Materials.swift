import SwiftUI

// Keep the system's accessibility choices authoritative across the main window,
// titlebar accessories and Settings.
struct SurfacePreference: DynamicProperty {
    @AppStorage("translucentPanels") var enabled = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var available: Bool { !reduceTransparency && contrast == .standard }
    var translucent: Bool { enabled && available }
}

private struct WindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .sidebar
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct WorkspaceBackdrop: View {
    private var surface = SurfacePreference()

    var body: some View {
        ZStack {
            if surface.translucent {
                WindowBlur()
                LinearGradient(colors: [
                    Color(nsColor: Ink.window),
                    Ink.pair(0xD0E8FF, 0x1B3655).opacity(0.76),
                    Ink.pair(0xDCD7FF, 0x302754).opacity(0.78),
                    Ink.pair(0xFFE3E3, 0x472B49).opacity(0.8)
                ], startPoint: .top, endPoint: .bottom)
                LinearGradient(colors: [.clear, Ink.pair(0xA5EFE0, 0x145264).opacity(0.8)],
                               startPoint: .center, endPoint: .bottomTrailing)
            } else {
                Color(nsColor: Ink.window)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct GlassControl: ViewModifier {
    let radius: CGFloat
    private var surface = SurfacePreference()

    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
        if surface.translucent {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                content
                    .glassEffect(.regular, in: shape)
                    .background(Ink.pair(0xFFFFFF, 0x495979).opacity(0.59), in: shape)
                    .overlay { shape.strokeBorder(Ink.highlight.opacity(0.36)).allowsHitTesting(false) }
            } else {
                content.background(.thinMaterial, in: shape)
            }
            #else
            content.background(.thinMaterial, in: shape)
            #endif
        } else {
            content.background(Ink.paper, in: shape)
                .overlay { shape.strokeBorder(Ink.border).allowsHitTesting(false) }
        }
    }
}

extension View {
    func glassControl(radius: CGFloat) -> some View {
        modifier(GlassControl(radius: radius))
    }
}

// Only the inspector and other secondary surfaces let color through. The task
// list itself sits on an opaque canvas, even over a bright desktop.
struct InspectorSurface: View {
    private var surface = SurfacePreference()

    var body: some View {
        if surface.translucent {
            Rectangle().fill(.thinMaterial).overlay(Ink.raised.opacity(0.73))
        } else {
            Ink.raised
        }
    }
}

struct TimerSurface: View {
    let finished: Bool
    private var surface = SurfacePreference()

    var body: some View {
        if finished {
            Ink.pair(0xFFE9EC, 0x4A263A)
        } else if surface.translucent {
            LinearGradient(colors: [Ink.pair(0xD8ECFF, 0x223D65),
                                   Ink.pair(0xE4E4FF, 0x36305E),
                                   Ink.pair(0xF9E4F3, 0x4C3052)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay {
                    LinearGradient(colors: [Ink.paper.opacity(0.28), .clear],
                                   startPoint: .top, endPoint: .bottom)
                }
        } else {
            Ink.soft
        }
    }
}
