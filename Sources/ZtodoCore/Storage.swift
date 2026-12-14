import Foundation

public struct Storage: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func load() throws -> Planner {
        do {
            let planner = try JSONDecoder().decode(Planner.self, from: Data(contentsOf: url))
            let lists = Set(planner.lists.map(\.id))
            guard lists.count == planner.lists.count,
                  Set(planner.items.map(\.id)).count == planner.items.count,
                  planner.items.allSatisfy({ item in
                      (item.listID.map(lists.contains) ?? true)
                          && Set(item.steps.map(\.id)).count == item.steps.count
                  }) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return planner
        } catch CocoaError.fileReadNoSuchFile {
            return Planner()
        }
    }

    public func save(_ planner: Planner) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(planner)
        try data.write(to: url, options: .atomic)
    }
}

public enum WindowLayout {
    public static let minimum = CGSize(width: 720, height: 360)

    public static func defaultSize(visible: CGSize) -> CGSize {
        func size(_ available: CGFloat, minimum: CGFloat) -> CGFloat {
            let usable = max(1, available.rounded() - 24)
            return min(usable, max(minimum, (usable * 0.60).rounded()))
        }
        return CGSize(width: size(visible.width, minimum: minimum.width),
                      height: size(max(minimum.height, visible.height - 48), minimum: minimum.height))
    }
}
