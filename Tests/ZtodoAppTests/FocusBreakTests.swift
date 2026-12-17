import Foundation
import Observation
import Testing
import ZtodoCore
@testable import Ztodo

@MainActor
struct FocusBreakTests {
    private let fixture: WorkspaceFixture
    private let now = Date()

    init() throws {
        fixture = try WorkspaceFixture()
    }

    @Test func aBreakFreezesFocusAndItsLinksUntilManualResume() {
        let timer = fixture.makeTimer(at: now)
        let links = (0..<6).map { _ in PlanID(taskID: UUID()) }
        for link in links { timer.link(link, at: now) }
        #expect(!timer.autoSwitch && timer.current.mode == .focus)
        #expect(timer.rest.label == "10:00")
        #expect(TimerDurations.breakPresets == [300, 600, 900, 1200])
        #expect(timer.submit("30", at: now))
        let start = now.addingTimeInterval(72.25)
        timer.chooseDuration(600, for: .break, at: start)
        #expect(timer.current.mode == .break && timer.current.running)
        #expect(timer.clock.phase == .paused(remaining: 1727.75))
        #expect(timer.clock.links == links && timer.rest.clock.links.isEmpty)
        #expect(links.allSatisfy { timer.linkStatus(for: $0) == .paused })
        let row = TimerLinkLabel(timer: timer, status: .paused)
        #expect(row.readout == "28:48")
        let progress = timer.remainingFraction
        var alerts = 0
        timer.onFinish = { alerts += 1 }
        timer.synchronize(at: start.addingTimeInterval(240))
        #expect(timer.rest.label == "06:00")
        #expect(row.readout == "28:48" && timer.remainingFraction == progress)
        timer.synchronize(at: start.addingTimeInterval(600))
        timer.synchronize(at: start.addingTimeInterval(620))
        #expect(alerts == 1 && timer.current.finished && timer.rest.finished)
        #expect(timer.needsReplacementConfirmation)
        #expect(timer.clock.phase == .paused(remaining: 1727.75))
        timer.toggle(at: start.addingTimeInterval(630))
        #expect(timer.clock.deadline == now.addingTimeInterval(2430))
        #expect(timer.clock.links == links && !timer.rest.active)
        #expect(timer.durations.recent == [1800])
    }

    @Test func breakControlsPauseExtendAndEndWithoutReplacingFocus() {
        let timer = fixture.makeTimer(at: now)
        timer.toggle(at: now)
        let start = now.addingTimeInterval(30)
        #expect(timer.submit("12", for: .break, at: start))
        timer.toggle(.break, at: start.addingTimeInterval(20))
        #expect(timer.current.mode == .break && !timer.current.running)
        #expect(timer.rest.seconds == 700 && timer.focus.seconds == 1770)
        #expect(timer.submit("+2", for: .break, at: start.addingTimeInterval(21)))
        #expect(timer.rest.clock.phase == .paused(remaining: 820))
        timer.toggle(.break, at: start.addingTimeInterval(30))
        timer.addFiveMinutes(to: .break, at: start.addingTimeInterval(40))
        #expect(timer.rest.seconds == 1110)
        #expect(timer.rest.clock.duration == 720)
        #expect(!timer.focus.running)
        timer.reset(.break, at: start.addingTimeInterval(45))
        #expect(!timer.rest.active && timer.rest.seconds == 720)
        #expect(timer.current.mode == .focus && timer.focus.seconds == 1770)
        timer.toggle(.break, at: start.addingTimeInterval(60))
        timer.toggle(at: start.addingTimeInterval(70))
        #expect(!timer.rest.active && timer.focus.running && timer.focus.seconds == 1770)
        #expect(timer.durations.recent.isEmpty)
    }

    @Test func selectingALengthWithoutStartingOrEnteringInvalidTimeKeepsTheOtherClockRunning() {
        let timer = fixture.makeTimer(at: now)
        timer.preferences.startOnEntry = false
        timer.toggle(at: now)
        let original = timer.clock
        timer.chooseDuration(900, for: .break, at: now)
        #expect(timer.rest.seconds == 900 && timer.clock == original && timer.focus.running)
        timer.chooseDuration(Countdown.limit + 1, for: .break, at: now)
        #expect(!timer.submit("0", for: .break, at: now))
        #expect(!timer.submit("7.5", for: .break, at: now))
        #expect(timer.rest.seconds == 900 && timer.clock == original)
        timer.toggle(.break, at: now)
        let rest = timer.rest.clock
        #expect(timer.submit("45", at: now))
        #expect(!timer.focus.active && timer.rest.clock == rest && timer.rest.running)
        #expect(!timer.submit("-1", at: now))
        #expect(timer.rest.clock == rest && timer.current.mode == .break)
        timer.toggle(at: now)
        #expect(timer.focus.running && !timer.rest.active && timer.focus.seconds == 2700)
    }

    @Test func aNewFocusShortcutOrStepDeadlineEndsTheBreakOnlyOnSuccess() {
        let timer = fixture.makeTimer(at: now)
        let step = PlanID(taskID: UUID(), stepID: UUID())
        timer.toggle(.break, at: now)
        #expect(!timer.start(until: now, linkedTo: step, at: now))
        #expect(timer.rest.running)
        let end = now.addingTimeInterval(42)
        #expect(timer.start(until: end, linkedTo: step, at: now))
        #expect(timer.focus.running && timer.clock.links == [step] && !timer.rest.active)
        timer.toggle(.break, at: now.addingTimeInterval(3))
        #expect(timer.linkStatus(for: step) == .paused)
        timer.chooseDuration(600, at: now.addingTimeInterval(4))
        #expect(timer.focus.running && timer.clock.links.isEmpty && !timer.rest.active)
        #expect(timer.durations.recent == [600])
    }

    @Test func completingLinkedItemsDuringBreakOnlyResetsFocus() {
        let workspace = fixture.launch()
        let timer = workspace.timer
        let first = Todo("Read")
        let last = Todo("Review")
        workspace.planner.items = [first, last]
        workspace.linkTimer(to: PlanID(taskID: first.id))
        workspace.linkTimer(to: PlanID(taskID: last.id))
        timer.toggle(at: now)
        timer.toggle(.break, at: now.addingTimeInterval(3))
        let rest = timer.rest.clock
        workspace.toggle(first)
        #expect(timer.clock.links == [PlanID(taskID: last.id)])
        workspace.toggle(last)
        #expect(!timer.focus.active && timer.clock.links.isEmpty)
        #expect(timer.rest.clock == rest && timer.rest.running)
        #expect(workspace.flush())
    }

    @Test func automaticCyclesUseChosenDurationsAndKeepOnlyUnfinishedWork() {
        let timer = fixture.makeTimer(at: now)
        timer.autoSwitch = true
        var alerts = 0
        timer.onFinish = { alerts += 1 }
        #expect(timer.submit("7", for: .break, at: now, start: false))
        let id = PlanID(taskID: UUID())
        timer.link(id, at: now)
        #expect(timer.submit("1", at: now))
        let focusEnd = now.addingTimeInterval(60)
        timer.synchronize(at: focusEnd)
        timer.synchronize(at: focusEnd)
        #expect(alerts == 1)
        #expect(!timer.focus.active && timer.linkStatus(for: id) == .linked)
        #expect(timer.current.mode == .break && timer.rest.seconds == 420)
        #expect(timer.rest.clock.links.isEmpty)
        let breakEnd = focusEnd.addingTimeInterval(420)
        timer.synchronize(at: breakEnd)
        #expect(alerts == 2 && timer.focus.running && !timer.rest.active)
        #expect(timer.clock.deadline == breakEnd.addingTimeInterval(60))
        #expect(timer.linkStatus(for: id) == .running)
        #expect(timer.durations.recent == [60, 60])
        timer.autoSwitch = false
        timer.synchronize(at: breakEnd.addingTimeInterval(60))
        #expect(alerts == 3 && timer.focus.finished && !timer.rest.active)
    }

    @Test func linkingAfterTheDeadlineBeforeTheNextTickStillStartsOneAutomaticBreak() {
        let timer = fixture.makeTimer(at: now)
        timer.autoSwitch = true
        let task = PlanID(taskID: UUID())
        let step = PlanID(taskID: UUID(), stepID: UUID())
        timer.link(task, at: now)
        #expect(timer.submit("1", at: now))
        var alerts = 0
        timer.onFinish = { alerts += 1 }

        // The main actor can process a click before the first timer tick after wake.
        let wake = now.addingTimeInterval(65)
        timer.link(step, at: wake)
        timer.synchronize(at: wake.addingTimeInterval(1))
        #expect(alerts == 1 && timer.rest.running)
        #expect(timer.rest.seconds == 599)
        #expect(timer.clock.links == [task, step])
        #expect(!timer.focus.active)
        timer.synchronize(at: wake.addingTimeInterval(600))
        #expect(alerts == 2 && timer.focus.running)
        #expect(timer.clock.links == [task, step])
    }

    @Test func enablingAutomaticSwitchingUpdatesAnActiveRepeatingAlertWithoutRestarting() {
        let timer = fixture.makeTimer(at: now)
        timer.preferences.loop = true
        timer.toggle(.break, at: now)
        timer.synchronize(at: now.addingTimeInterval(600))
        #expect(timer.rest.finished && timer.shouldRepeatAlert)

        var updates = 0
        timer.onChange = { updates += 1 }
        timer.autoSwitch = true
        #expect(updates == 1)
        #expect(!timer.shouldRepeatAlert)
        #expect(timer.rest.finished && !timer.focus.active)
        timer.autoSwitch = false
        #expect(timer.shouldRepeatAlert)
    }

    @Test func automaticEndOfAMidSessionBreakResumesTheExactRemainderAfterRelaunch() {
        let first = fixture.makeTimer(at: now)
        first.autoSwitch = true
        let id = PlanID(taskID: UUID())
        first.link(id, at: now)
        #expect(first.submit("25", at: now))
        first.toggle(.break, at: now.addingTimeInterval(10))
        let restored = fixture.makeTimer(at: now.addingTimeInterval(20))
        #expect(restored.autoSwitch && restored.rest.running)
        #expect(restored.rest.seconds == 590 && restored.seconds == 1490)
        #expect(restored.clock.links == [id])
        let end = now.addingTimeInterval(610)
        restored.synchronize(at: end)
        #expect(restored.focus.running && !restored.rest.active)
        #expect(restored.clock.deadline == now.addingTimeInterval(2100))
        #expect(restored.durations.recent == [1500])
        let next = fixture.makeTimer(at: end)
        #expect(next.current.mode == .focus && next.clock == restored.clock)
        #expect(next.rest.seconds == 600)
    }

    @Test func aBreakExpiredWhileQuitDoesNotStartWorkOrReplayAnAlert() {
        let timer = fixture.makeTimer(at: now)
        timer.autoSwitch = true
        timer.toggle(at: now)
        timer.toggle(.break, at: now.addingTimeInterval(30))
        let later = now.addingTimeInterval(7200)
        let restored = fixture.makeTimer(at: later)
        restored.onFinish = { Issue.record("Expired while quit") }
        restored.synchronize(at: later)
        #expect(restored.rest.finished && restored.focus.clock.phase == .paused(remaining: 1770))
        restored.preferences.remember = false
        #expect(fixture.defaults.data(forKey: "countdown") == nil)
        #expect(fixture.defaults.data(forKey: "breakCountdown") == nil)
        let fresh = fixture.makeTimer(at: later)
        #expect(!fresh.rest.active && !fresh.focus.active && fresh.autoSwitch)
    }

    @Test func manualFocusExpiryPromptsWithoutStartingABreakOrDroppingUnfinishedWorkOnSwitch() {
        let timer = fixture.makeTimer(at: now)
        let id = PlanID(taskID: UUID())
        timer.link(id, at: now)
        #expect(timer.submit("1", at: now))
        let end = now.addingTimeInterval(60)
        timer.synchronize(at: end)
        #expect(timer.focus.finished && !timer.rest.active && timer.clock.links.isEmpty)
        #expect(!timer.needsReplacementConfirmation)
        timer.toggle(.break, at: end)
        #expect(timer.rest.running && !timer.focus.active && timer.clock.links == [id])
        timer.toggle(at: end.addingTimeInterval(30))
        #expect(!timer.rest.active && timer.focus.seconds == 60 && timer.focus.running)
    }

    @Test func breakTicksDoNotInvalidateFocusRows() {
        let timer = fixture.makeTimer(at: now)
        let id = PlanID(taskID: UUID())
        timer.link(id, at: now)
        timer.toggle(at: now)
        timer.toggle(.break, at: now.addingTimeInterval(1))
        withObservationTracking {
            _ = timer.linkStatus(for: id)
            _ = timer.focus.seconds
        } onChange: {
            Issue.record("A break tick invalidated a paused Focus row")
        }
        timer.synchronize(at: now.addingTimeInterval(2))
        #expect(timer.rest.seconds == 599)
    }
}
