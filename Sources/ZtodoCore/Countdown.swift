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
    // At zero the session can still be extended, but its rows lose their highlights.
    public private(set) var sessionLinks: [CountdownLink] = []
    public var links: [CountdownLink] { phase == .finished ? [] : sessionLinks }
    public var linksFull: Bool { links.count >= Self.linkLimit }

    public init() {}

    private enum CodingKeys: CodingKey {
        case duration, isInterval, adjustedDuration, phase, links, resumableLinks
        case link // Legacy single selection
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(duration, forKey: .duration)
        try values.encode(isInterval, forKey: .isInterval)
        try values.encodeIfPresent(adjustedDuration, forKey: .adjustedDuration)
        try values.encode(phase, forKey: .phase)
        try values.encode(links, forKey: .links)
        if phase == .finished { try values.encode(sessionLinks, forKey: .resumableLinks) }
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        duration = try values.decode(Int.self, forKey: .duration)
        isInterval = try values.decodeIfPresent(Bool.self, forKey: .isInterval) ?? (duration % 60 == 0)
        adjustedDuration = try values.decodeIfPresent(Int.self, forKey: .adjustedDuration)
        phase = try values.decode(Phase.self, forKey: .phase)
        // Ignore stale active links in a finished countdown from an older version.
        let key: CodingKeys = phase == .finished ? .resumableLinks : .links
        if let saved = try values.decodeIfPresent([CountdownLink].self, forKey: key) {
            // Older versions allowed unlimited links. Keep the first distinct selections in order.
            for id in saved where !sessionLinks.contains(id) {
                sessionLinks.append(id)
                if sessionLinks.count == Self.linkLimit { break }
            }
        } else if phase != .finished, let link = try values.decodeIfPresent(CountdownLink.self, forKey: .link) {
            sessionLinks = [link]
        }
    }

    public func canLink(_ id: CountdownLink) -> Bool {
        !linksFull || links.contains(id)
    }

    @discardableResult public mutating func addLink(_ id: CountdownLink) -> Bool {
        guard !linksFull, !links.contains(id) else { return false }
        // A new selection after the alert prepares the next run without starting it.
        if phase == .finished { reset() }
        sessionLinks.append(id)
        return true
    }

    @discardableResult public mutating func removeLinks(where shouldRemove: (CountdownLink) -> Bool) -> Bool {
        let count = sessionLinks.count
        sessionLinks.removeAll(where: shouldRemove)
        return sessionLinks.count != count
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
            prepare(seconds: duration, interval: isInterval, deadline: now.addingTimeInterval(Double(duration)))
        case .running(let end):
            if !finishIfDue(at: now) { phase = .paused(remaining: end.timeIntervalSince(now)) }
        case .paused(let remaining):
            phase = .running(until: now.addingTimeInterval(remaining))
        }
    }

    public mutating func reset() {
        adjustedDuration = nil
        phase = .ready
        sessionLinks.removeAll()
    }

    // Only the transition to finished should alert. Delayed ticks never extend a countdown.
    @discardableResult
    public mutating func finishIfDue(at now: Date) -> Bool {
        guard let deadline, now >= deadline else { return false }
        phase = .finished
        return true
    }

    public mutating func set(until target: Date, at now: Date, start: Bool) -> Bool {
        let interval = target.timeIntervalSince(now)
        guard interval > 0, interval <= Double(Self.limit) else { return false }
        prepare(seconds: Int(ceil(interval)), interval: false, deadline: start ? target : nil)
        return true
    }

    /// Text entry accepts whole minutes only. Presets can still replay exact saved intervals.
    @discardableResult
    public mutating func set(_ input: String, at now: Date, start: Bool) -> Bool {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = text.wholeMatch(of: /(\+?)([0-9]+)(?: ?mins)?/),
              let minutes = Int(match.2), (1...(Self.limit / 60)).contains(minutes) else { return false }
        if match.1.isEmpty {
            return set(seconds: minutes * 60, at: now, start: start)
        }
        return extend(by: minutes * 60, at: now, start: start)
    }

    public mutating func set(seconds: Int, at now: Date, start: Bool) -> Bool {
        guard (1...Self.limit).contains(seconds) else { return false }
        prepare(seconds: seconds, interval: true, deadline: start ? now.addingTimeInterval(Double(seconds)) : nil)
        return true
    }

    private mutating func prepare(seconds: Int, interval: Bool, deadline: Date?) {
        // Selections made before pressing Play belong to this first run.
        // Replacing a running, paused or expired countdown starts a new one.
        if phase != .ready { sessionLinks.removeAll() }
        adjustedDuration = nil
        duration = seconds
        isInterval = interval
        phase = deadline.map { .running(until: $0) } ?? .ready
    }

    public mutating func extend(by seconds: Int, at now: Date, start: Bool) -> Bool {
        let revised = remaining(at: now) + Double(seconds)
        guard seconds > 0, revised <= Double(Self.limit) else { return false }
        finishIfDue(at: now)
        switch phase {
        case .ready:
            duration = Int(revised)
            isInterval = false
        case .running, .paused, .finished:
            let run = deadline != nil || (phase == .finished && start)
            adjustedDuration = max(Int(ceil(revised)), sessionDuration + seconds)
            phase = run ? .running(until: now.addingTimeInterval(revised)) : .paused(remaining: revised)
        }
        return true
    }
}
