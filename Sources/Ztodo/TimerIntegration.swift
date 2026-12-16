import AppKit
import UserNotifications

/// System indicators and alerts follow the same countdown even when Today isn't visible.
@MainActor
final class TimerIntegration: NSObject, UNUserNotificationCenterDelegate {
    private let workspace: Workspace
    private var model: CountdownModel { workspace.timer }
    private var status: NSStatusItem?
    private var sound: NSSound?
    private var activity: NSObjectProtocol?
    private var notificationTask: Task<Void, Never>?
    private let notificationID = "studio.z08.ztodo.timer"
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
        if !model.finished || prefs.sound.isEmpty || sound?.name != prefs.sound {
            sound?.stop()
            sound = nil
        }
        sound?.volume = Float(prefs.volume)
        sound?.loops = prefs.loop
        if model.running && prefs.preventSleep {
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
        if model.active && model.preferences.showMenuBar {
            if status == nil {
                status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                status?.button?.target = self
                status?.button?.action = #selector(revealCountdown)
                status?.button?.toolTip = "Show timer in Today"
                status?.button?.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            }
            status?.button?.title = model.label
        } else if let status {
            NSStatusBar.system.removeStatusItem(status)
            self.status = nil
        }
        let badge = model.active && model.preferences.showDock ? model.label : nil
        if NSApp.dockTile.badgeLabel != badge { NSApp.dockTile.badgeLabel = badge }
    }

    private func finish() {
        let prefs = model.preferences
        if !prefs.sound.isEmpty {
            sound = NSSound(named: NSSound.Name(prefs.sound))
            sound?.volume = Float(prefs.volume)
            sound?.loops = prefs.loop
            sound?.play()
        }
        if prefs.bounce && !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
    }

    func terminate() {
        if !model.preferences.remember { cancelNotification() }
    }

    private func cancelNotification() {
        notificationTask?.cancel()
        notificationTask = nil
        scheduledDeadline = nil
        if Bundle.main.bundleURL.pathExtension == "app" {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [notificationID])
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
        if model.finished { return }
        let deadline = model.clock.deadline
        if scheduledDeadline == deadline && notificationTask != nil { return }
        cancelNotification()
        scheduledDeadline = deadline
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
                content.title = "Time’s up"
                content.body = "Your \(AppBrand.name) countdown has finished."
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
