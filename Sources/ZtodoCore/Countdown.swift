import Foundation

public typealias CountdownLink = PlanID

public struct Countdown: Codable, Equatable, Sendable {
    public enum Phase: Codable, Equatable, Sendable {
        case ready
        case running(until: Date)
        case paused(remaining: TimeInterval)
        case finished
    }

    public static let limit = 99 * 3600 + 59 * 60 + 59
    public static let linkLimit = 3
    public private(set) var duration = 30 * 60
    // Only a chosen interval can be reused as a suggestion. A deadline's
    // distance from the current time is incidental, even after a relaunch.
    private var isInterval = true
    public var selectedInterval: Int? { isInterval && adjustedDuration == nil ? duration : nil }
    // Extend the progress scale for this run without changing the duration restored by Reset.
    private var adjustedDuration: Int?
    public var sessionDuration: Int { adjustedDuration ?? duration }
    public private(set) var phase = Phase.ready
    public private(set) var links: [CountdownLink] = []
    public var linksFull: Bool { links.count >= Self.linkLimit }

    public init() {}

    private enum CodingKeys: CodingKey { case duration, isInterval, adjustedDuration, phase, links }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        duration = try values.decode(Int.self, forKey: .duration)
        isInterval = try values.decodeIfPresent(Bool.self, forKey: .isInterval) ?? (duration % 60 == 0)
        adjustedDuration = try values.decodeIfPresent(Int.self, forKey: .adjustedDuration)
        phase = try values.decode(Phase.self, forKey: .phase)
        // Older versions kept the previous run's links even at zero.
        guard phase != .finished else { return }
        if let saved = try values.decodeIfPresent([CountdownLink].self, forKey: .links) {
            // Older versions allowed unlimited links. Keep the first distinct selections in order.
            for id in saved {
                addLink(id)
                if linksFull { break }
            }
        } else {
            // Older countdowns stored a single optional task or step.
            enum LegacyKey: CodingKey { case link }
            let previous = try decoder.container(keyedBy: LegacyKey.self)
            if let link = try previous.decodeIfPresent(CountdownLink.self, forKey: .link) {
                links = [link]
            }
        }
    }

    /// An already linked step can still start its scheduled countdown when all slots are taken.
    public func canLink(_ id: CountdownLink) -> Bool {
        !linksFull || links.contains(id)
    }

    @discardableResult public mutating func addLink(_ id: CountdownLink) -> Bool {
        guard !linksFull, !links.contains(id) else { return false }
        // A new selection after the alert prepares the next run without starting it.
        if phase == .finished { reset() }
        links.append(id)
        return true
    }

    @discardableResult public mutating func removeLinks(where shouldRemove: (CountdownLink) -> Bool) -> Bool {
        let count = links.count
        links.removeAll(where: shouldRemove)
        return links.count != count
    }

    public var deadline: Date? {
        if case .running(let until) = phase { return until }
        return nil
    }

    public func remaining(at now: Date) -> TimeInterval {
        switch phase {
        case .ready: Double(duration)
        case .running(let until): max(0, until.timeIntervalSince(now))
        case .paused(let remaining): remaining
        case .finished: 0
        }
    }

    public func seconds(at now: Date) -> Int {
        Int(ceil(min(Double(Self.limit), remaining(at: now))))
    }

    public static func display(_ seconds: Int) -> String {
        let clock = String(format: "%02d:%02d", seconds / 60 % 60, seconds % 60)
        return seconds >= 3600 ? String(format: "%d:", seconds / 3600) + clock : clock
    }

    public mutating func toggle(at now: Date) {
        switch phase {
        case .ready, .finished:
            adjustedDuration = nil
            phase = .running(until: now.addingTimeInterval(Double(duration)))
        case .running(let end):
            if !finishIfDue(at: now) { phase = .paused(remaining: end.timeIntervalSince(now)) }
        case .paused(let remaining):
            phase = .running(until: now.addingTimeInterval(remaining))
        }
    }

    public mutating func reset() {
        adjustedDuration = nil
        phase = .ready
    }

    // Only the transition to finished should alert. Delayed ticks never extend a countdown.
    @discardableResult
    public mutating func finishIfDue(at now: Date) -> Bool {
        guard let deadline, now >= deadline else { return false }
        phase = .finished
        links.removeAll()
        return true
    }

    public mutating func set(until target: Date, at now: Date, start: Bool) -> Bool {
        let interval = target.timeIntervalSince(now)
        guard interval > 0, interval <= Double(Self.limit) else { return false }
        finishIfDue(at: now)
        duration = Int(ceil(interval))
        isInterval = false
        adjustedDuration = nil
        phase = start ? .running(until: target) : .ready
        return true
    }

    /// Text entry accepts whole minutes only. Presets can still replay exact saved intervals.
    @discardableResult
    public mutating func set(_ input: String, at now: Date, start: Bool) -> Bool {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = text.wholeMatch(of: /(\+?)([0-9]+) ?mins/),
              let minutes = Int(match.2), (1...(Self.limit / 60)).contains(minutes) else { return false }
        if match.1.isEmpty {
            return set(seconds: minutes * 60, at: now, start: start)
        }
        return extend(by: minutes * 60, at: now, start: start)
    }

    public mutating func set(seconds: Int, at now: Date, start: Bool) -> Bool {
        guard (1...Self.limit).contains(seconds) else { return false }
        finishIfDue(at: now)
        adjustedDuration = nil
        duration = seconds
        isInterval = true
        phase = start ? .running(until: now.addingTimeInterval(Double(seconds))) : .ready
        return true
    }

    public mutating func extend(by seconds: Int, at now: Date, start: Bool) -> Bool {
        let revised = remaining(at: now) + Double(seconds)
        guard seconds > 0, revised <= Double(Self.limit) else { return false }
        finishIfDue(at: now)
        switch phase {
        case .running, .paused:
            adjustedDuration = max(Int(ceil(revised)), sessionDuration + seconds)
            phase = deadline == nil ? .paused(remaining: revised) : .running(until: now.addingTimeInterval(revised))
        case .ready:
            duration = Int(revised)
            isInterval = false
        case .finished:
            adjustedDuration = nil
            duration = seconds
            isInterval = false
            phase = start ? .running(until: now.addingTimeInterval(revised)) : .ready
        }
        return true
    }
}
