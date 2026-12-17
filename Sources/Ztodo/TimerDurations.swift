import Foundation
import ZtodoCore

/// A small rolling history lets new routines displace old favorites. Store
/// seconds only, with the most recent choice first to break frequency ties.
struct TimerDurations {
    static let capacity = 50
    private static let presets = [10, 30, 45, 60].map { $0 * 60 }
    static let breakPresets = [5, 10, 15, 20].map { $0 * 60 }
    private(set) var recent: [Int]

    init(recent: [Int] = []) {
        self.recent = Array(recent.lazy.filter { (1...Countdown.limit).contains($0) }.prefix(Self.capacity))
    }

    mutating func record(_ seconds: Int) {
        guard (1...Countdown.limit).contains(seconds) else { return }
        recent.insert(seconds, at: 0)
        if recent.count > Self.capacity { recent.removeLast() }
    }

    mutating func forget(_ seconds: Int) {
        recent.removeAll { $0 == seconds }
    }

    var recentChoices: [Int] {
        var seen = Set<Int>()
        return recent.filter { seen.insert($0).inserted }
    }

    var quick: [Int] {
        let counts = recent.reduce(into: [Int: Int]()) { $0[$1, default: 0] += 1 }
        // A stable sort puts the most recent of equally popular choices first.
        let favorites = recentChoices.sorted { counts[$0, default: 0] > counts[$1, default: 0] }
        let fallback = Self.presets.filter { counts[$0] == nil }
        return Array((favorites + fallback).prefix(Self.presets.count))
    }

    static func label(_ seconds: Int) -> String {
        guard seconds.isMultiple(of: 60) else { return Countdown.display(seconds) }
        return "\(seconds / 60)m"
    }

    static func spoken(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }
}
