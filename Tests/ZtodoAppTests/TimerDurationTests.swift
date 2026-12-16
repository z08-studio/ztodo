import Foundation
import Testing
import ZtodoCore
@testable import Ztodo

struct TimerDurationTests {
    @Test func frequencyBeatsRecencyAndDefaultsFillOnlyUnusedSlots() {
        var history = TimerDurations()
        #expect(history.quick == [300, 900, 1500, 2700])
        #expect(history.suggested.isEmpty)
        for minutes in [10, 40, 10, 40, 10, 15, 40, 35] { history.record(minutes * 60) }
        #expect(history.quick == [2400, 600, 2100, 900])
        #expect(history.suggested == history.quick)
        #expect(history.otherPresets == [300, 1500, 1800, 2700, 3600])
        history.forget(2400)
        history.forget(2100)
        #expect(history.quick == [600, 900, 300, 1500])
        #expect(history.suggested == [600, 900])
    }

    @Test func recentWindowAdaptsToNewRoutinesAndRejectsCorruptValues() {
        var history = TimerDurations(recent: [0, -1, Countdown.limit + 1, 1200])
        #expect(history.suggested == [1200])
        for _ in 0..<TimerDurations.capacity { history.record(1200) }
        for seconds in 1...TimerDurations.capacity { history.record(seconds) }
        #expect(history.recent.count == TimerDurations.capacity)
        #expect(history.suggested == [50, 49, 48, 47, 46, 45])
        #expect(history.quick == [50, 49, 48, 47])
        #expect(!history.recent.contains(1200))
    }

    @Test @MainActor func enteringAnIntervalAppliesItOnceAndKeepsThePreviousTimerOnError() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let timer = CountdownModel(defaults: defaults)
        let now = Date()
        #expect(timer.submit("38 mins", at: now))
        #expect(timer.clock.phase == .running(until: now.addingTimeInterval(2280)))
        #expect(timer.durations.recent == [2280])

        let running = timer.clock
        for invalid in ["", "0mins", "1h", "38", "-5mins", "25m", "3pm", "2m 30s", "abc"] {
            #expect(!timer.submit(invalid, at: now))
            #expect(timer.clock == running)
        }
        #expect(timer.durations.recent == [2280])
        #expect(timer.submit("50 mins", at: now))
        #expect(timer.clock.phase == .running(until: now.addingTimeInterval(3000)))
        #expect(timer.durations.recent == [3000, 2280])
        timer.reset()
    }

    @Test func shortcutLabelsPreserveSeconds() {
        #expect(TimerDurations.label(9) == "00:09")
        #expect(TimerDurations.label(150) == "02:30")
        #expect(TimerDurations.label(4800) == "80 mins")
        #expect(TimerDurations.label(Countdown.limit) == "99:59:59")
    }

    @Test @MainActor func sameIntervalAcrossEntryPointsSurvivesRelaunchAndCanBeForgotten() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let timer = CountdownModel(defaults: defaults)
        timer.preferences.startOnEntry = false
        #expect(timer.submit("90 mins"))
        #expect(timer.submit("90mins"))
        timer.chooseDuration(5400)
        #expect(timer.submit("40 mins"))
        #expect(timer.clock.phase == .ready)
        #expect(timer.durations.recent == [2400, 5400, 5400, 5400])
        timer.preferences.remember = false
        let restored = CountdownModel(defaults: defaults)
        #expect(restored.durations.suggested == [5400, 2400])
        #expect(restored.seconds == 1800)
        restored.preferences.startOnEntry = true
        let link = PlanID(taskID: UUID())
        restored.link(link)
        restored.chooseDuration(150)
        let running = restored.clock
        #expect(restored.running && restored.seconds == 150)
        #expect(restored.clock.links == [link])
        restored.forgetDuration(5400)
        restored.chooseDuration(0)
        restored.chooseDuration(Countdown.limit + 1)
        #expect(restored.clock == running)
        #expect(CountdownModel(defaults: defaults).durations.suggested == [150, 2400])
        restored.reset()
    }

    @Test @MainActor func onlyNewRunsCountAfterSettingTheDuration() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let timer = CountdownModel(defaults: defaults)
        let now = Date()
        #expect(timer.submit("2 mins", at: now, start: false))
        timer.toggle(at: now)
        timer.toggle(at: now.addingTimeInterval(1))
        timer.toggle(at: now.addingTimeInterval(2))
        #expect(timer.submit("  +1mins", at: now.addingTimeInterval(3)))
        #expect(!timer.submit("-30s", at: now.addingTimeInterval(4)))
        #expect(timer.durations.recent == [120])
        timer.reset()
        timer.toggle(at: now)
        timer.synchronize(at: now.addingTimeInterval(151))
        timer.toggle(at: now.addingTimeInterval(152))
        #expect(timer.durations.recent == [120, 120, 120])
        timer.synchronize(at: now.addingTimeInterval(303))
        timer.addFiveMinutes()
        #expect(timer.durations.recent == [120, 120, 120])
        timer.reset()
    }

    @Test @MainActor func invalidInputStepDeadlinesAndAdjustmentsNeverBecomePresets() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let timer = CountdownModel(defaults: defaults)
        let now = Date()
        #expect(!timer.submit("invalid"))
        #expect(timer.submit("+5mins"))
        #expect(!timer.submit("3pm", start: false))
        #expect(timer.start(until: now.addingTimeInterval(1200), linkedTo: PlanID(taskID: UUID()), at: now))
        timer.synchronize(at: now.addingTimeInterval(1200))
        let restored = CountdownModel(defaults: defaults)
        restored.toggle()
        restored.reset()
        #expect(restored.durations.recent.isEmpty)
    }

    @Test @MainActor func preHistoryCountdownSeedsJustOneSuggestion() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        struct Legacy: Encodable {
            let duration: Int
            let phase = Countdown.Phase.ready
        }
        defaults.set(try JSONEncoder().encode(Legacy(duration: 631)), forKey: "countdown")
        #expect(CountdownModel(defaults: defaults).durations.recent.isEmpty)
        defaults.set(try JSONEncoder().encode(Legacy(duration: 600)), forKey: "countdown")
        #expect(CountdownModel(defaults: defaults).durations.recent == [600])
        let restored = CountdownModel(defaults: defaults)
        #expect(restored.durations.recent == [600])
        #expect(restored.seconds == 600)
        restored.forgetDuration(600)
        #expect(CountdownModel(defaults: defaults).durations.recent.isEmpty)
    }
}
