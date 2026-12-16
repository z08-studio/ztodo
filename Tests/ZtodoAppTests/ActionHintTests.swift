import Foundation
import Testing
import ZtodoCore
@testable import Ztodo

struct ActionHintTests {
    private let schedule = Schedule(now: Date(timeIntervalSince1970: 1_800_000_000), calendar: Calendar(identifier: .gregorian))

    @Test func bothSelectedPlanButtonsExplainTheSameRemoval() {
        let entry = PlanEntry(Todo("Plan", day: schedule.today))
        for destination in [SectionID.today, .week] {
            #expect(entry.planningHint(for: destination, schedule: schedule) == "Remove from Today and This Week")
        }
    }

    @Test func distinguishesAnyDayFromKeepingAnExistingDate() {
        let open = PlanEntry(Todo("Plan"))
        #expect(open.planningHint(for: .week, schedule: schedule).contains("Any day"))
        #expect(open.planningHint(for: .today, schedule: schedule) == "Add to Today")
        var future = Todo("Review", day: Day(schedule.week.end, in: schedule.calendar))
        #expect(PlanEntry(future).planningHint(for: .week, schedule: schedule).contains("Keep the existing date"))
        future.setAddedToWeek(true, in: schedule)
        let entry = PlanEntry(future)
        #expect(entry.planningHint(for: .week, schedule: schedule) == "Remove from This Week · Keep the existing date")
        #expect(entry.planningHint(for: .today, schedule: schedule) == "Move to Today")
    }

    @Test func warnsAboutTheAffectedItemBeforeConfirmation() {
        var task = Todo("Check in", day: schedule.today)
        task.repeatEvery(.daily, starting: schedule.today)
        let step = Step("Reply", time: schedule.todayInterval.start.addingTimeInterval(3600))
        task.steps = [step]
        #expect(PlanEntry(task).planningHint(for: .today, schedule: schedule).contains("turn off repeat"))
        let hint = PlanEntry(task, step: step).planningHint(for: .week, schedule: schedule)
        #expect(hint.contains("clear the step time"))
        #expect(!hint.contains("repeat"))
    }

    @Test func staysWithinAnOffsetDisplayAndFlipsAtTheBottom() {
        let display = CGRect(x: -1280, y: 30, width: 1280, height: 720)
        let size = CGSize(width: 230, height: 40)
        let low = CGRect(x: -1278, y: 32, width: 24, height: 24)
        let high = CGRect(x: -27, y: 720, width: 24, height: 24)
        for target in [low, high] {
            let origin = HintPlacement.origin(for: size, near: target, within: display)
            let hint = CGRect(origin: origin, size: size)
            #expect(display.contains(hint))
            #expect(target == low ? hint.minY > target.maxY : hint.maxY < target.minY)
        }
    }
}
