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

enum TimerMode: String {
    case focus = "Focus"
    case `break` = "Break"

    var next: Self { self == .focus ? .break : .focus }
    var storageKey: String { self == .focus ? "countdown" : "breakCountdown" }
}

/// Each readout observes its own seconds. Linked rows only observe the Focus clock.
@MainActor @Observable
final class TimerSession {
    let mode: TimerMode
    fileprivate(set) var clock: Countdown
    fileprivate(set) var seconds: Int

    fileprivate init(_ mode: TimerMode, defaults: UserDefaults, now: Date) {
        self.mode = mode
        var saved = defaults.data(forKey: mode.storageKey)
            .flatMap { try? JSONDecoder().decode(Countdown.self, from: $0) }
            ?? (mode == .focus ? Countdown() : Countdown(duration: 10 * 60))
        // An interval that expired while quit must not sound or start another one on launch.
        if saved.finishIfDue(at: now) {
            defaults.set(try? JSONEncoder().encode(saved), forKey: mode.storageKey)
        }
        clock = saved
        seconds = saved.seconds(at: now)
    }

    var label: String { Countdown.display(seconds) }
    var running: Bool { clock.deadline != nil }
    var finished: Bool { clock.phase == .finished }
    var active: Bool { clock.phase != .ready }
    var remainingFraction: Double { min(1, Double(seconds) / Double(max(1, clock.sessionDuration))) }
    static let fiveMinutes = 5 * 60
    var canAddFiveMinutes: Bool { seconds <= Countdown.limit - Self.fiveMinutes }
    var playLabel: String {
        switch clock.phase {
        case .ready: "Start"
        case .running: "Pause"
        case .paused: "Resume"
        case .finished: "Restart"
        }
    }
}

@MainActor @Observable
final class CountdownModel {
    let focus: TimerSession
    let rest: TimerSession
    var current: TimerSession { rest.active ? rest : focus }
    func session(_ mode: TimerMode) -> TimerSession { mode == .focus ? focus : rest }

    var needsReplacementConfirmation: Bool {
        (focus.active && !focus.finished) || (rest.active && !rest.finished)
    }

    // The existing task-facing countdown always measures Focus, even during a break.
    var clock: Countdown { focus.clock }
    var seconds: Int { focus.seconds }
    var label: String { focus.label }
    var running: Bool { focus.running }
    var finished: Bool { focus.finished }
    var active: Bool { focus.active }
    var remainingFraction: Double { focus.remainingFraction }
    var canAddFiveMinutes: Bool { focus.canAddFiveMinutes }

    private(set) var durations: TimerDurations {
        didSet { defaults.set(durations.recent, forKey: Self.historyKey) }
    }
    var autoSwitch: Bool {
        didSet {
            defaults.set(autoSwitch, forKey: "autoSwitchTimers")
            onChange()
        }
    }
    var shouldRepeatAlert: Bool { preferences.loop && !autoSwitch && current.finished }

    var preferences: TimerPreferences {
        didSet {
            defaults.set(try? JSONEncoder().encode(preferences), forKey: "timerPreferences")
            save()
            onChange()
        }
    }
    var notificationError: String?

    private static let historyKey = "timerDurationHistory"
    private let defaults: UserDefaults
    @ObservationIgnored private var replayAfterReset = false
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored var onTick: () -> Void = {}
    @ObservationIgnored var onFinish: () -> Void = {}

    init(defaults: UserDefaults = .standard, now: Date = Date()) {
        self.defaults = defaults
        autoSwitch = defaults.bool(forKey: "autoSwitchTimers")
        preferences = defaults.data(forKey: "timerPreferences")
            .flatMap { try? JSONDecoder().decode(TimerPreferences.self, from: $0) } ?? TimerPreferences()
        let focus = TimerSession(.focus, defaults: defaults, now: now)
        let rest = TimerSession(.break, defaults: defaults, now: now)
        self.focus = focus
        self.rest = rest
        // Older builds kept just the last countdown. Use a non-default whole
        // minute value once if available, without synthesizing earlier usage.
        let previous = defaults.array(forKey: Self.historyKey) as? [Int]
        let seed = focus.clock.selectedInterval.flatMap { $0 == Countdown().duration ? nil : [$0] } ?? []
        durations = TimerDurations(recent: previous ?? seed)
        if previous == nil && !seed.isEmpty { defaults.set(seed, forKey: Self.historyKey) }
        // If interrupted between two preference writes, never restore two active timers.
        if focus.running && rest.active {
            rest.clock.reset()
            changed(at: now)
        }
    }

    func link(_ target: CountdownLink, at now: Date = Date()) {
        // A click can precede the first tick after wake. Complete the automatic
        // handoff before adding to the next round's selection.
        if focus.clock.finishIfDue(at: now), autoSwitch {
            finish(.focus, at: now)
        }
        let preparingNextRun = finished
        guard focus.clock.addLink(target) else { return }
        if preparingNextRun {
            replayAfterReset = true
            changed(at: now)
        } else {
            save()
        }
    }

    func unlink(_ target: CountdownLink) {
        if focus.clock.removeLinks(where: { $0 == target }) { save() }
    }

    func reconcileLinks(in planner: Planner) {
        // A task completed or removed while the alert is showing must not
        // reappear if the user adds time.
        let links = clock.sessionLinks
        guard !links.isEmpty else { return }
        let entries = planner.entries(for: links)
        let open = Set(entries.lazy.filter(\.isOpen).map(\.id))
        guard open.count != links.count else { return }

        // Only completing the last linked item stops the session. Deleting or
        // manually unlinking an item can leave a standalone countdown running.
        if open.isEmpty && !entries.isEmpty {
            reset()
            return
        }
        focus.clock.removeLinks { !open.contains($0) }
        save()
    }

    func start(until target: Date, linkedTo link: CountdownLink, at now: Date = Date()) -> Bool {
        guard focus.clock.set(until: target, at: now, start: true) else { return false }
        focus.clock.addLink(link)
        didApplyTime(focus, at: now)
        return true
    }

    func submit(_ command: String, for mode: TimerMode = .focus, at now: Date = Date(), start: Bool? = nil) -> Bool {
        let target = session(mode)
        guard target.clock.set(command, at: now, start: start ?? preferences.startOnEntry) else { return false }
        didApplyTime(target, at: now)
        return true
    }

    func chooseDuration(_ seconds: Int, for mode: TimerMode = .focus, at now: Date = Date()) {
        let target = session(mode)
        guard target.clock.set(seconds: seconds, at: now, start: preferences.startOnEntry) else { return }
        didApplyTime(target, at: now)
    }

    func addFiveMinutes(to mode: TimerMode = .focus, at now: Date = Date()) {
        let target = session(mode)
        guard target.clock.extend(by: TimerSession.fiveMinutes, at: now, start: true) else { return }
        didApplyTime(target, at: now)
    }

    private func didApplyTime(_ target: TimerSession, at now: Date) {
        if target.mode == .focus {
            replayAfterReset = false
            if let seconds = clock.selectedInterval { durations.record(seconds) }
        }
        if target.running { switchTo(target.mode, at: now) }
        changed(at: now)
    }

    func forgetDuration(_ seconds: Int) {
        durations.forget(seconds)
    }

    func toggle(_ mode: TimerMode = .focus, at now: Date = Date()) {
        let target = session(mode)
        if target.running {
            target.clock.toggle(at: now)
            if target.finished {
                finish(mode, at: now)
                return
            }
        } else {
            begin(mode, at: now)
        }
        changed(at: now)
    }

    private func begin(_ mode: TimerMode, at now: Date) {
        let target = session(mode)
        let replay = target.finished || (!target.active && replayAfterReset)
        target.clock.toggle(at: now)
        if mode == .focus {
            replayAfterReset = false
            if replay, let seconds = clock.selectedInterval { durations.record(seconds) }
        }
        switchTo(mode, at: now)
    }

    /// All start paths, including shortcuts and step deadlines, enforce mutual exclusion.
    private func switchTo(_ mode: TimerMode, at now: Date) {
        switch mode {
        case .focus:
            if rest.active { rest.clock.reset() }
        case .break:
            if focus.running { focus.clock.toggle(at: now) }
            if focus.finished {
                focus.clock.reset(keepingLinks: true)
                replayAfterReset = true
            }
        }
    }

    func reset(_ mode: TimerMode = .focus, at now: Date = Date()) {
        if mode == .focus && focus.active { replayAfterReset = true }
        session(mode).clock.reset()
        changed(at: now)
    }

    private func save() {
        for target in [focus, rest] {
            if preferences.remember {
                defaults.set(try? JSONEncoder().encode(target.clock), forKey: target.mode.storageKey)
            } else {
                defaults.removeObject(forKey: target.mode.storageKey)
            }
        }
    }

    private func changed(at now: Date) {
        save()
        focus.seconds = focus.clock.seconds(at: now)
        rest.seconds = rest.clock.seconds(at: now)
        onChange()
        scheduleTick()
    }

    private func finish(_ mode: TimerMode, at now: Date) {
        if autoSwitch { begin(mode.next, at: now) }
        changed(at: now)
        onFinish()
    }

    func synchronize(at now: Date = Date()) {
        // Avoid publishing a phase or link change on ordinary ticks.
        let target = current
        var updated = target.clock
        if updated.finishIfDue(at: now) {
            target.clock = updated
            finish(target.mode, at: now)
        } else {
            target.seconds = target.clock.seconds(at: now)
            onTick()
            scheduleTick()
        }
    }

    private func scheduleTick() {
        ticker?.cancel()
        let target = current
        guard let deadline = target.clock.deadline else { return }
        let next = deadline.addingTimeInterval(-Double(max(0, target.seconds - 1)))
        let delay = max(0.01, next.timeIntervalSinceNow)
        ticker = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            self?.synchronize()
        }
    }
}
