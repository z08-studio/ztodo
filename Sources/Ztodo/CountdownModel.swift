import Foundation
import Observation
import ZtodoCore

struct TimerPreferences: Codable, Equatable {
    var startOnEntry = true
    var remember = true
    var showMenuBar = false
    var showDock = false
    var preventSleep = false
    var sound = "Glass"
    var volume = 0.7
    var loop = false
    var notify = false
    var bounce = true
}

@MainActor @Observable
final class CountdownModel {
    static let linkLimitMessage = "Link up to \(Countdown.linkLimit) items. Unlink one to add another."
    private(set) var clock: Countdown
    private(set) var seconds: Int
    private(set) var durations: TimerDurations {
        didSet { defaults.set(durations.recent, forKey: Self.historyKey) }
    }
    var preferences: TimerPreferences {
        didSet {
            defaults.set(try? JSONEncoder().encode(preferences), forKey: "timerPreferences")
            save()
            onChange()
        }
    }
    var notificationError: String?
    var label: String { Countdown.display(seconds) }
    var running: Bool { clock.deadline != nil }
    var finished: Bool { clock.phase == .finished }
    var active: Bool { clock.phase != .ready }
    var remainingFraction: Double { min(1, Double(seconds) / Double(max(1, clock.sessionDuration))) }
    private static let fiveMinutes = 5 * 60
    var canAddFiveMinutes: Bool { seconds <= Countdown.limit - Self.fiveMinutes }

    func addFiveMinutes(at now: Date = Date()) {
        guard clock.extend(by: Self.fiveMinutes, at: now, start: true) else { return }
        didApplyTime(at: now)
    }

    var playLabel: String {
        switch clock.phase {
        case .ready: "Start"
        case .running: "Pause"
        case .paused: "Resume"
        case .finished: "Restart"
        }
    }

    private static let historyKey = "timerDurationHistory"
    private let defaults: UserDefaults
    @ObservationIgnored private var replayAfterReset = false
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored var onTick: () -> Void = {}
    @ObservationIgnored var onFinish: () -> Void = {}

    init(defaults: UserDefaults = .standard, now: Date = Date()) {
        self.defaults = defaults
        let decoder = JSONDecoder()
        let settings = defaults.data(forKey: "timerPreferences").flatMap { try? decoder.decode(TimerPreferences.self, from: $0) }
        preferences = settings ?? TimerPreferences()
        var restored = defaults.data(forKey: "countdown").flatMap { try? decoder.decode(Countdown.self, from: $0) } ?? Countdown()
        // A deadline passed while the app was quit. Show it without sounding a stale alarm.
        if restored.finishIfDue(at: now) {
            defaults.set(try? JSONEncoder().encode(restored), forKey: "countdown")
        }
        clock = restored
        seconds = restored.seconds(at: now)
        // Older builds kept just the last countdown. Use a non-default whole
        // minute value once if available, without synthesizing earlier usage.
        let previous = defaults.array(forKey: Self.historyKey) as? [Int]
        let seed = restored.selectedInterval.flatMap { $0 == Countdown().duration ? nil : [$0] } ?? []
        durations = TimerDurations(recent: previous ?? seed)
        if previous == nil && !seed.isEmpty { defaults.set(durations.recent, forKey: Self.historyKey) }
    }

    // The main actor may handle an action before the first tick after wake.
    func canLink(_ target: CountdownLink, at now: Date = Date()) -> Bool {
        clock.canLink(target) || (clock.deadline.map { $0 <= now } ?? false)
    }

    func link(_ target: CountdownLink, at now: Date = Date()) {
        clock.finishIfDue(at: now)
        let preparingNextRun = finished
        guard clock.addLink(target) else { return }
        if preparingNextRun {
            replayAfterReset = true
            changed(at: now)
        } else {
            save()
        }
    }

    func unlink(_ target: CountdownLink) {
        if clock.removeLinks(where: { $0 == target }) { save() }
    }

    func reconcileLinks(in planner: Planner) {
        // A task completed or removed while the alert is showing must not
        // reappear if the user adds time.
        let links = clock.sessionLinks
        guard !links.isEmpty else { return }
        let entries = links.compactMap { planner.entry(for: $0) }
        let open = entries.compactMap { $0.isOpen ? $0.id : nil }
        guard open.count != links.count else { return }

        // Only completing the last linked item stops the session. Deleting or
        // manually unlinking an item can leave a standalone countdown running.
        if open.isEmpty && !entries.isEmpty {
            reset()
            return
        }
        clock.removeLinks { !open.contains($0) }
        save()
    }

    func canStartCountdown(to link: CountdownLink) -> Bool {
        // Only a prepared session carries its other selections into the new timer.
        active || clock.canLink(link)
    }

    func start(until target: Date, linkedTo link: CountdownLink, at now: Date = Date()) -> Bool {
        guard canStartCountdown(to: link), clock.set(until: target, at: now, start: true) else { return false }
        clock.addLink(link)
        changed(at: now)
        return true
    }

    func submit(_ command: String, at now: Date = Date(), start: Bool? = nil) -> Bool {
        guard clock.set(command, at: now, start: start ?? preferences.startOnEntry) else { return false }
        didApplyTime(at: now)
        return true
    }

    func chooseDuration(_ seconds: Int, at now: Date = Date()) {
        guard clock.set(seconds: seconds, at: now, start: preferences.startOnEntry) else { return }
        didApplyTime(at: now)
    }

    private func didApplyTime(at now: Date) {
        replayAfterReset = false
        if let seconds = clock.selectedInterval { durations.record(seconds) }
        changed(at: now)
    }

    func forgetDuration(_ seconds: Int) {
        durations.forget(seconds)
    }

    func toggle(at now: Date = Date()) {
        // Play immediately after setting a time is the same choice. Count a
        // new run after a finish or reset, but never a pause or resume.
        let replay = finished || (clock.phase == .ready && replayAfterReset)
        replayAfterReset = false
        clock.toggle(at: now)
        if replay, let seconds = clock.selectedInterval { durations.record(seconds) }
        changed(at: now)
        if finished { onFinish() }
    }

    func reset() {
        if active { replayAfterReset = true }
        clock.reset()
        changed(at: Date())
    }

    private func save() {
        if preferences.remember {
            defaults.set(try? JSONEncoder().encode(clock), forKey: "countdown")
        } else {
            defaults.removeObject(forKey: "countdown")
        }
    }

    private func changed(at now: Date) {
        save()
        seconds = clock.seconds(at: now)
        onChange()
        scheduleTick()
    }

    func synchronize(at now: Date = Date()) {
        // Only publish a clock change to linked rows when the session actually ends.
        var updated = clock
        if updated.finishIfDue(at: now) {
            clock = updated
            changed(at: now)
            onFinish()
        } else {
            seconds = clock.seconds(at: now)
            onTick()
            scheduleTick()
        }
    }

    private func scheduleTick() {
        ticker?.cancel()
        guard let deadline = clock.deadline else { return }
        let next = deadline.addingTimeInterval(-Double(max(0, seconds - 1)))
        let delay = max(0.01, next.timeIntervalSinceNow)
        ticker = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            self?.synchronize()
        }
    }
}
