import Foundation
import Testing
@testable import ZtodoCore

struct CountdownTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func migratesSingleAndUnlinkedCountdownsWithoutResettingTheSession() throws {
        struct OldCountdown: Encodable {
            let duration = 600
            let adjustedDuration = 900
            let phase: Countdown.Phase
            let link: PlanID?
        }
        let step = PlanID(taskID: UUID(), stepID: UUID())
        let deadline = now.addingTimeInterval(332)
        for previous in [step, nil] {
            let old = OldCountdown(phase: .running(until: deadline), link: previous)
            let data = try JSONEncoder().encode(old)
            var timer = try JSONDecoder().decode(Countdown.self, from: data)
            #expect(timer.links == [previous].compactMap { $0 })
            #expect(timer.deadline == deadline)
            #expect(timer.sessionDuration == 900)
            let other = PlanID(taskID: UUID())
            timer.addLink(other)
            timer.addLink(other)
            #expect(timer.links == [previous, other].compactMap { $0 })
            let saved = try JSONEncoder().encode(timer)
            #expect(try JSONDecoder().decode(Countdown.self, from: saved) == timer)
            timer.reset()
            #expect(timer.sessionDuration == 600)
            #expect(timer.links.last == other)
        }
    }

    @Test func restoresOnlyTheFirstThreeDistinctLinksAndNeverEvictsOneToAddAnother() throws {
        struct SavedCountdown: Encodable {
            let duration = 600
            let phase: Countdown.Phase
            let links: [PlanID]
        }
        let a = PlanID(taskID: UUID())
        let step = PlanID(taskID: a.taskID, stepID: UUID())
        let b = PlanID(taskID: UUID())
        let c = PlanID(taskID: UUID())
        let deadline = now.addingTimeInterval(123)
        let old = SavedCountdown(phase: .running(until: deadline), links: [a, a, step, b, c])
        var clock = try JSONDecoder().decode(Countdown.self, from: JSONEncoder().encode(old))
        #expect(clock.links == [a, step, b])
        #expect(clock.linksFull)
        #expect(clock.canLink(step))
        #expect(!clock.canLink(c))
        #expect(clock.addLink(b) == false)
        #expect(clock.addLink(c) == false)
        #expect(clock.links == [a, step, b])
        clock.removeLinks { $0 == step }
        #expect(!clock.linksFull)
        #expect(clock.addLink(c) == true)
        #expect(clock.links == [a, b, c])
        #expect(clock.deadline == deadline)
        #expect(try JSONDecoder().decode(Countdown.self, from: JSONEncoder().encode(clock)) == clock)
    }

    @Test func setsAndAddsOnlyPositiveWholeMinutes() {
        var timer = Countdown()
        #expect(Countdown.display(timer.seconds(at: now)) == "30:00")
        #expect(timer.set("50 mins", at: now, start: true) == true)
        #expect(timer.deadline == now.addingTimeInterval(3000))
        #expect(timer.set("+5mins", at: now.addingTimeInterval(30), start: true) == true)
        #expect(timer.deadline == now.addingTimeInterval(3300))
        #expect(timer.duration == 3000)
        #expect(timer.selectedInterval == nil)
        timer.reset()
        #expect(timer.seconds(at: now) == 3000)
        #expect(timer.set(" 12mins ", at: now, start: false) == true)
        #expect(timer.set("+3 mins", at: now, start: true) == true)
        #expect(timer.phase == .ready)
        #expect(timer.seconds(at: now) == 900)
        #expect(timer.set("5999 mins", at: now, start: true) == true)
        let maxMinutes = timer
        #expect(timer.set("+1mins", at: now, start: true) == false)
        #expect(timer == maxMinutes)
        #expect(Countdown.display(4840) == "1:20:40")
        #expect(Countdown.display(9) == "00:09")
    }

    @Test func allLinksLastThroughPauseAndExtensionButEndAtTheDeadline() throws {
        var clock = Countdown()
        let task = PlanID(taskID: UUID())
        let links = [task, PlanID(taskID: task.taskID, stepID: UUID()), PlanID(taskID: UUID())]
        for id in links { clock.addLink(id) }
        #expect(clock.set("1 mins", at: now, start: true) == true)
        clock.toggle(at: now.addingTimeInterval(15))
        #expect(clock.finishIfDue(at: now.addingTimeInterval(120)) == false)
        clock.toggle(at: now.addingTimeInterval(120))
        #expect(clock.set("+5mins", at: now.addingTimeInterval(130), start: true) == true)
        let deadline = try #require(clock.deadline)
        #expect(clock.finishIfDue(at: deadline.addingTimeInterval(-0.01)) == false)
        #expect(clock.links == links)

        var pauseAtZero = clock
        pauseAtZero.toggle(at: deadline)
        #expect(pauseAtZero.phase == .finished && pauseAtZero.links.isEmpty)
        var lateExtension = clock
        #expect(lateExtension.set("+5mins", at: deadline.addingTimeInterval(1), start: true) == true)
        #expect(lateExtension.links.isEmpty && lateExtension.duration == 300)

        #expect(clock.finishIfDue(at: deadline) == true)
        #expect(clock.links.isEmpty && !clock.linksFull)
        clock.toggle(at: deadline)
        #expect(clock.links.isEmpty)
    }

    @Test func finishedSnapshotsFromOlderVersionsDoNotRestorePastLinks() throws {
        struct OldCountdown: Encodable {
            let duration = 600
            let phase = Countdown.Phase.finished
            let links = [PlanID(taskID: UUID())]
        }
        let data = try JSONEncoder().encode(OldCountdown())
        let restored = try JSONDecoder().decode(Countdown.self, from: data)
        #expect(restored.phase == .finished && restored.links.isEmpty)
    }

    @Test func invalidInputLeavesTheRunningCountdownUntouched() {
        var timer = Countdown()
        timer.addLink(PlanID(taskID: UUID()))
        #expect(timer.set("30 mins", at: now, start: true) == true)
        let saved = timer
        for input in ["", " ", "mins", "0 mins", "+0mins", "25", "10m", "+5m", "5 min", "5 minutes",
                      "3pm", "at 15:00", "@14:30", "下午3点", "1h", "1h 20m", "90s", "25分钟", "30秒",
                      "1:09", "1:20:40", "-5mins", "1.5mins", "+ 5mins", "++5mins", "5 0 mins",
                      "50 mins later", "1mins 2mins", "6000mins", "+6000mins", "999999999999999999999999mins"] {
            #expect(timer.set(input, at: now, start: true) == false, "Should reject \(input)")
            #expect(timer == saved)
        }
    }

    @Test func pausePreservesSubsecondsWakeFinishesOnceAndResetRestoresOriginalTime() throws {
        var timer = Countdown()
        #expect(timer.set("1 mins", at: now, start: false) == true)
        #expect(timer.phase == .ready)
        timer.toggle(at: now)
        let pause = now.addingTimeInterval(10.75)
        timer.toggle(at: pause)
        let later = now.addingTimeInterval(300)
        #expect(timer.seconds(at: later) == 50)
        #expect(timer.set("+1mins", at: later, start: true) == true)
        #expect(timer.phase == .paused(remaining: 109.25))
        timer.toggle(at: later)
        #expect(timer.deadline == later.addingTimeInterval(109.25))
        let data = try JSONEncoder().encode(timer)
        var restored = try JSONDecoder().decode(Countdown.self, from: data)
        #expect(restored.seconds(at: later.addingTimeInterval(109)) == 1)
        #expect(restored.finishIfDue(at: later.addingTimeInterval(109)) == false)
        #expect(restored.finishIfDue(at: later.addingTimeInterval(900)) == true)
        #expect(restored.finishIfDue(at: later.addingTimeInterval(901)) == false)
        #expect(restored.phase == .finished)
        restored.toggle(at: later)
        #expect(restored.seconds(at: later) == 60)
        restored.reset()
        #expect(restored.phase == .ready)
        #expect(restored.seconds(at: now) == 60)
    }
}
