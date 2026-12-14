import CoreGraphics
import Foundation
import Testing
import ZtodoCore
@testable import Ztodo

struct TaskPanelTests {
    @Test func columnsFitAtMinimumDefaultAndLargeWindowSizes() {
        for width: CGFloat in [688, 722, 818, 1000, 1758] {
            for collapsed in [true, false] {
                for preference: CGFloat in [0, 304, 390, 900] {
                    let columns = WorkspaceColumns(width: width, collapsed: collapsed, sidebar: 224, panel: preference)
                    #expect(columns.sidebar + columns.board + columns.panel == width)
                    #expect(columns.panel >= 304)
                    #expect(columns.board >= 240)
                    #expect(columns.sidebar >= (collapsed ? 44 : 144))
                    #expect(columns.panelLimits.contains(columns.panel))
                }
            }
        }
        let wide = WorkspaceColumns(width: 1100, collapsed: false, sidebar: 224, panel: 400)
        #expect(wide.panel == 400)
        let closed = WorkspaceColumns(width: 688, collapsed: false, sidebar: 224, panel: nil)
        #expect(closed.sidebar == 224)
        #expect(closed.board == 464)
        #expect(closed.panel == 0)
    }

    @Test @MainActor func selectionAndDraftAreBoundToTheirOwnTask() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = Workspace(storage: Storage(url: folder.appendingPathComponent("tasks.json")))
        let first = Todo("Plan", day: model.schedule.today)
        let second = Todo("Build", day: model.schedule.today)
        model.planner.items = [first, second]
        model.selectedTaskID = first.id
        model.stepDrafts[first.id] = "Unfinished step"
        model.selectedTaskID = second.id
        #expect(model.selectedTask == second)
        #expect(model.stepDrafts[second.id] == nil)
        model.selectedTaskID = first.id
        model.toggle(second)
        #expect(model.selectedTask == first)
        model.deleteTask(second.id)
        #expect(model.selectedTask == first)
        model.planner.items[0].schedule(on: nil)
        model.checkVisibility(first.id)
        #expect(model.selectedTaskID == first.id)
        model.select(.tasks)
        #expect(model.selectedTask == nil)
        model.selectedTaskID = first.id
        #expect(model.stepDrafts[first.id] == "Unfinished step")
        model.deleteTask(first.id)
        #expect(model.stepDrafts.isEmpty)
        #expect(model.selectedTaskID == nil)
        #expect(model.flush())
        #expect(try model.storage.load().items.isEmpty)
    }
}
