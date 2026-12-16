import Foundation
import Testing
import ZtodoCore
@testable import Ztodo

/// Each test gets its own directory and settings, shared across simulated launches.
final class WorkspaceFixture {
    private let directory: URL
    let defaults: UserDefaults
    let storage: Storage

    init() throws {
        let name = UUID().uuidString
        directory = URL.temporaryDirectory.appending(path: name)
        defaults = try #require(UserDefaults(suiteName: name))
        storage = Storage(url: directory.appending(path: "tasks.json"))
    }

    deinit {
        defaults.removePersistentDomain(forName: directory.lastPathComponent)
        try? FileManager.default.removeItem(at: directory)
    }

    @MainActor func makeTimer(at now: Date = Date()) -> CountdownModel {
        CountdownModel(defaults: defaults, now: now)
    }

    @MainActor func launch(timer: CountdownModel? = nil) -> Workspace {
        Workspace(storage: storage, timer: timer ?? makeTimer(), defaults: defaults)
    }
}
