import Foundation
import Testing
import ZtodoCore
@testable import Ztodo

@MainActor
struct CountdownModelTests {
    @Test func manyLinksShareOneClockAndSurviveRelaunchUntilIndividuallyRemoved() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = URL.temporaryDirectory.appending(path: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        let storage = Storage(url: folder.appending(path: "tasks.json"))
        let timer = CountdownModel(defaults: defaults)
        let workspace = Workspace(storage: storage, timer: timer)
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
        let restored = CountdownModel(defaults: defaults)
        let reopened = Workspace(storage: storage, timer: restored)
        #expect(restored.clock.links == [a, step, b])
        #expect(restored.clock.phase == .paused(remaining: 1790))
        reopened.deleteTask(first.id)
        #expect(restored.clock.links == [b])
        restored.unlink(b)
        #expect(CountdownModel(defaults: defaults).clock.links.isEmpty)
        #expect(restored.clock.phase == .paused(remaining: 1790))
        #expect(reopened.planner.items == [second])
        #expect(reopened.flush())
    }

    @Test func fullTimerRejectsNewLinksAndStepDeadlinesWithoutChangingTheCurrentSession() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = URL.temporaryDirectory.appending(path: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        let timer = CountdownModel(defaults: defaults)
        let workspace = Workspace(storage: Storage(url: folder.appending(path: "tasks.json")), timer: timer)
        var parent = Todo("Review")
        parent.steps = [Step("First"), Step("Second")]
        let other = Todo("Send")
        workspace.planner.items = [parent, other]
        let a = PlanID(taskID: parent.id)
        let b = PlanID(taskID: other.id)
        let steps = parent.steps.map { PlanID(taskID: parent.id, stepID: $0.id) }
        let now = Date()
        #expect(timer.submit("25 mins", at: now))
        for id in [a, b, steps[0]] { timer.link(id) }
        let original = timer.clock
        let target = now.addingTimeInterval(600)
        workspace.select(.tasks)
        workspace.linkTimer(to: steps[1])
        #expect(workspace.section == .tasks)
        #expect(workspace.notice == CountdownModel.linkLimitMessage)
        timer.link(steps[1])
        #expect(!timer.start(until: target, linkedTo: steps[1], at: now))
        #expect(timer.clock == original)
        #expect(CountdownModel(defaults: defaults, now: now).clock == original)
        #expect(timer.start(until: target, linkedTo: steps[0], at: now))
        #expect(timer.clock.links == original.links)
        timer.unlink(b)
        workspace.linkTimer(to: steps[1])
        #expect(workspace.section == .tasks)
        #expect(timer.clock.links == [a, steps[0], steps[1]])
        #expect(timer.clock.deadline == target)
        #expect(workspace.planner.items == [parent, other])
        timer.reset()
        #expect(workspace.flush())
    }

    @Test func linkingPreservesTheCurrentListUntilTheUserRequestsTheCountdown() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = URL.temporaryDirectory.appending(path: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        let timer = CountdownModel(defaults: defaults)
        let workspace = Workspace(storage: Storage(url: folder.appending(path: "fixture.json")), timer: timer)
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
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let saved = Data("""
            {"startOnEntry":false,"remember":true,"pinned":false,"opacity":0.7,
             "showMenuBar":true,"showDock":true,"preventSleep":true,"sound":"Hero",
             "volume":0.4,"loop":true,"notify":true,"bounce":false}
            """.utf8)
        defaults.set(saved, forKey: "timerPreferences")
        let timer = CountdownModel(defaults: defaults)
        #expect(timer.preferences == TimerPreferences(startOnEntry: false, remember: true,
            showMenuBar: true, showDock: true, preventSleep: true, sound: "Hero",
            volume: 0.4, loop: true, notify: true, bounce: false))
        timer.preferences.volume = 0.8
        let data = try #require(defaults.data(forKey: "timerPreferences"))
        let values = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(values["pinned"] == nil && values["opacity"] == nil)
        #expect(CountdownModel(defaults: defaults).preferences == timer.preferences)
    }

    @Test func addingTimePreservesProgressAndResetDurationAndRestartsAfterExpiry() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let timer = CountdownModel(defaults: defaults)
        timer.preferences.startOnEntry = false
        let now = Date()
        #expect(timer.submit("1 mins", at: now, start: true))
        timer.toggle(at: now.addingTimeInterval(30))
        #expect(timer.remainingFraction == 0.5)
        timer.addFiveMinutes()
        #expect(!timer.running)
        #expect(timer.seconds == 330)
        #expect(timer.remainingFraction == 330.0 / 360)
        let restored = CountdownModel(defaults: defaults)
        #expect(restored.remainingFraction == timer.remainingFraction)
        restored.reset()
        #expect(restored.seconds == 60)
        #expect(restored.remainingFraction == 1)
        restored.toggle(at: now)
        restored.synchronize(at: now.addingTimeInterval(61))
        #expect(restored.finished)
        #expect(restored.remainingFraction == 0)
        restored.addFiveMinutes()
        #expect(restored.running)
        #expect(restored.seconds == 300)
        restored.reset()
    }

    @Test func linkFollowsIDsWithoutChangingTheTaskOrRestartingTheClock() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = URL.temporaryDirectory.appending(path: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        let timer = CountdownModel(defaults: defaults)
        let workspace = Workspace(storage: Storage(url: folder.appending(path: "fixture.json")), timer: timer)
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
        let restored = CountdownModel(defaults: defaults, now: now.addingTimeInterval(60))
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

    @Test func overdueLinksCannotSurviveResetOrBlockTheNextRunBeforeTheFirstTick() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let timer = CountdownModel(defaults: defaults)
        let old = (0..<Countdown.linkLimit).map { _ in PlanID(taskID: UUID()) }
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
        #expect(CountdownModel(defaults: defaults).clock.links.isEmpty)

        expireWhileBusy()
        timer.link(next)
        #expect(timer.clock.phase == .ready)
        #expect(timer.clock.links == [next])
        #expect(CountdownModel(defaults: defaults).clock == timer.clock)
        timer.unlink(next)

        expireWhileBusy()
        #expect(timer.start(until: now.addingTimeInterval(75), linkedTo: next, at: now))
        #expect(timer.clock.links == [next])
        timer.reset()
    }

    @Test func absoluteDeadlineClearsLinksBeforeAlertingOnce() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let timer = CountdownModel(defaults: defaults)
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
        let reopened = CountdownModel(defaults: defaults)
        #expect(reopened.finished && reopened.clock.links.isEmpty)
    }

    @Test func expirationWhileQuitClearsPersistedLinksAndNewSelectionsPrepareTheNextRun() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date()
        let first = CountdownModel(defaults: defaults, now: now)
        first.link(PlanID(taskID: UUID()))
        first.link(PlanID(taskID: UUID(), stepID: UUID()))
        #expect(first.submit("10 mins", at: now))
        let expired = CountdownModel(defaults: defaults, now: now.addingTimeInterval(601))
        #expect(expired.finished && expired.clock.links.isEmpty)
        let data = try #require(defaults.data(forKey: "countdown"))
        let saved = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect((saved["links"] as? [Any])?.isEmpty == true)

        let newID = PlanID(taskID: UUID())
        expired.link(newID)
        #expect(expired.clock.phase == .ready && expired.seconds == 600)
        #expect(CountdownModel(defaults: defaults).clock.links == [newID])
        #expect(expired.durations.recent == [600])
        expired.toggle(at: now)
        #expect(expired.running && expired.clock.links == [newID])
        #expect(expired.durations.recent == [600, 600])
        expired.reset()
    }

    @Test func disablingPersistenceClearsOnlyTheTimerAndInvalidCommandsAreSafe() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let timer = CountdownModel(defaults: defaults)
        timer.preferences.startOnEntry = false
        #expect(timer.submit("10 mins"))
        #expect(!timer.running)
        #expect(timer.label == "10:00")
        #expect(!timer.submit("yesterday"))
        #expect(timer.label == "10:00")
        timer.preferences.remember = false
        let restored = CountdownModel(defaults: defaults)
        #expect(restored.seconds == 1800)
        #expect(!restored.preferences.startOnEntry)
        #expect(!restored.preferences.remember)
    }
}
