import Foundation
import Testing
import ZtodoCore
@testable import Ztodo

@MainActor
struct TimerDurationTests {
    private let fixture: WorkspaceFixture

    init() throws {
        fixture = try WorkspaceFixture()
    }

    @Test func frequencyBeatsRecencyAndDefaultsFillOnlyUnusedSlots() {
        var history = TimerDurations()
        #expect(history.quick == [600, 1800, 2700, 3600])
        #expect(history.recentChoices.isEmpty)
        for minutes in [10, 40, 10, 40, 10, 15, 40, 35] { history.record(minutes * 60) }
        #expect(history.quick == [2400, 600, 2100, 900])
        #expect(history.recentChoices == [2100, 2400, 900, 600])
        history.forget(2400)
        history.forget(2100)
        #expect(history.quick == [600, 900, 1800, 2700])
        #expect(history.recentChoices == [900, 600])
    }

    @Test func recentWindowAdaptsToNewRoutinesAndRejectsCorruptValues() {
        var history = TimerDurations(recent: [0, -1, Countdown.limit + 1, 1200])
        #expect(history.recentChoices == [1200])
        for _ in 0..<TimerDurations.capacity { history.record(1200) }
        for seconds in 1...TimerDurations.capacity { history.record(seconds) }
        #expect(history.recent.count == TimerDurations.capacity)
        #expect(history.quick == [50, 49, 48, 47])
        #expect(history.recentChoices == Array((1...50).reversed()))
        #expect(!history.recent.contains(1200))
    }

    @Test func enteringAnIntervalAppliesItOnceAndKeepsThePreviousTimerOnError() {
        let timer = fixture.makeTimer()
        let now = Date()
        #expect(timer.submit("38", at: now))
        #expect(timer.clock.phase == .running(until: now.addingTimeInterval(2280)))
        #expect(timer.durations.recent == [2280])

        let running = timer.clock
        for invalid in ["", "0mins", "1h", "3.8", "-5mins", "25m", "3pm", "2m 30s", "abc"] {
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
        #expect(TimerDurations.label(4800) == "80m")
        #expect(TimerDurations.label(Countdown.limit) == "99:59:59")
    }

    @Test func sameIntervalAcrossEntryPointsSurvivesRelaunchAndCanBeForgotten() {
        let timer = fixture.makeTimer()
        timer.preferences.startOnEntry = false
        #expect(timer.submit("90 mins"))
        #expect(timer.submit("90mins"))
        timer.chooseDuration(5400)
        #expect(timer.submit("40 mins"))
        #expect(timer.clock.phase == .ready)
        #expect(timer.durations.recent == [2400, 5400, 5400, 5400])
        timer.preferences.remember = false
        let restored = fixture.makeTimer()
        #expect(restored.durations.quick == [5400, 2400, 600, 1800])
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
        let history = fixture.makeTimer().durations
        #expect(history.recentChoices == [150, 2400])
        #expect(history.quick == [150, 2400, 600, 1800])
        restored.reset()
    }

    @Test func onlyNewRunsCountAfterSettingTheDuration() {
        let timer = fixture.makeTimer()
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

    @Test func invalidInputStepDeadlinesAndAdjustmentsNeverBecomePresets() {
        let timer = fixture.makeTimer()
        let now = Date()
        #expect(!timer.submit("invalid"))
        #expect(timer.submit("+5mins"))
        #expect(!timer.submit("3pm", start: false))
        #expect(timer.start(until: now.addingTimeInterval(1200), linkedTo: PlanID(taskID: UUID()), at: now))
        timer.synchronize(at: now.addingTimeInterval(1200))
        let restored = fixture.makeTimer()
        restored.toggle()
        restored.reset()
        #expect(restored.durations.recent.isEmpty)
    }

    @Test func preHistoryCountdownSeedsJustOneSuggestion() throws {
        struct Legacy: Encodable {
            let duration: Int
            let phase = Countdown.Phase.ready
        }
        fixture.defaults.set(try JSONEncoder().encode(Legacy(duration: 631)), forKey: "countdown")
        #expect(fixture.makeTimer().durations.recent.isEmpty)
        fixture.defaults.set(try JSONEncoder().encode(Legacy(duration: 600)), forKey: "countdown")
        #expect(fixture.makeTimer().durations.recent == [600])
        let restored = fixture.makeTimer()
        #expect(restored.durations.recent == [600])
        #expect(restored.seconds == 600)
        restored.forgetDuration(600)
        #expect(fixture.makeTimer().durations.recent.isEmpty)
    }
}
