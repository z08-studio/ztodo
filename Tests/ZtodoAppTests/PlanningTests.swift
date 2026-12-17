import Foundation
import Testing
import ZtodoCore
@testable import Ztodo

@MainActor
struct PlanningTests {
    private let fixture: WorkspaceFixture

    init() throws {
        fixture = try WorkspaceFixture()
    }

    private func withWorkspace(_ check: (Workspace) throws -> Void) throws {
        let workspace = fixture.launch()
        try check(workspace)
        #expect(workspace.flush())
        #expect(try workspace.storage.load() == workspace.planner)
    }

    @Test func fromTasksSharesTheInspectorWithDetailsAndClosesOnNavigation() throws {
        try withWorkspace { model in
            let task = Todo("Plan", day: model.schedule.today)
            model.planner.items = [task]
            model.stepDrafts[task.id] = "Draft step"
            model.selectedTaskID = task.id
            model.toggleTaskLibrary()
            #expect(model.showingTaskLibrary && model.selectedEntryID == nil)
            model.selectedTaskID = task.id
            #expect(!model.showingTaskLibrary && model.selectedTask == task)
            #expect(model.stepDrafts[task.id] == "Draft step")
            model.toggleTaskLibrary()
            model.select(.week)
            #expect(!model.showingTaskLibrary && model.selectedEntryID == nil)
            model.toggleTaskLibrary()
            #expect(model.showingTaskLibrary)
            model.toggleTaskLibrary()
            #expect(!model.showingTaskLibrary)
            model.select(.tasks)
            model.toggleTaskLibrary()
            #expect(!model.showingTaskLibrary)
        }
    }

    @Test func fromTasksStaysOpenWhilePlanningAndRemovingIndividualItems() throws {
        try withWorkspace { model in
            var parent = Todo("Report")
            parent.steps = [Step("Review")]
            let other = Todo("Publish")
            let step = PlanID(taskID: parent.id, stepID: parent.steps[0].id)
            let task = PlanID(taskID: other.id)
            model.planner.items = [parent, other]
            model.select(.week)
            model.toggleTaskLibrary()
            model.addExisting(step)
            #expect(model.notice == nil && model.addedEntryID == step)
            model.addExisting(task)
            model.addExisting(step)
            #expect(model.addedEntryID == task)
            #expect(model.planner.entries(in: .week, schedule: model.schedule).map(\.id) == [step, task])
            #expect(model.planner.entries(in: .today, schedule: model.schedule).isEmpty)
            model.togglePlan(task, in: .week)
            #expect(model.addedEntryID == nil)
            model.addExisting(task)
            #expect(model.addedEntryID == task && model.showingTaskLibrary)
            #expect(model.selectedEntryID == nil && model.notice == nil)
            #expect(model.planner.items.map(\.id) == [parent.id, other.id])
            model.select(.today)
            #expect(model.addedEntryID == nil)
            model.toggleTaskLibrary()
            model.addExisting(step)
            #expect(model.showingTaskLibrary && model.addedEntryID == step)
            #expect(model.planner.entries(in: .today, schedule: model.schedule).map(\.id) == [step])
        }
    }

    @Test func fromTasksIncludesPlannedAndCompletedTasksAndSkipsHiddenStepsOnReturn() throws {
        try withWorkspace { model in
            var planned = Todo("Today", day: model.schedule.today)
            planned.steps = [Step("Check links")]
            var starred = Todo("Publish")
            starred.isStarred = true
            let done = Todo("Archived")
            model.planner.items = [done, Todo("Inbox"), starred, planned]
            model.toggle(done)
            let results = TaskLibraryResults(planner: model.planner, query: "  ", weekFirst: [planned.id])
            #expect(results.open.map(\.title) == ["Today", "Publish", "Inbox"])
            #expect(results.completed.map(\.id) == [done.id])
            #expect(results.steps(in: planned, expanded: false).isEmpty)
            #expect(results.steps(in: planned, expanded: true) == planned.steps)
            let first = results.firstCandidate(in: model.planner, for: .today, schedule: model.schedule, expanded: [])
            #expect(first == PlanID(taskID: starred.id))
            let expanded = results.firstCandidate(in: model.planner, for: .today, schedule: model.schedule,
                                                  expanded: [planned.id])
            #expect(expanded == PlanID(taskID: planned.id, stepID: planned.steps[0].id))
        }
    }

    @Test func fromTasksSearchCanPlanAMatchingStepWithoutItsParent() throws {
        try withWorkspace { model in
            var task = Todo("Release")
            task.steps = [Step("Prepare"), Step("Record a walkthrough")]
            model.planner.items = [task]
            model.select(.week)
            model.toggleTaskLibrary()
            let results = TaskLibraryResults(planner: model.planner, query: " walkthrough ", weekFirst: [])
            #expect(results.open == [task])
            #expect(results.steps(in: task, expanded: false) == [task.steps[1]])
            let match = try #require(results.firstCandidate(in: model.planner, for: .week,
                                                            schedule: model.schedule, expanded: []))
            #expect(match == PlanID(taskID: task.id, stepID: task.steps[1].id))
            model.addExisting(match)
            #expect(results.firstCandidate(in: model.planner, for: .week, schedule: model.schedule, expanded: []) == nil)
            #expect(model.planner.entries(in: .week, schedule: model.schedule).map(\.id) == [match])
        }
    }

    @Test func deletionWithoutStepsSkipsConfirmationAndUndoRestoresTheTask() throws {
        try withWorkspace { model in
            var task = Todo("Plan", day: model.schedule.today)
            task.notes = "Bring the agenda"
            let other = Todo("Send")
            model.planner.items = [task, other]
            model.selectedTaskID = task.id
            model.stepDrafts[task.id] = "Review"
            model.linkTimer(to: PlanID(taskID: task.id))
            model.timer.toggle()
            let clock = model.timer.clock

            model.requestTaskDeletion(task.id)
            #expect(model.sheet == nil && model.selectedTaskID == nil)
            #expect(model.planner.items == [other] && model.stepDrafts.isEmpty)
            #expect(model.timer.running && model.timer.clock.links.isEmpty)
            #expect(model.flush())
            #expect(try model.storage.load().items == [other])

            let undo = try #require(model.notice?.undo)
            let new = Todo("New")
            model.planner.items.insert(new, at: 0)
            undo()
            #expect(model.notice == nil)
            #expect(model.planner.items == [new, task, other])
            #expect(model.stepDrafts[task.id] == "Review")
            #expect(model.timer.clock == clock)
            model.timer.reset()
        }
    }

    @Test func undoDoesNotRestoreADeletedListOrLinkToANewTimer() throws {
        try withWorkspace { model in
            let list = TaskList(name: "Work")
            let task = Todo("Review", listID: list.id)
            model.planner.lists = [list]
            model.planner.items = [task]
            model.linkTimer(to: PlanID(taskID: task.id))
            model.requestTaskDeletion(task.id)
            #expect(model.sheet == nil && model.planner.items.isEmpty)
            model.removeList(list.id)
            model.timer.chooseDuration(900)
            let undo = try #require(model.notice?.undo)
            undo()
            #expect(model.planner.items.map(\.id) == [task.id])
            #expect(model.planner.items.first?.listID == nil)
            #expect(model.timer.clock.links.isEmpty)
            model.timer.reset()
        }
    }

    @Test(arguments: [false, true])
    func deletionWithAnySavedStepWaitsForConfirmation(completed: Bool) throws {
        try withWorkspace { model in
            var task = Todo("Release")
            task.steps = [Step("Review")]
            task.steps[0].isDone = completed
            model.planner.items = [task]
            model.selectedTaskID = task.id
            model.requestTaskDeletion(task.id)
            guard case .removeTask(let pending) = model.sheet else {
                Issue.record("Expected task deletion confirmation")
                return
            }
            #expect(pending == task)
            #expect(model.notice == nil && model.selectedTask == task)
            model.sheet = nil
            #expect(model.planner.items == [task])
        }
    }

    @Test func taskCompletionChimeLoadsAtItsOriginalVolume() throws {
        let sound = try #require(AppDelegate.makeTaskCompletionSound())
        #expect(abs(sound.duration - 1.15) < 0.01)
        #expect(sound.volume == 1)
        #expect(!sound.loops)
    }

    @Test func onlyCompletingATaskPlaysOneSound() throws {
        try withWorkspace { model in
            var plays = 0
            model.playTaskCompletionSound = { plays += 1 }
            var task = Todo("Review")
            task.steps = [Step("Read")]
            var repeating = Todo("Plan")
            repeating.repeatEvery(.daily, starting: model.schedule.today)
            model.planner.items = [task, repeating]

            model.toggle(PlanEntry(task, step: task.steps[0]))
            #expect(plays == 0)
            let row = PlanEntry(task)
            model.toggle(row)
            #expect(plays == 1)
            model.toggle(row) // Reopen using the same row snapshot.
            model.toggle(Todo("Missing"))
            #expect(plays == 1)

            model.toggle(repeating)
            #expect(model.planner.items.count == 3)
            #expect(plays == 2)
            model.taskCompletionSoundEnabled = false
            model.toggle(task)
            #expect(model.planner.items[0].isDone)
            #expect(plays == 2)
        }
    }

    @Test func taskCompletionSoundPreferenceSurvivesRelaunch() {
        let first = fixture.launch()
        #expect(first.taskCompletionSoundEnabled)
        first.taskCompletionSoundEnabled = false
        let second = fixture.launch()
        #expect(!second.taskCompletionSoundEnabled)
        second.taskCompletionSoundEnabled = true
        #expect(fixture.launch().taskCompletionSoundEnabled)
    }

    @Test func eachPlannerSectionRemembersCompletedVisibilityAcrossLaunches() {
        let first = fixture.launch()
        #expect(!first.showCompleted)
        first.toggleCompletedVisibility()
        first.select(.week)
        #expect(!first.showCompleted)
        first.toggleCompletedVisibility()
        first.select(.tasks)
        #expect(!first.showCompleted)
        first.select(.today)
        #expect(first.showCompleted)

        let second = fixture.launch()
        #expect(second.showCompleted)
        second.select(.week)
        #expect(second.showCompleted)
        second.toggleCompletedVisibility()
        second.select(.tasks)
        #expect(!second.showCompleted)
        second.toggleCompletedVisibility()
        let third = fixture.launch()
        #expect(third.showCompleted)
        third.select(.week)
        #expect(!third.showCompleted)
        third.select(.tasks)
        #expect(third.showCompleted)
        #expect(!FileManager.default.fileExists(atPath: fixture.storage.url.path))
    }

    @Test func collapsingCompletedOnlyDismissesDetailsForHiddenRows() throws {
        try withWorkspace { model in
            var parent = Todo("Draft", day: model.schedule.today)
            parent.steps = [Step("Proofread")]
            parent.steps[0].schedule(on: model.schedule.today, in: model.schedule.calendar)
            parent.steps[0].isDone = true
            model.planner.items = [parent]
            let step = PlanEntry(parent, step: parent.steps[0])
            model.toggleCompletedVisibility()
            model.selectedEntryID = step.id
            model.toggleCompletedVisibility()
            #expect(model.selectedEntryID == nil)
            model.selectedTaskID = parent.id
            model.toggleCompletedVisibility()
            model.toggleCompletedVisibility()
            #expect(model.selectedTaskID == parent.id)
            #expect(model.planner.items == [parent])
        }
    }

    @Test func showingAnItemFromANoticeDoesNotReplaceTheLibraryPreference() throws {
        try withWorkspace { model in
            let done = Todo("Filed")
            let open = Todo("Draft")
            model.planner.items = [open, done]
            model.toggle(done)
            model.showTaskInLibrary(done.id)
            #expect(model.showCompleted && model.selectedTaskID == done.id)
            model.select(.week)
            model.select(.tasks)
            #expect(!model.showCompleted)
            model.toggleCompletedVisibility()
            model.select(.today)
            model.showTaskInLibrary(open.id)
            #expect(model.showCompleted && model.selectedTaskID == open.id)
        }
    }

    @Test func customListsKeepSeparateChoicesByIdentityUntilDeleted() throws {
        try withWorkspace { model in
            let a = TaskList(name: "Studio")
            let b = TaskList(name: "Reading")
            model.planner.lists = [a, b]
            model.select(.list(a.id))
            model.toggleCompletedVisibility()
            model.planner.lists[0].name = "Work"
            model.select(.list(b.id))
            #expect(!model.showCompleted)
            model.select(.list(a.id))
            #expect(model.showCompleted)
            model.removeList(a.id)
            #expect(model.section == .tasks && !model.showCompleted)
            model.planner.lists.append(a)
            model.select(.list(a.id))
            #expect(!model.showCompleted)
        }
    }

    @Test func starsAreStableAcrossListsDayGroupsAndLinkedSteps() throws {
        try withWorkspace { model in
            let schedule = model.schedule
            let list = TaskList(name: "Studio", colorName: "ocean")
            let regular = Todo("First", listID: list.id, day: schedule.today)
            var parent = Todo("Proposal", listID: list.id, day: schedule.today)
            parent.steps = [Step("Review"), Step("Send")]
            parent.steps[1].schedule(on: schedule.today, in: schedule.calendar)
            let other = Todo("Third", day: schedule.today)
            let last = Todo("Fourth", listID: list.id, day: schedule.today)
            model.planner.lists = [list]
            model.planner.items = [regular, parent, other, last]
            let original = model.planner
            let link = PlanID(taskID: parent.id, stepID: parent.steps[1].id)
            model.selectedEntryID = link
            model.timer.link(link)
            model.toggleStar(last.id)
            model.toggleStar(parent.id)
            @MainActor func titles(in section: SectionID) -> [String] {
                model.planner.entries(in: section, schedule: schedule).map(\.title)
            }
            #expect(titles(in: .tasks) == ["Proposal", "Fourth", "First", "Third"])
            #expect(titles(in: .list(list.id)) == ["Proposal", "Fourth", "First"])
            #expect(titles(in: .today) == ["Proposal", "Send", "Fourth", "First", "Third"])
            let week = model.planner.entries(in: .week, schedule: schedule)
            let columns = WeekColumn.group(schedule: schedule, open: week)
            #expect(columns.first { $0.day == schedule.today }?.open.map(\.title) == titles(in: .today))
            #expect(model.selectedRowID == link)
            #expect(model.timer.clock.links == [link])
            #expect(model.flush())
            let restored = try model.storage.load()
            #expect(restored == model.planner)
            model.toggleStar(parent.id)
            model.toggleStar(last.id)
            #expect(model.planner == original)
            #expect(titles(in: .tasks) == original.items.map(\.title))
        }
    }

    @Test func starringDoesNotChangeDatesOrReorderHistory() throws {
        try withWorkspace { model in
            model.select(.week)
            let first = model.createTask("First", on: nil)
            let second = model.createTask("Second", on: nil)
            let today = model.createTask("Today", on: model.schedule.today)
            model.toggleStar(first.taskID)
            let entries = model.planner.entries(in: .week, schedule: model.schedule)
            let columns = WeekColumn.group(schedule: model.schedule, open: entries)
            #expect(columns[0].open.map(\.id) == [first, second])
            #expect(columns.first { $0.day == model.schedule.today }?.open.map(\.id) == [today])
            #expect(model.planner.candidates(for: .today, schedule: model.schedule, query: "").map(\.id) == [first, second])
            let row = try #require(model.planner.entry(for: first))
            model.toggle(row)
            let snapshot = model.planner
            model.toggleStar(first.taskID)
            model.toggleStar(UUID())
            #expect(model.planner == snapshot)
            #expect(model.planner.prioritizedItems == snapshot.items)
            model.toggle(row)
            #expect(model.planner.prioritizedItems.first?.id == first.taskID)
        }
    }

    @Test func allThreeCreationPathsShareOneLibraryAndTodayIsInTheWeek() throws {
        try withWorkspace { model in
            let schedule = model.schedule
            @MainActor func create(in section: SectionID) -> PlanID {
                model.select(section)
                return model.createTask("Same title", on: schedule.defaultDay(in: section))
            }
            @MainActor func ids(in section: SectionID) -> [PlanID] {
                model.planner.entries(in: section, schedule: schedule).map(\.id)
            }
            let captured = create(in: .tasks)
            let weekly = create(in: .week)
            let daily = create(in: .today)
            #expect(ids(in: .tasks) == [daily, weekly, captured])
            #expect(ids(in: .today) == [daily])
            #expect(ids(in: .week) == [daily, weekly])
            #expect(model.planner.entry(for: weekly)?.task.day == nil)
            #expect(model.planner.entry(for: daily)?.weekDay(in: schedule) == schedule.today)

            model.addExisting(weekly)
            model.addExisting(weekly)
            model.addExisting(captured)
            #expect(ids(in: .tasks) == [daily, weekly, captured])
            #expect(ids(in: .today) == ids(in: .tasks))
            #expect(ids(in: .week) == ids(in: .tasks))
            #expect(model.planner.entry(for: weekly)?.addedToWeek(in: schedule) == false)
            #expect(model.moveWeekEntry(weekly, to: nil))
            #expect(ids(in: .today) == [daily, captured])
            #expect(ids(in: .week) == ids(in: .tasks))
            model.setWeek(weekly, added: false)
            #expect(ids(in: .week) == [daily, captured])
            #expect(ids(in: .tasks) == [daily, weekly, captured])
        }
    }

    @Test func eitherShortcutRemovesTodayAndWeekWithoutChangingTheLibraryTask() throws {
        try withWorkspace { model in
            let list = TaskList(name: "Home")
            var task = Todo("Pack", listID: list.id)
            task.isStarred = true
            task.notes = "Cabin bag"
            task.steps = [Step("Passport")]
            let id = PlanID(taskID: task.id)
            model.planner.lists = [list]
            model.planner.items = [task]
            model.select(.tasks)
            model.timer.link(id)
            for destination in [SectionID.today, .week] {
                model.togglePlan(id, in: .week)
                #expect(model.planner.entry(for: id)?.addedToWeek(in: model.schedule) == true)
                model.togglePlan(id, in: .today)
                #expect(model.planner.entries(in: .today, schedule: model.schedule).map(\.id) == [id])
                #expect(model.planner.entries(in: .week, schedule: model.schedule).map(\.id) == [id])
                model.togglePlan(id, in: destination)
                #expect(model.planner.entries(in: .today, schedule: model.schedule).isEmpty)
                #expect(model.planner.entries(in: .week, schedule: model.schedule).isEmpty)
                #expect(model.planner.items == [task])
                #expect(model.timer.clock.links == [id])
                #expect(model.pendingPlanRemoval == nil)
            }
        }
    }

    @Test func weekShortcutClearsItsOwnDayOrOnlyTheExtraWeeklyPin() throws {
        try withWorkspace { model in
            let schedule = model.schedule
            let otherDay = try #require(WeekColumn.days(in: schedule).compactMap { $0 }.first { $0 != schedule.today })
            let id = model.createTask("Walk", on: otherDay)
            model.togglePlan(id, in: .week)
            #expect(model.planner.entry(for: id)?.task.day == nil)
            model.togglePlan(id, in: .week)
            model.togglePlan(id, in: .week)
            #expect(model.planner.entries(in: .week, schedule: schedule).isEmpty)

            var future = Todo("Check in", day: Day(schedule.week.end, in: schedule.calendar))
            future.repeatEvery(.weekly, starting: schedule.today)
            future.steps = [Step("Call", time: schedule.week.end)]
            model.planner.items = [future]
            for row in [PlanEntry(future), PlanEntry(future, step: future.steps[0])] {
                model.togglePlan(row.id, in: .week)
                #expect(model.planner.entry(for: row.id)?.addedToWeek(in: schedule) == true)
                model.togglePlan(row.id, in: .week)
                #expect(model.pendingPlanRemoval == nil)
                #expect(model.planner.items == [future])
            }
        }
    }

    @Test func removingAStepDoesNotChangeTheParentOrOtherSteps() throws {
        try withWorkspace { model in
            let schedule = model.schedule
            var task = Todo("Report", day: schedule.today)
            task.repeatEvery(.daily, starting: schedule.today)
            task.steps = [Step("Draft"), Step("Review")]
            task.steps[1].schedule(on: schedule.today, in: schedule.calendar)
            let id = PlanID(taskID: task.id, stepID: task.steps[0].id)
            model.planner.items = [task]
            model.select(.today)
            model.addExisting(id)
            model.addExisting(id)
            #expect(model.planner.entries(in: .today, schedule: schedule).count == 3)
            model.togglePlan(id, in: .week)
            #expect(model.planner.items == [task])
            #expect(model.pendingPlanRemoval == nil)
            #expect(model.planner.entries(in: .today, schedule: schedule).count == 2)
        }
    }

    @Test func clearingTheDateInDetailsProtectsRepeatsOutsideThisWeek() throws {
        try withWorkspace { model in
            let schedule = model.schedule
            let nextWeek = Day(schedule.week.end, in: schedule.calendar)
            var task = Todo("Future review", day: nextWeek)
            task.repeatEvery(.weekly, starting: nextWeek)
            model.planner.items = [task]
            model.select(.tasks)
            let id = PlanID(taskID: task.id)
            model.plan(id, on: nil)
            #expect(model.planner.items == [task])
            #expect(model.pendingPlanRemoval?.id == id)
            model.pendingPlanRemoval = nil
            #expect(model.planner.items == [task])

            model.plan(id, on: nil)
            model.confirmPlanRemoval(try #require(model.pendingPlanRemoval))
            #expect(model.planner.items[0].rule == .never)
            #expect(model.planner.items[0].day == nil)
            #expect(model.pendingPlanRemoval == nil)
        }
    }

    @Test func clearingARepeatOrStepTimeRequiresConfirmationOfTheCurrentPlan() throws {
        try withWorkspace { model in
            let schedule = model.schedule
            var task = Todo("Check in", day: schedule.today)
            task.repeatEvery(.weekly, starting: schedule.today)
            task.steps = [Step("Call", time: schedule.todayInterval.start)]
            let parent = PlanID(taskID: task.id)
            let step = PlanID(taskID: task.id, stepID: task.steps[0].id)
            model.planner.items = [task]
            model.togglePlan(parent, in: .today)
            let original = try #require(model.pendingPlanRemoval)
            model.pendingPlanRemoval = nil
            #expect(model.planner.items == [task])
            model.togglePlan(step, in: .week)
            #expect(model.planner.items == [task])
            let request = try #require(model.pendingPlanRemoval)
            #expect(request.id == step)
            model.confirmPlanRemoval(request)
            #expect(model.planner.items[0].steps[0].time == nil)
            #expect(model.planner.items[0].rule == .weekly)
            model.confirmPlanRemoval(original)
            #expect(model.planner.items[0].rule == .weekly)
            model.togglePlan(parent, in: .week)
            model.confirmPlanRemoval(try #require(model.pendingPlanRemoval))
            #expect(model.planner.items[0].rule == .never)
            #expect(model.planner.entries(in: .week, schedule: schedule).isEmpty)
            #expect(model.planner.items[0].steps.count == 1)
        }
    }

    @Test func manyTimerLinksKeepSelectionOrderAndResolveStepsWithinTheirParents() throws {
        try withWorkspace { model in
            let shared = Step("Check")
            let tasks = (1...32).map { index in
                var task = Todo("Report \(index)")
                task.steps = [shared]
                return task
            }
            model.planner.items = tasks
            let ids = tasks.reversed().flatMap {
                [PlanID(taskID: $0.id, stepID: shared.id), PlanID(taskID: $0.id)]
            }
            for id in ids { model.linkTimer(to: id) }
            #expect(model.linkedTimerEntries.map(\.id) == ids)
            model.planner.items.remove(at: 11)
            let remaining = ids.filter { $0.taskID != tasks[11].id }
            #expect(model.linkedTimerEntries.map(\.id) == remaining)
            #expect(model.timer.clock.links == remaining)
        }
    }

    @Test func timerLinksRevealExactRowsAndStepsWithoutChangingThePlanOrDeadline() throws {
        try withWorkspace { model in
            var today = Todo("Review", day: model.schedule.today)
            today.steps = [Step("Draft")]
            var other = Todo("Review")
            other.steps = [Step("Draft")]
            other.steps[0].schedule(on: model.schedule.today, in: model.schedule.calendar)
            let task = PlanID(taskID: today.id)
            let nested = PlanID(taskID: today.id, stepID: today.steps[0].id)
            let scheduled = PlanID(taskID: other.id, stepID: other.steps[0].id)
            model.planner.items = [today, other]
            for id in [task, nested, scheduled] { model.linkTimer(to: id) }
            model.isSearching = true
            model.query = "Unrelated"
            #expect(model.timer.submit("10 mins"))
            let clock = model.timer.clock
            model.showTimerLink(scheduled)
            #expect(!model.isSearching && model.query.isEmpty)
            #expect(model.section == .today && model.selectedRowID == scheduled)
            #expect(model.selectedEntryID == scheduled && model.selectedTask == other)
            model.showTimerLink(nested)
            #expect(model.selectedRowID == task && model.selectedEntryID == nested)
            model.showTimerLink(task)
            #expect(model.selectedEntryID == task)
            let request = model.revealSelection
            model.showTimerLink(task)
            #expect(model.revealSelection != request)
            #expect(model.timer.clock == clock)
            model.timer.synchronize(at: try #require(clock.deadline))
            #expect(model.linkedTimerEntries.isEmpty)
            model.showTimerLink(scheduled)
            #expect(model.selectedEntryID == task && model.section == .today)
            #expect(model.planner.items == [today, other])
        }
    }

    @Test func completingTheLastLinkedTaskResetsSilentlyAndReopeningLeavesItUnlinked() throws {
        try withWorkspace { model in
            let item = Todo("Send", day: model.schedule.today)
            let other = Todo("Review")
            let id = PlanID(taskID: item.id)
            model.planner.items = [item, other]
            let timer = model.timer
            #expect(timer.submit("30 mins"))
            let deadline = try #require(timer.clock.deadline)
            model.toggle(other)
            #expect(timer.clock.deadline == deadline)

            model.linkTimer(to: id)
            timer.synchronize(at: deadline.addingTimeInterval(-391))
            #expect(timer.label == "06:31")
            var alerts = 0, changes = 0, chimes = 0
            timer.onChange = { changes += 1 }
            timer.onFinish = { alerts += 1 }
            model.playTaskCompletionSound = { chimes += 1 }
            model.toggle(PlanEntry(item))
            #expect(model.planner.entry(for: id)?.isDone == true)
            #expect(timer.clock.phase == .ready)
            #expect(timer.linkStatus(for: id) == nil)
            #expect(timer.label == "30:00")
            #expect(changes == 1 && chimes == 1 && alerts == 0)

            model.toggle(item)
            timer.synchronize(at: deadline)
            #expect(!timer.active && timer.clock.links.isEmpty)
            #expect(chimes == 1 && alerts == 0)
        }
    }

    @Test func extendingAtZeroOnlyResumesItemsStillOpenInTheSameSession() throws {
        try withWorkspace { model in
            let timer = model.timer
            let first = Todo("Write")
            var second = Todo("Review")
            second.steps = [Step("Proofread")]
            let third = Todo("Send")
            let a = PlanID(taskID: first.id)
            let b = PlanID(taskID: second.id, stepID: second.steps[0].id)
            let c = PlanID(taskID: third.id)
            model.planner.items = [first, second, third]
            for id in [a, b, c] { model.linkTimer(to: id) }
            timer.chooseDuration(1500)
            #expect(timer.clock.links == [a, b, c])
            timer.synchronize(at: try #require(timer.clock.deadline))
            #expect(model.linkedTimerEntries.isEmpty && timer.linkStatus(for: a) == nil)
            model.toggle(second)
            model.deleteTask(third.id)
            timer.addFiveMinutes()
            #expect(timer.running && timer.seconds == 300)
            #expect(timer.clock.links == [a])
            #expect(timer.durations.recent == [1500])

            let end = try #require(timer.clock.deadline)
            timer.unlink(a)
            #expect(timer.clock.deadline == end && timer.clock.links.isEmpty)
            timer.synchronize(at: end)
            #expect(timer.submit("+10"))
            #expect(timer.running && timer.seconds == 600 && timer.clock.links.isEmpty)
            timer.reset()
        }
    }

    @Test func replacingRunningOrPausedTimeWithHistoryClearsLinksWithoutCompletingTasks() throws {
        try withWorkspace { model in
            let task = Todo("Read", day: model.schedule.today)
            let id = PlanID(taskID: task.id)
            model.planner.items = [task]
            let timer = model.timer
            model.linkTimer(to: id)
            #expect(timer.submit("25"))
            #expect(timer.clock.links == [id])
            timer.chooseDuration(1500)
            #expect(timer.clock.links.isEmpty && timer.running)
            model.linkTimer(to: id)
            timer.toggle()
            timer.preferences.startOnEntry = false
            timer.chooseDuration(600)
            #expect(timer.clock.phase == .ready && timer.clock.links.isEmpty)
            #expect(model.planner.items == [task])
        }
    }

    @Test func closingAParentPreservesStepProgressButDisablesUnfinishedStepsUntilReopened() throws {
        try withWorkspace { model in
            var task = Todo("Report")
            task.steps = [Step("Draft"), Step("Publish")]
            task.steps[0].isDone = true
            model.planner.items = [task]
            let step = PlanID(taskID: task.id, stepID: task.steps[1].id)
            model.toggle(task)
            let retired = try #require(model.planner.entry(for: step))
            #expect(!retired.isDone && !retired.isOpen)
            #expect(retired.task.completedStepCount == 1)
            model.addExisting(step)
            model.linkTimer(to: step)
            #expect(model.planner.entry(for: step) == retired)
            #expect(model.timer.clock.sessionLinks.isEmpty)

            model.toggle(task)
            model.linkTimer(to: step)
            #expect(model.timer.clock.links == [step])
            #expect(model.planner.items[0].completedStepCount == 1)
        }
    }

    @Test func completingLinkedTasksRetiresTheirStepsWithoutRevealingHistory() throws {
        try withWorkspace { model in
            var parent = Todo("Project")
            parent.steps = [Step("Draft")]
            let done = Todo("Publish", day: model.schedule.today)
            model.planner.items = [parent, done]
            let step = PlanID(taskID: parent.id, stepID: parent.steps[0].id)
            let task = PlanID(taskID: done.id)
            model.linkTimer(to: task)
            model.linkTimer(to: step)
            #expect(model.timer.submit("30 mins"))
            let deadline = try #require(model.timer.clock.deadline)
            model.toggle(done)
            #expect(model.timer.clock.links == [step])
            #expect(model.timer.clock.deadline == deadline)
            model.showTimerLink(step)
            #expect(model.section == .tasks && model.selectedEntryID == step)
            model.toggle(parent)
            let saved = model.planner
            #expect(model.timer.clock.links.isEmpty)
            #expect(model.timer.clock.phase == .ready)
            #expect(model.planner.entry(for: step)?.isDone == false)
            model.linkTimer(to: task)
            model.linkTimer(to: step)
            #expect(model.linkedTimerEntries.isEmpty)
            model.showTimerLink(task)
            model.showTimerLink(step)
            #expect(model.section == .tasks && !model.showCompleted && model.selectedEntryID == nil)
            model.select(.today)
            #expect(!model.showCompleted)
            model.select(.tasks)
            #expect(!model.showCompleted)
            #expect(model.planner == saved)
        }
    }

    @Test func completingAStepPreservesOtherLinksAndPausedTimeDuringSearch() throws {
        try withWorkspace { model in
            var task = Todo("Publish", day: model.schedule.today)
            task.steps = [Step("校对")]
            let other = Todo("Review")
            let step = PlanID(taskID: task.id, stepID: task.steps[0].id)
            let review = PlanID(taskID: other.id)
            model.planner.items = [task, other]
            model.selectedTaskID = task.id
            model.query = "Publish"
            #expect(model.linkedTimerEntries.isEmpty)
            model.linkTimer(to: review)
            model.linkTimer(to: step)
            #expect(model.timer.submit("10 mins"))
            model.timer.toggle()
            let paused = model.timer.clock.phase
            model.toggle(try #require(model.planner.entry(for: step)))
            #expect(model.linkedTimerEntries.map(\.id) == [review])
            #expect(model.timer.clock.phase == paused)
            #expect(!model.showCompleted && model.query == "Publish")
            #expect(model.selectedTaskID == task.id && model.section == .today)
            model.toggle(other)
            #expect(model.linkedTimerEntries.isEmpty)
            #expect(model.timer.clock.phase == .ready)
        }
    }

    @Test func planningAStepSurvivesReorderingEditingCheckingAndTimerLinking() throws {
        try withWorkspace { model in
            let schedule = model.schedule
            let list = TaskList(name: "Studio")
            model.planner.lists = [list]
            var parent = Todo("Publish", listID: list.id)
            parent.steps = [Step("Draft"), Step("Check links")]
            let id = PlanID(taskID: parent.id, stepID: parent.steps[1].id)
            model.planner.items = [parent]
            model.select(.week)
            model.addExisting(id)
            #expect(model.planner.entries(in: .week, schedule: schedule).map(\.id) == [id])
            #expect(model.planner.entries(in: .today, schedule: schedule).isEmpty)
            #expect(model.planner.entry(for: id)?.day(in: schedule.calendar) == nil)
            #expect(model.planner.entries(in: .list(list.id), schedule: schedule).count == 1)
            #expect(model.planner.entries(in: .tasks, schedule: schedule).count == 1)

            model.planner.items[0].moveStep(parent.steps[1].id, to: 0)
            model.planner.items[0].steps[0].title = "Verify URLs"
            #expect(model.moveWeekEntry(id, to: schedule.today))
            let row = try #require(model.planner.entries(in: .today, schedule: schedule).first)
            #expect(row.title == "Verify URLs")
            #expect(row.id == id)
            #expect(model.planner.entries(in: .week, schedule: schedule) == [row])
            #expect(row.task.day == nil)
            #expect(!row.task.addedToWeek(in: schedule))
            model.select(.today)
            model.selectedEntryID = row.id
            model.linkTimer(to: id)
            #expect(model.linkedTimerEntries == [row])
            #expect(model.section == .today)
            #expect(model.selectedRowID == id)
            #expect(model.selectedTaskID == parent.id)
            model.toggle(row)
            let checked = try #require(model.planner.entry(for: id))
            #expect(checked.isDone)
            #expect(checked.completedAt != nil)
            #expect(checked.task.steps.map(\.isDone) == [true, false])
            #expect(!checked.task.isDone)
            #expect(checked.task.listID == list.id)
            #expect(model.planner.items.count == 1)
            #expect(model.linkedTimerEntries.isEmpty)
            model.linkTimer(to: id)
            #expect(model.timer.clock.links.isEmpty)
            #expect(!model.showCompleted)
            model.toggle(checked)
            #expect(model.planner.entry(for: id)?.isDone == false)
            #expect(model.timer.clock.links.isEmpty)
            model.linkTimer(to: id)
            #expect(model.timer.clock.links == [id])
            model.planner.items[0].steps.removeFirst()
            model.checkVisibility(parent.id)
            #expect(model.timer.clock.links.isEmpty)
            #expect(model.selectedEntryID?.stepID == nil)
            model.toggle(row)
            model.plan(id, on: schedule.today)
            #expect(!model.moveWeekEntry(id, to: nil))
            #expect(model.planner.items[0].steps == [parent.steps[0]])
            #expect(model.planner.items[0].day == nil)
            #expect(model.planner.entries(in: .today, schedule: schedule).isEmpty)
        }
    }

    @Test func movingTimedStepsPreservesTheirClockAndDoesNotAffectTheRepeat() throws {
        try withWorkspace { model in
            let schedule = model.schedule
            let calendar = schedule.calendar
            let dates = WeekColumn.days(in: schedule).compactMap { $0 }
            var task = Todo("Report", day: dates[5])
            task.repeatEvery(.weekly, starting: schedule.today)
            let time = try #require(calendar.date(bySettingHour: 11, minute: 30, second: 0,
                                                 of: dates[0].start(in: calendar)))
            task.steps = [Step("Verify", time: time), Step("Send")]
            let id = PlanID(taskID: task.id, stepID: task.steps[0].id)
            model.planner.items = [task]
            model.select(.week)
            #expect(!model.moveWeekEntry(id, to: nil))
            #expect(!model.moveWeekEntry(id, to: Day(schedule.week.end, in: calendar)))
            #expect(model.planner.items == [task])
            #expect(model.moveWeekEntry(id, to: dates[3]))
            let moved = try #require(model.planner.entry(for: id))
            #expect(moved.weekDay(in: schedule) == dates[3])
            #expect(moved.step?.time == calendar.date(byAdding: .day, value: 3, to: time))
            #expect(moved.task.day == dates[5])
            #expect(moved.task.rule == .weekly)
            model.planner.items[0].steps[0].setTime(nil, in: calendar)
            #expect(model.moveWeekEntry(id, to: nil))
            #expect(model.planner.entry(for: id)?.addedToWeek(in: schedule) == true)
            #expect(model.planner.items[0].steps[1] == task.steps[1])
        }
    }

    @Test func stepPlanLabelShowsOnlyTheMostSpecificSchedule() throws {
        try withWorkspace { model in
            let schedule = model.schedule
            let calendar = schedule.calendar
            var step = Step("Check links")
            #expect(StepPlanStatus(step: step, workspace: model).title == "Plan")

            step.setAddedToWeek(true, in: schedule)
            let weekly = StepPlanStatus(step: step, workspace: model)
            #expect(weekly.title == "This week")
            #expect(weekly.detail == nil)
            step.schedule(on: schedule.today, in: calendar)
            let today = StepPlanStatus(step: step, workspace: model)
            #expect(today.title == "Today")
            #expect(today.detail == nil)

            let clock = try #require(calendar.date(bySettingHour: 15, minute: 30, second: 0,
                                                   of: schedule.todayInterval.start))
            step.setTime(clock, in: calendar)
            let timed = StepPlanStatus(step: step, workspace: model)
            #expect(timed.title == clock.formatted(date: .omitted, time: .shortened))
            #expect(timed.detail == nil)
            #expect(timed.help.contains("Today"))
            step.setTime(nil, in: calendar)
            #expect(StepPlanStatus(step: step, workspace: model).title == "Today")
        }
    }

    @Test func stepPlanLabelKeepsDateAndTimeForAnExtraWeeklyEntry() throws {
        try withWorkspace { model in
            let schedule = model.schedule
            let otherDay = Day(schedule.week.end, in: schedule.calendar)
            var step = Step("Review", time: schedule.week.end)
            step.setAddedToWeek(true, in: schedule)
            let status = StepPlanStatus(step: step, workspace: model)
            #expect(status.title == model.label(otherDay, relative: false))
            #expect(status.detail == schedule.week.end.formatted(date: .omitted, time: .shortened))
            #expect(status.help.contains("This week"))
            step.setAddedToWeek(false, in: schedule)
            let dated = StepPlanStatus(step: step, workspace: model)
            #expect(dated.title == status.title)
            #expect(dated.detail == status.detail)
            #expect(!dated.help.contains("This week"))
        }
    }

    @Test func addingAStepDirectlyToTodayCanBeUndoneWithoutMovingItsParent() throws {
        try withWorkspace { model in
            let schedule = model.schedule
            let otherDate = Day(schedule.week.end, in: schedule.calendar)
            var task = Todo("Report", day: otherDate)
            task.steps = [Step("Find data"), Step("Review")]
            let id = PlanID(taskID: task.id, stepID: task.steps[0].id)
            model.planner.items = [task]
            model.select(.today)
            model.addExisting(id)
            #expect(model.planner.entries(in: .week, schedule: schedule).map(\.id) == [id])
            #expect(model.planner.entries(in: .today, schedule: schedule).map(\.id) == [id])
            model.plan(id, on: nil)
            #expect(model.planner.items == [task])
            model.setWeek(id, added: true)
            model.setWeek(id, added: false)
            #expect(model.planner.items == [task])
        }
    }
}
