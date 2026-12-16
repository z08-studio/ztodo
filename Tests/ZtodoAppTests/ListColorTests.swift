import Foundation
import Testing
import ZtodoCore
@testable import Ztodo

struct ListColorTests {
    @Test @MainActor func legacyListsKeepTheirIdentityAndColorsAcrossEdits() throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = Storage(url: directory.appending(path: "old.json"))
        let first = UUID(), second = UUID()
        let legacy = """
        {"items":[],"lists":[{"id":"\(first)","name":"Studio"},{"id":"\(second)","name":"Reading"}]}
        """
        try Data(legacy.utf8).write(to: storage.url)
        let defaults = try #require(UserDefaults(suiteName: first.uuidString))
        defer { defaults.removePersistentDomain(forName: first.uuidString) }
        let workspace = Workspace(storage: storage, timer: CountdownModel(defaults: defaults))
        #expect(workspace.loadError == nil)
        #expect(workspace.planner.lists.map(\.id) == [first, second])
        let original = workspace.planner.lists[1].tint
        #expect(workspace.planner.lists[0].tint != original)
        #expect(workspace.flush())
        #expect(try Data(contentsOf: storage.url) == Data(legacy.utf8))

        workspace.planner.removeList(first)
        workspace.planner.lists[0].name = "Books"
        #expect(workspace.planner.lists[0].tint == original)
        workspace.planner.lists[0].colorName = ListColor.pink.rawValue
        #expect(workspace.flush())
        let saved = try storage.load()
        #expect(saved.lists == [TaskList(id: second, name: "Books", colorName: "pink")])
    }

    @Test func suggestionsDistributeColorsAndRespectExistingChoices() {
        var planner = Planner()
        planner.lists = [TaskList(name: "Work", colorName: "violet"), TaskList(name: "Travel", colorName: "future")]
        planner.lists += (0..<15).map { TaskList(name: "List \($0)") }
        planner.assignMissingListColors()
        #expect(planner.lists[0].tint == .violet)
        #expect(planner.lists[1].colorName == "future")
        let named = planner.lists.compactMap { $0.colorName.flatMap(ListColor.init(rawValue:)) }
        for color in ListColor.allCases {
            #expect(named.filter { $0 == color }.count == 2)
        }
        let existing = planner
        planner.assignMissingListColors()
        #expect(planner == existing)
        planner.lists.removeFirst()
        #expect(ListColor.suggested(for: planner.lists) == .violet)
    }
}
