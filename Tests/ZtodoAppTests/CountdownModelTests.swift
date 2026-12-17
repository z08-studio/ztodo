import Foundation
import Observation
import Testing
import ZtodoCore
@testable import Ztodo

@MainActor
struct CountdownModelTests {
    private let fixture: WorkspaceFixture

    init() throws {
        fixture = try WorkspaceFixture()
    }

    @Test func linkedProgressStaysCompactAndReservesSpaceForPlanningActions() {
        func layout(_ width: CGFloat, _ status: TimerLinkStatus? = .running, today: Bool = true) -> TimerLinkLayout {
            TimerLinkLayout(width: width, today: today, status: status)
        }

        #expect(layout(724, nil).trackWidth == 0)
        #expect(layout(724, .linked).trackWidth == 0)
        #expect(layout(724).trackWidth == 100)
        #expect(layout(1800).trackWidth == layout(724).trackWidth)
        #expect(layout(440).trackWidth == layout(440, .paused).trackWidth)
        #expect(layout(440).trackWidth > layout(390).trackWidth)
        #expect(layout(440).trackWidth < layout(724).trackWidth)

        #expect(layout(390).showsReadout)
        #expect(!layout(389).showsReadout)
        #expect(layout(389).trackWidth > 0)
        #expect(layout(310).trackWidth == TimerLinkLayout.shortWidth)
        #expect(layout(309).trackWidth == 0)
        #expect(layout(240).trackWidth == 0)
        #expect(!layout(390, today: false).showsReadout)
        #expect(layout(390, today: false).trackWidth == 0)
        #expect(layout(439, today: false).trackWidth == 0)
        #expect(layout(440, today: false).trackWidth == layout(310).trackWidth)
        #expect(layout(520, today: false).showsReadout)
        #expect(layout(520, today: false).trackWidth == layout(390).trackWidth)
    }

    @Test func highlightsFollowExactLinksUntilUnlinkedOrFinished() throws {
        let now = Date()
        let timer = fixture.makeTimer(at: now)
        let parent = PlanID(taskID: UUID())
        let step = PlanID(taskID: parent.taskID, stepID: UUID())
        let other = PlanID(taskID: UUID())

        timer.link(step, at: now)
        #expect(timer.linkStatus(for: step) == .linked)
        #expect(timer.linkStatus(for: parent) == nil)
        #expect(timer.linkStatus(for: PlanID(taskID: parent.taskID, stepID: UUID())) == nil)
        timer.toggle(at: now)
        timer.link(other, at: now)
        #expect(timer.linkStatus(for: step) == .running)
        #expect(timer.linkStatus(for: other) == .running)
        timer.toggle(at: now.addingTimeInterval(5))
        #expect(timer.submit("+5mins", at: now.addingTimeInterval(10)))
        #expect(timer.linkStatus(for: step) == .paused)
        #expect(fixture.makeTimer().linkStatus(for: other) == .paused)
        timer.unlink(step)
        #expect(timer.linkStatus(for: step) == nil)
        #expect(timer.linkStatus(for: other) == .paused)
        timer.toggle(at: now.addingTimeInterval(15))
        let end = try #require(timer.clock.deadline)
        timer.synchronize(at: end.addingTimeInterval(-0.5))
        #expect(timer.linkStatus(for: other) == .running)
        timer.synchronize(at: end)
        #expect(timer.linkStatus(for: other) == nil)
        timer.toggle(at: end)
        #expect(timer.linkStatus(for: other) == nil)
    }

    @Test func resetClearsActiveAndPausedHighlightsAcrossLaunches() {
        let id = PlanID(taskID: UUID())
        for pause in [false, true] {
            let timer = fixture.makeTimer()
            timer.link(id)
            timer.toggle()
            if pause { timer.toggle() }
            timer.reset()
            #expect(timer.linkStatus(for: id) == nil)
            #expect(fixture.makeTimer().clock.links.isEmpty)
        }
    }

    @Test func linkedReadoutFollowsTheTimerThroughTicksAndPausedExtensions() throws {
        let now = Date()
        let timer = fixture.makeTimer(at: now)
        let id = PlanID(taskID: UUID())
        func label() -> TimerLinkLabel? {
            timer.linkStatus(for: id).map { TimerLinkLabel(timer: timer, status: $0) }
        }

        timer.link(id, at: now)
        #expect(label()?.readout == "Linked")
        #expect(label()?.status.showsTime == false)
        #expect(timer.submit("50 mins", at: now))
        let running = try #require(label())
        #expect(running.readout == "50:00")
        timer.synchronize(at: now.addingTimeInterval(1202))
        #expect(running.readout == "29:58")
        #expect(timer.remainingFraction == 1798.0 / 3000)
        #expect(TimerLinkLabel(timer: timer, status: running.status, iconOnly: true).readout == nil)

        timer.toggle(at: now.addingTimeInterval(1203))
        let paused = try #require(label())
        #expect(paused.status.symbol != running.status.symbol)
        timer.synchronize(at: now.addingTimeInterval(1230))
        #expect(paused.readout == "29:57")
        #expect(timer.submit("+5mins", at: now.addingTimeInterval(1240)))
        #expect(paused.readout == "34:57")
        #expect(timer.remainingFraction == 2097.0 / 3300)
        timer.reset()
        #expect(label() == nil)
    }

    @Test func tickingSecondsDoNotRefreshLinkedRows() {
        let timer = fixture.makeTimer()
        let id = PlanID(taskID: UUID())
        let now = Date()
        timer.link(id, at: now)
        timer.toggle(at: now)
        withObservationTracking {
            _ = timer.linkStatus(for: id)
        } onChange: {
            Issue.record("An ordinary countdown tick invalidated the task row")
        }
        timer.synchronize(at: now.addingTimeInterval(1))
        #expect(timer.seconds == timer.clock.duration - 1)
    }

    @Test func restoringAnOldCountdownForACompletedTaskClearsItPermanently() throws {
        let item = Todo("Send")
        var planner = Planner()
        planner.items = [item]
        planner.toggle(item.id, at: Date(), calendar: .current)
        try fixture.storage.save(planner)
        let legacy = fixture.makeTimer()
        legacy.link(PlanID(taskID: item.id))
        #expect(legacy.submit("15 mins"))

        let restored = fixture.makeTimer()
        #expect(restored.running && restored.clock.links.count == 1)
        let workspace = fixture.launch(timer: restored)
        #expect(workspace.loadError == nil)
        #expect(restored.clock.phase == .ready)
        #expect(restored.clock.links.isEmpty)
        #expect(fixture.makeTimer().clock == restored.clock)
        #expect(try fixture.storage.load() == planner)
    }

    @Test func manyLinksShareOneClockAndSurviveRelaunchUntilIndividuallyRemoved() {
        let workspace = fixture.launch()
        let timer = workspace.timer
        var first = Todo("Review", day: workspace.schedule.today)
        first.steps = [Step("Draft")]
        let second = Todo("Review")
        let a = PlanID(taskID: first.id)
        let b = PlanID(taskID: second.id)
        let step = PlanID(taskID: first.id, stepID: first.steps[0].id)
        workspace.planner.items = [first, second]
        let now = Date()
        #expect(timer.submit("30 mins", at: now))
        let deadline = timer.clock.deadline
        workspace.linkTimer(to: a)
        workspace.linkTimer(to: b)
        workspace.linkTimer(to: b)
        workspace.linkTimer(to: PlanID(taskID: UUID()))
        workspace.linkTimer(to: step)
        #expect(timer.clock.links == [a, b, step])
        #expect(workspace.planner.items == [first, second])
        #expect(timer.clock.deadline == deadline)
        #expect(workspace.linkedTimerEntries.map(\.id) == [a, b, step])
        #expect(workspace.section == .today && workspace.selectedEntryID == nil)

        timer.unlink(b)
        #expect(timer.clock.links == [a, step])
        #expect(timer.clock.deadline == deadline)
        timer.toggle(at: now.addingTimeInterval(10))
        timer.link(b)
        timer.link(PlanID(taskID: UUID()))
        #expect(workspace.flush())
        let reopened = fixture.launch()
        let restored = reopened.timer
        #expect(restored.clock.links == [a, step, b])
        #expect(restored.clock.phase == .paused(remaining: 1790))
        reopened.deleteTask(first.id)
        #expect(restored.clock.links == [b])
        restored.unlink(b)
        #expect(fixture.makeTimer().clock.links.isEmpty)
        #expect(restored.clock.phase == .paused(remaining: 1790))
        #expect(reopened.planner.items == [second])
        #expect(reopened.flush())
    }

    @Test func linkingEightTasksWhileRunningAndPausedPreservesOneCountdown() {
        let workspace = fixture.launch()
        let timer = workspace.timer
        let tasks = (1...8).map { Todo("Task \($0)", day: workspace.schedule.today) }
        workspace.planner.items = tasks
        let ids = tasks.map { PlanID(taskID: $0.id) }
        let now = Date()
        timer.toggle(at: now)
        let deadline = timer.clock.deadline
        for id in ids.prefix(6) { workspace.linkTimer(to: id) }
        #expect(timer.clock.deadline == deadline)
        #expect(ids.prefix(6).allSatisfy { timer.linkStatus(for: $0) == .running })

        timer.toggle(at: now.addingTimeInterval(10))
        for id in ids.suffix(2) { workspace.linkTimer(to: id) }
        workspace.linkTimer(to: ids[7])
        #expect(workspace.notice == nil)
        #expect(workspace.linkedTimerEntries.map(\.id) == ids)
        #expect(ids.allSatisfy { timer.linkStatus(for: $0) == .paused })
        #expect(workspace.flush())

        let reopened = fixture.launch()
        #expect(reopened.timer.clock == timer.clock)
        reopened.timer.toggle(at: now.addingTimeInterval(30))
        reopened.timer.addFiveMinutes(at: now.addingTimeInterval(35))
        #expect(reopened.timer.clock.links == ids)
        reopened.showTimerLink(ids[7])
        #expect(reopened.selectedEntryID == ids[7])
        reopened.timer.unlink(ids[3])
        reopened.toggle(tasks[6])
        #expect(reopened.timer.clock.links == ids.filter { $0 != ids[3] && $0 != ids[6] })
        #expect(reopened.timer.running)
        reopened.timer.reset()
        #expect(reopened.flush())
    }

    @Test func countingDownToAStepKeepsAllPreparedLinksButReplacesAnActiveCountdown() {
        let workspace = fixture.launch()
        let timer = workspace.timer
        var parent = Todo("Review")
        parent.steps = [Step("First"), Step("Second"), Step("Third")]
        let other = Todo("Send")
        workspace.planner.items = [parent, other]
        let a = PlanID(taskID: parent.id)
        let b = PlanID(taskID: other.id)
        let steps = parent.steps.map { PlanID(taskID: parent.id, stepID: $0.id) }
        let now = Date()
        #expect(timer.submit("25", at: now, start: false))
        let target = now.addingTimeInterval(600)
        workspace.select(.tasks)
        let prepared = [a, b, steps[0], steps[1]]
        for id in prepared { workspace.linkTimer(to: id) }
        #expect(workspace.section == .tasks)
        #expect(workspace.notice == nil)
        #expect(fixture.makeTimer(at: now).clock.links == prepared)
        #expect(timer.start(until: target, linkedTo: steps[2], at: now))
        #expect(timer.clock.links == prepared + [steps[2]])
        #expect(!timer.start(until: now, linkedTo: steps[1], at: now))
        #expect(timer.clock.links == prepared + [steps[2]])
        #expect(timer.start(until: target, linkedTo: steps[1], at: now))
        #expect(workspace.section == .tasks)
        #expect(timer.clock.links == [steps[1]])
        #expect(timer.clock.deadline == target)
        #expect(workspace.planner.items == [parent, other])
        timer.reset()
        #expect(workspace.flush())
    }

    @Test func linkingPreservesTheCurrentListUntilTheUserRequestsTheCountdown() {
        let workspace = fixture.launch()
        let timer = workspace.timer
        var task = Todo("Release", day: workspace.schedule.today)
        task.steps = [Step("Review")]
        workspace.planner.items = [task]
        var mainRequests = 0
        workspace.showTaskWindow = { mainRequests += 1 }
        #expect(timer.submit("25 mins"))
        let deadline = timer.clock.deadline

        let step = PlanID(taskID: task.id, stepID: task.steps[0].id)
        workspace.linkTimer(to: step)
        #expect(mainRequests == 0)
        #expect(timer.clock.links == [step])
        #expect(timer.clock.links.first?.title(in: workspace.planner) == "Review")
        #expect(workspace.section == .today && workspace.selectedTaskID == nil)

        workspace.select(.tasks)
        workspace.selectedTaskID = task.id
        workspace.linkTimer(to: PlanID(taskID: task.id))
        #expect(mainRequests == 0)
        #expect(workspace.section == .tasks)
        #expect(workspace.selectedTaskID == task.id)
        workspace.revealCountdown()
        #expect(mainRequests == 1)
        #expect(workspace.hasInlineTimer)
        #expect(timer.clock.links == [step, PlanID(taskID: task.id)])
        #expect(timer.clock.deadline == deadline)
        workspace.selectedTaskID = task.id
        workspace.query = "Release"
        workspace.revealCountdown()
        #expect(workspace.selectedTaskID == task.id && workspace.query == "Release")
        workspace.select(.week)
        workspace.sheet = .list(nil)
        workspace.revealCountdown()
        #expect(workspace.section == .week && workspace.sheet != nil)
        timer.reset()
        _ = workspace.flush()
    }

    @Test func earlierDisplayPreferencesPreserveCountdownAndAlertSettings() throws {
        let saved = Data("""
            {"startOnEntry":false,"remember":true,"pinned":false,"opacity":0.7,
             "showMenuBar":true,"showDock":true,"preventSleep":true,"sound":"Hero",
             "volume":0.4,"loop":true,"notify":true,"bounce":false}
            """.utf8)
        fixture.defaults.set(saved, forKey: "timerPreferences")
        let timer = fixture.makeTimer()
        #expect(timer.preferences == TimerPreferences(startOnEntry: false, remember: true,
            showMenuBar: true, showDock: true, preventSleep: true, sound: "Hero",
            volume: 0.4, loop: true, notify: true, bounce: false))
        timer.preferences.volume = 0.8
        let data = try #require(fixture.defaults.data(forKey: "timerPreferences"))
        let values = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(values["pinned"] == nil && values["opacity"] == nil)
        #expect(fixture.makeTimer().preferences == timer.preferences)
    }

    @Test func addingTimePreservesProgressAndResetDurationAndRestartsAfterExpiry() {
        let timer = fixture.makeTimer()
        timer.preferences.startOnEntry = false
        let now = Date()
        #expect(timer.submit("1 mins", at: now, start: true))
        timer.toggle(at: now.addingTimeInterval(30))
        #expect(timer.remainingFraction == 0.5)
        timer.addFiveMinutes(at: now.addingTimeInterval(35))
        #expect(!timer.running)
        #expect(timer.seconds == 330)
        #expect(timer.remainingFraction == 330.0 / 360)
        let restored = fixture.makeTimer()
        #expect(restored.remainingFraction == timer.remainingFraction)
        restored.reset()
        #expect(restored.seconds == 60)
        #expect(restored.remainingFraction == 1)
        restored.toggle(at: now)
        restored.synchronize(at: now.addingTimeInterval(61))
        #expect(restored.finished)
        #expect(restored.remainingFraction == 0)
        restored.addFiveMinutes(at: now.addingTimeInterval(65))
        #expect(restored.running)
        #expect(restored.clock.deadline == now.addingTimeInterval(365))
        #expect(restored.seconds == 300)
        restored.reset()
    }

    @Test func fiveMinuteButtonRespectsTheRemainingTimeLimitWithoutChangingHistory() {
        let now = Date()
        let timer = fixture.makeTimer(at: now)
        timer.link(PlanID(taskID: UUID()), at: now)
        timer.chooseDuration(Countdown.limit - 299, at: now)
        let original = timer.clock
        #expect(!timer.canAddFiveMinutes)
        timer.addFiveMinutes(at: now)
        #expect(timer.clock == original)

        let next = now.addingTimeInterval(1)
        timer.synchronize(at: next)
        #expect(timer.canAddFiveMinutes)
        timer.addFiveMinutes(at: next)
        #expect(timer.seconds == Countdown.limit)
        #expect(timer.clock.links == original.links)
        #expect(timer.durations.recent == [original.duration])
        timer.reset()
    }

    @Test func linkFollowsIDsWithoutChangingTheTaskOrRestartingTheClock() {
        let workspace = fixture.launch()
        let timer = workspace.timer
        var task = Todo("Release")
        task.steps = [Step("Write"), Step("Review")]
        workspace.planner.items = [task]
        let now = Date()
        #expect(timer.submit("15 mins", at: now))
        let deadline = timer.clock.deadline
        workspace.linkTimer(to: PlanID(taskID: task.id))
        #expect(timer.clock.links.first?.title(in: workspace.planner) == "Release")
        workspace.linkTimer(to: PlanID(taskID: task.id, stepID: task.steps[0].id))
        workspace.planner.items[0].steps.swapAt(0, 1)
        workspace.planner.items[0].steps[1].title = "Draft"
        #expect(workspace.linkedTimerEntries.map(\.title) == ["Release", "Draft"])
        #expect(workspace.selectedEntryID == nil)
        #expect(timer.clock.deadline == deadline)
        let restored = fixture.makeTimer(at: now.addingTimeInterval(60))
        #expect(restored.clock.links == timer.clock.links)
        #expect(restored.seconds == 840)
        workspace.planner.items[0].steps.removeLast()
        #expect(timer.clock.links == [PlanID(taskID: task.id)])
        #expect(timer.clock.deadline == deadline)
        workspace.linkTimer(to: PlanID(taskID: task.id))
        workspace.deleteTask(task.id)
        #expect(timer.clock.links.isEmpty)
        timer.reset()
        _ = workspace.flush()
    }

    @Test func overdueLinksCannotSurviveResetOrBlockTheNextRunBeforeTheFirstTick() {
        let timer = fixture.makeTimer()
        let old = (0..<8).map { _ in PlanID(taskID: UUID()) }
        let next = PlanID(taskID: UUID())
        let now = Date()
        func expireWhileBusy() {
            for id in old { timer.link(id) }
            // Simulate a blocked main actor. No tick has run since the deadline.
            #expect(timer.submit("1 mins", at: now.addingTimeInterval(-90)))
            #expect(timer.clock.links == old)
        }
        expireWhileBusy()
        timer.reset()
        #expect(timer.clock.links.isEmpty)
        #expect(fixture.makeTimer().clock.links.isEmpty)

        expireWhileBusy()
        timer.link(next)
        #expect(timer.clock.phase == .ready)
        #expect(timer.clock.links == [next])
        #expect(fixture.makeTimer().clock == timer.clock)
        timer.unlink(next)

        expireWhileBusy()
        #expect(timer.start(until: now.addingTimeInterval(75), linkedTo: next, at: now))
        #expect(timer.clock.links == [next])
        timer.reset()
    }

    @Test func absoluteDeadlineClearsLinksBeforeAlertingOnce() {
        let timer = fixture.makeTimer()
        let now = Date()
        let target = now.addingTimeInterval(75.2)
        let link = CountdownLink(taskID: UUID(), stepID: UUID())
        let other = CountdownLink(taskID: UUID())
        timer.link(other)
        var alerts = 0
        timer.onFinish = { [weak timer] in
            #expect(timer?.clock.links.isEmpty == true)
            alerts += 1
        }
        #expect(timer.start(until: target, linkedTo: link, at: now))
        #expect(!timer.start(until: now, linkedTo: CountdownLink(taskID: UUID()), at: now))
        #expect(timer.clock.links == [other, link])
        #expect(timer.clock.deadline == target)
        #expect(timer.seconds == 76)
        timer.synchronize(at: target.addingTimeInterval(-0.1))
        #expect(timer.seconds == 1)
        #expect(timer.clock.links == [other, link])
        timer.synchronize(at: target.addingTimeInterval(60))
        timer.synchronize(at: target.addingTimeInterval(120))
        #expect(alerts == 1)
        #expect(timer.finished)
        #expect(timer.clock.links.isEmpty)
        let reopened = fixture.makeTimer()
        #expect(reopened.finished && reopened.clock.links.isEmpty)
    }

    @Test func expirationWhileQuitClearsPersistedLinksAndNewSelectionsPrepareTheNextRun() throws {
        let now = Date()
        let first = fixture.makeTimer(at: now)
        let links = [PlanID(taskID: UUID()), PlanID(taskID: UUID(), stepID: UUID())]
        for id in links { first.link(id) }
        #expect(first.submit("10 mins", at: now))
        let expired = fixture.makeTimer(at: now.addingTimeInterval(601))
        #expect(expired.finished && expired.clock.links.isEmpty)
        let data = try #require(fixture.defaults.data(forKey: "countdown"))
        let saved = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect((saved["links"] as? [Any])?.isEmpty == true)
        #expect(expired.clock.sessionLinks == links)

        let newID = PlanID(taskID: UUID())
        expired.link(newID)
        #expect(expired.clock.phase == .ready && expired.seconds == 600)
        #expect(fixture.makeTimer().clock.links == [newID])
        #expect(expired.durations.recent == [600])
        expired.toggle(at: now)
        #expect(expired.running && expired.clock.links == [newID])
        #expect(expired.durations.recent == [600, 600])
        expired.reset()
    }

    @Test func continuingAfterRelaunchSkipsFinishedStepsAndDoesNotRememberAnExtensionAsANewTime() {
        let now = Date()
        var task = Todo("Write")
        task.steps = [Step("Outline")]
        let parent = PlanID(taskID: task.id)
        let step = PlanID(taskID: task.id, stepID: task.steps[0].id)
        let timer = fixture.makeTimer(at: now)
        timer.link(parent)
        timer.link(step)
        #expect(timer.submit("1", at: now))
        let later = now.addingTimeInterval(65)
        let restored = fixture.makeTimer(at: later)
        #expect(restored.finished && restored.clock.links.isEmpty)
        task.steps[0].isDone = true
        var planner = Planner()
        planner.items = [task]
        restored.reconcileLinks(in: planner)

        let reopened = fixture.makeTimer(at: later)
        #expect(!reopened.submit("+0", at: later))
        #expect(reopened.finished && reopened.clock.links.isEmpty)
        #expect(reopened.submit("+5", at: later))
        #expect(reopened.running && reopened.clock.links == [parent])
        #expect(reopened.seconds == 300 && reopened.durations.recent == [60])
        reopened.reset()
        #expect(reopened.seconds == 60 && reopened.clock.sessionLinks.isEmpty)
    }

    @Test func disablingPersistenceClearsOnlyTheTimerAndInvalidCommandsAreSafe() {
        let timer = fixture.makeTimer()
        timer.preferences.startOnEntry = false
        #expect(timer.submit("10 mins"))
        #expect(!timer.running)
        #expect(timer.label == "10:00")
        #expect(!timer.submit("yesterday"))
        #expect(timer.label == "10:00")
        timer.preferences.remember = false
        let restored = fixture.makeTimer()
        #expect(restored.seconds == 1800)
        #expect(!restored.preferences.startOnEntry)
        #expect(!restored.preferences.remember)
    }
}
