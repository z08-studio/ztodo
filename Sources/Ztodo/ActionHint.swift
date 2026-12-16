import SwiftUI

extension View {
    /// Short hints for compact controls. Keep the button itself responsible for keyboard and VoiceOver access.
    func actionHint(_ text: String) -> some View {
        background {
            HintTarget(text: text)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct HintTarget: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> HintAnchor { HintAnchor() }

    func updateNSView(_ view: HintAnchor, context: Context) {
        if view.text != text {
            ActionHintPresenter.shared.leave(view)
            view.text = text
        }
    }
}

/// A tracking area also works for disabled actions, such as a full timer.
private final class HintAnchor: NSView {
    var text = ""

    override init(frame: NSRect) {
        super.init(frame: frame)
        // Without clipping, visibleRect may cover the entire scroll view on macOS.
        clipsToBounds = true
        setAccessibilityElement(false)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseEnteredAndExited],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func mouseEntered(with event: NSEvent) { ActionHintPresenter.shared.enter(self) }
    override func mouseExited(with event: NSEvent) { ActionHintPresenter.shared.leave(self) }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window { ActionHintPresenter.shared.leave(self) }
        super.viewWillMove(toWindow: newWindow)
    }
}

enum HintPlacement {
    static func origin(for size: CGSize, near target: CGRect, within screen: CGRect) -> CGPoint {
        let safe = screen.insetBy(dx: 6, dy: 6)
        let x = min(target.midX - size.width / 2, safe.maxX - size.width)
        let below = target.minY - size.height - 6
        let y = below >= safe.minY ? below : min(target.maxY + 6, safe.maxY - size.height)
        return CGPoint(x: max(x, safe.minX).rounded(), y: max(y, safe.minY).rounded())
    }
}

/// One non-interactive child window keeps hints clear of scroll view and title bar clipping.
@MainActor private final class ActionHintPresenter: NSObject {
    static let shared = ActionHintPresenter()
    private weak var target: HintAnchor?
    private var pending: Task<Void, Never>?
    private var monitor: Any?
    private var panel: NSPanel?
    private var lastShown: ContinuousClock.Instant?

    func enter(_ view: HintAnchor) {
        guard let owner = view.window, NSEvent.pressedMouseButtons == 0 else { return }
        dismiss()
        target = view
        for name in [NSWindow.didResignKeyNotification, NSWindow.didMoveNotification,
                     NSWindow.didResizeNotification, NSWindow.willCloseNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(dismiss), name: name, object: owner)
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown,
                                                             .keyDown, .scrollWheel]) { [weak self] event in
            self?.dismiss()
            return event
        }
        let switching = lastShown.map { $0.duration(to: .now) < .milliseconds(200) } ?? false
        pending = Task { [weak view] in
            do { try await Task.sleep(for: .milliseconds(switching ? 100 : 400)) }
            catch { return }
            guard let view, target === view else { return }
            pending = nil
            guard owner.isVisible, owner.isKeyWindow, !view.isHiddenOrHasHiddenAncestor,
                  view.visibleRect.contains(view.convert(owner.mouseLocationOutsideOfEventStream, from: nil)) else {
                dismiss()
                return
            }
            let rect = owner.convertToScreen(view.convert(view.visibleRect, to: nil))
            show(view.text, near: rect, in: owner)
        }
    }

    func leave(_ view: HintAnchor) {
        if target === view { dismiss() }
    }

    @objc private func dismiss() {
        pending?.cancel()
        pending = nil
        target = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        NotificationCenter.default.removeObserver(self)
        if let panel {
            lastShown = .now
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
            self.panel = nil
        }
    }

    private func show(_ text: String, near rect: CGRect, in owner: NSWindow) {
        let content = NSHostingController(rootView:
            Text(verbatim: text)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(3)
                .foregroundStyle(.white)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color(red: 0.1, green: 0.14, blue: 0.22), in: RoundedRectangle(cornerRadius: 7))
                .accessibilityHidden(true)
        )
        let size = content.sizeThatFits(in: CGSize(width: 310, height: 86))
        let origin = HintPlacement.origin(for: size, near: rect, within: owner.screen?.visibleFrame ?? owner.frame)
        let bubble = NSPanel(contentRect: NSRect(origin: origin, size: size),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        bubble.isReleasedWhenClosed = false
        bubble.isOpaque = false
        bubble.backgroundColor = .clear
        bubble.ignoresMouseEvents = true
        bubble.animationBehavior = .none
        bubble.contentViewController = content
        bubble.setFrame(NSRect(origin: origin, size: size), display: true)
        owner.addChildWindow(bubble, ordered: .above)
        panel = bubble
    }
}
