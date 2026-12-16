import Foundation
import ZtodoCore

/// A small rolling history lets new routines displace old favorites. Store
/// seconds only, with the most recent choice first to break frequency ties.
struct TimerDurations {
    static let capacity = 50
    static let presets = [5, 10, 15, 25, 30, 45, 60].map { $0 * 60 }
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

    var suggested: [Int] {
        var counts: [Int: Int] = [:]
        var order: [Int] = []
        for seconds in recent {
            if counts[seconds] == nil { order.append(seconds) }
            counts[seconds, default: 0] += 1
        }
        // Swift's stable sort keeps the most recent of equally popular choices first.
        return Array(order.sorted { counts[$0, default: 0] > counts[$1, default: 0] }.prefix(6))
    }

    var quick: [Int] {
        let favorites = suggested
        let fallback = [5, 15, 25, 45].map { $0 * 60 }.filter { !favorites.contains($0) }
        return Array((favorites + fallback).prefix(4))
    }

    var otherPresets: [Int] {
        let favorites = suggested
        return Self.presets.filter { !favorites.contains($0) }
    }

    static func label(_ seconds: Int) -> String {
        guard seconds.isMultiple(of: 60) else { return Countdown.display(seconds) }
        return seconds == 60 ? "1 min" : "\(seconds / 60) mins"
    }

    static func spoken(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }
}
