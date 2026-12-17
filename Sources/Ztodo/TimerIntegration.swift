import AppKit
import UserNotifications

/// The system indicators follow the active timer, while task rows always show Focus.
@MainActor
final class TimerIntegration: NSObject, UNUserNotificationCenterDelegate {
    private let workspace: Workspace
    private var model: CountdownModel { workspace.timer }
    private var status: NSStatusItem?
    private var sound: NSSound?
    private var activity: NSObjectProtocol?
    private var notificationTask: Task<Void, Never>?
    private let focusID = "studio.z08.ztodo.timer"
    private let breakID = "studio.z08.ztodo.timer.break"
    private var scheduledMode: TimerMode?
    private var scheduledDeadline: Date?

    init(workspace: Workspace) {
        self.workspace = workspace
        super.init()
        model.onChange = { [weak self] in self?.update() }
        model.onTick = { [weak self] in self?.updateIndicators() }
        model.onFinish = { [weak self] in self?.finish() }
        if Bundle.main.bundleURL.pathExtension == "app" {
            UNUserNotificationCenter.current().delegate = self
        }
        model.synchronize()
        update()
    }

    @objc private func revealCountdown() {
        workspace.revealCountdown()
    }

    private func update() {
        updateIndicators()
        updateNotification()
        let prefs = model.preferences
        if !model.current.finished || prefs.sound.isEmpty || sound?.name != prefs.sound {
            sound?.stop()
            sound = nil
        }
        sound?.volume = Float(prefs.volume)
        sound?.loops = model.shouldRepeatAlert
        if model.current.running && prefs.preventSleep {
            if activity == nil {
                activity = ProcessInfo.processInfo.beginActivity(options: .idleSystemSleepDisabled,
                                                                 reason: "Running a \(AppBrand.name) countdown")
            }
        } else if let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
    }

    private func updateIndicators() {
        let timer = model.current
        if timer.active && model.preferences.showMenuBar {
            if status == nil {
                status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                status?.button?.target = self
                status?.button?.action = #selector(revealCountdown)
                status?.button?.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            }
            status?.button?.toolTip = "Show \(timer.mode.rawValue) in Today"
            status?.button?.title = "\(timer.mode.rawValue) \(timer.label)"
        } else if let status {
            NSStatusBar.system.removeStatusItem(status)
            self.status = nil
        }
        let badge = timer.active && model.preferences.showDock ? timer.label : nil
        if NSApp.dockTile.badgeLabel != badge { NSApp.dockTile.badgeLabel = badge }
    }

    private func finish() {
        let prefs = model.preferences
        if !prefs.sound.isEmpty {
            sound = NSSound(named: NSSound.Name(prefs.sound))
            sound?.volume = Float(prefs.volume)
            sound?.loops = model.shouldRepeatAlert
            sound?.play()
        }
        if prefs.bounce && !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
    }

    func terminate() {
        if !model.preferences.remember { cancelNotification() }
    }

    private func cancelNotification(keepingDue: Bool = false) {
        notificationTask?.cancel()
        notificationTask = nil
        // An automatic handoff must not withdraw the previous timer's banner as it fires.
        let keep = keepingDue && (scheduledDeadline ?? .distantFuture) <= Date() ? scheduledMode : nil
        scheduledDeadline = nil
        scheduledMode = nil
        if Bundle.main.bundleURL.pathExtension == "app" {
            let ids = keep == .focus ? [breakID] : keep == .break ? [focusID] : [focusID, breakID]
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        }
    }

    private func updateNotification() {
        guard model.preferences.notify else {
            if scheduledDeadline != nil || notificationTask != nil { cancelNotification() }
            model.notificationError = nil
            return
        }
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            model.notificationError = "Open \(AppBrand.name).app to enable notifications."
            return
        }
        // Don't cancel a notification at the moment it is due for delivery.
        let timer = model.current
        if timer.finished { return }
        let deadline = timer.clock.deadline
        let mode = timer.mode
        if scheduledDeadline == deadline && scheduledMode == mode && notificationTask != nil { return }
        cancelNotification(keepingDue: mode != scheduledMode)
        scheduledDeadline = deadline
        scheduledMode = mode
        let notificationID = mode == .focus ? focusID : breakID
        let center = UNUserNotificationCenter.current()
        notificationTask = Task { [weak self] in
            guard let self else { return }
            do {
                let granted = try await center.requestAuthorization(options: [.alert])
                try Task.checkCancellation()
                guard granted else {
                    model.notificationError = "Allow \(AppBrand.name) in System Settings → Notifications."
                    return
                }
                model.notificationError = nil
                guard let deadline, deadline.timeIntervalSinceNow > 0 else { return }
                let content = UNMutableNotificationContent()
                content.title = mode == .focus ? "Focus complete" : "Break complete"
                content.body = mode == .focus ? "Time for a break." : "Ready to focus again?"
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, deadline.timeIntervalSinceNow),
                                                                 repeats: false)
                try await center.add(UNNotificationRequest(identifier: notificationID, content: content, trigger: trigger))
            } catch {
                if !Task.isCancelled { model.notificationError = error.localizedDescription }
            }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                             willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                             didReceive response: UNNotificationResponse) async {
        await revealCountdown()
    }
}
