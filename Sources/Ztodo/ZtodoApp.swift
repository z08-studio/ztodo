import AppKit
import SwiftUI
import ZtodoCore

@main @MainActor
struct ZtodoApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let workspace = Workspace()
    private var main: NSWindow!
    private var settings: NSWindow?
    private var resetAfterFullScreen = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = workspace.appearance.native
        workspace.updateLevel = { [weak self] in self?.updateLevel() }
        workspace.resetWindow = { [weak self] in self?.resetWindow() }
        workspace.showSettings = { [weak self] page in self?.showSettings(page) }
        buildMenu()

        let display = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let screen = display?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = WindowLayout.defaultSize(visible: screen.size)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        main = window
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.title = "Ztodo"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = Ink.window
        window.collectionBehavior = .fullScreenPrimary
        let toolbar = NSToolbar(identifier: "Ztodo.Main")
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbarStyle = .unifiedCompact
        window.toolbar = toolbar
        let host = NSHostingView(rootView: WorkspaceView(workspace: workspace))
        host.sizingOptions = []
        window.contentView = host
        window.contentMinSize = WindowLayout.minimum
        addAccessory(BrandTitle(), side: .left, width: 125)
        addAccessory(TitleControls(workspace: workspace), side: .right, width: 94)
        window.setContentSize(size)
        center(in: screen)
        window.setFrameAutosaveName("ZtodoMain")
        window.delegate = self
        updateLevel()
        showMain()
    }

    private func addAccessory<Content: View>(_ content: Content, side: NSLayoutConstraint.Attribute, width: CGFloat) {
        let accessory = NSTitlebarAccessoryViewController()
        accessory.layoutAttribute = side
        let host = NSHostingView(rootView: content)
        host.frame = NSRect(x: 0, y: 0, width: width, height: 32)
        accessory.view = host
        main.addTitlebarAccessoryViewController(accessory)
    }

    @objc private func showMain() {
        if main.isMiniaturized { main.deminiaturize(nil) }
        NSApp.activate()
        main.makeKeyAndOrderFront(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if main.attachedSheet == nil { showMain() }
        return true
    }

    @objc private func resetWindow() {
        if main.styleMask.contains(.fullScreen) {
            resetAfterFullScreen = true
            main.toggleFullScreen(nil)
            return
        }
        guard let screen = (main.screen ?? NSScreen.main)?.visibleFrame else { return }
        main.setContentSize(WindowLayout.defaultSize(visible: screen.size))
        center(in: screen)
        main.saveFrame(usingName: "ZtodoMain")
    }

    private func center(in screen: NSRect) {
        main.setFrameOrigin(NSPoint(x: (screen.midX - main.frame.width / 2).rounded(),
                                    y: (screen.midY - main.frame.height / 2).rounded()))
    }

    private func updateLevel() {
        let pin = workspace.floats && !main.styleMask.contains(.fullScreen)
        let canFloat = !(settings?.isKeyWindow ?? false) || !NSApp.isActive
        main.level = pin && canFloat ? .floating : .normal
        if pin { main.collectionBehavior.insert(.canJoinAllApplications) }
        else { main.collectionBehavior.remove(.canJoinAllApplications) }
    }

    func windowDidBecomeKey(_ notification: Notification) { updateLevel() }
    func windowWillEnterFullScreen(_ notification: Notification) { main.level = .normal }
    func windowDidExitFullScreen(_ notification: Notification) {
        updateLevel()
        if resetAfterFullScreen {
            resetAfterFullScreen = false
            resetWindow()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard main != nil else { return }
        updateLevel()
        workspace.refreshDay()
        workspace.calendars.refresh(for: workspace.schedule.week)
    }

    func applicationDidResignActive(_ notification: Notification) {
        if main != nil { updateLevel() }
        workspace.flush()
    }

    func windowWillClose(_ notification: Notification) { workspace.flush() }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !workspace.flush() else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Changes could not be saved"
        alert.informativeText = workspace.saveError ?? "Check your disk and try again."
        alert.addButton(withTitle: "Keep Ztodo Open")
        alert.addButton(withTitle: "Quit Without Saving")
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    private func showSettings(_ page: SettingsPage) {
        workspace.settingsPage = page
        if settings == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 490, height: 420),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Ztodo Settings"
            window.isReleasedWhenClosed = false
            window.backgroundColor = Ink.window
            window.contentView = NSHostingView(rootView: SettingsView(workspace: workspace))
            window.delegate = self
            window.center()
            settings = window
        }
        main.level = .normal
        settings?.makeKeyAndOrderFront(nil)
    }

    @objc private func preferences() { showSettings(.general) }
    @objc private func newTask() { showMain(); workspace.newTask() }
    @objc private func newList() { showMain(); workspace.sheet = .list(nil) }
    @objc private func find() { showMain(); workspace.isSearching.toggle(); workspace.query = "" }
    @objc private func pin() { workspace.floats.toggle() }
    @objc private func navigate(_ sender: NSMenuItem) {
        showMain()
        workspace.select([.today, .week, .tasks][sender.tag])
    }

    private func buildMenu() {
        let bar = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let root = NSMenuItem()
            bar.addItem(root)
            let result = NSMenu(title: title)
            root.submenu = result
            return result
        }
        @discardableResult
        func command(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String,
                     _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            if responds(to: action) { item.target = self }
            return item
        }
        let app = menu("Ztodo")
        command(app, "About Ztodo", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "")
        app.addItem(.separator())
        command(app, "Settings…", #selector(preferences), ",")
        app.addItem(.separator())
        command(app, "Hide Ztodo", #selector(NSApplication.hide(_:)), "h")
        command(app, "Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
        command(app, "Show All", #selector(NSApplication.unhideAllApplications(_:)), "")
        app.addItem(.separator())
        command(app, "Quit Ztodo", #selector(NSApplication.terminate(_:)), "q")
        let file = menu("File")
        command(file, "New Task", #selector(newTask), "n")
        command(file, "New List…", #selector(newList), "n", [.command, .shift])
        file.addItem(.separator())
        command(file, "Close Window", #selector(NSWindow.performClose(_:)), "w")
        let edit = menu("Edit")
        command(edit, "Undo", Selector(("undo:")), "z")
        command(edit, "Redo", Selector(("redo:")), "z", [.shift, .command])
        edit.addItem(.separator())
        command(edit, "Cut", #selector(NSText.cut(_:)), "x")
        command(edit, "Copy", #selector(NSText.copy(_:)), "c")
        command(edit, "Paste", #selector(NSText.paste(_:)), "v")
        command(edit, "Select All", #selector(NSText.selectAll(_:)), "a")
        command(edit, "Find in List", #selector(find), "f")
        let view = menu("View")
        for (i, title) in ["Today", "This Week", "Tasks"].enumerated() {
            command(view, title, #selector(navigate(_:)), String(i + 1)).tag = i
        }
        let window = menu("Window")
        command(window, "Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
        command(window, "Zoom", #selector(NSWindow.performZoom(_:)), "")
        window.addItem(.separator())
        command(window, "Show Ztodo", #selector(showMain), "0")
        command(window, "Pin Window", #selector(pin), "p", [.option, .command])
        command(window, "Reset Window", #selector(resetWindow), "0", [.option, .command])
        NSApp.windowsMenu = window
        NSApp.mainMenu = bar
    }
}
