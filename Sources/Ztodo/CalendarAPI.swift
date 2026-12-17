import CoreGraphics
import Foundation

private let googleAPI = URL(string: "https://www.googleapis.com/calendar/v3")!
private let outlookAPI = URL(string: "https://graph.microsoft.com/v1.0/me/calendars")!

private struct Page<Item: Decodable>: Decodable {
    let items: [Item]?
    let value: [Item]?
    let nextPageToken: String?
    let nextLink: String?

    enum CodingKeys: String, CodingKey {
        case items, value, nextPageToken
        case nextLink = "@odata.nextLink"
    }
}

extension CalendarClient {
    private func list<Item: Decodable>(_ url: URL, for account: CalendarAccount) async throws -> [Item] {
        var next: URL? = url
        var seen = Set<URL>()
        var results = [Item]()
        while let current = next {
            guard seen.insert(current).inserted else { throw CalendarAccessError.invalidResponse }
            let data = try await send(URLRequest(url: current), for: account)
            let page = try JSONDecoder().decode(Page<Item>.self, from: data)
            next = nil
            switch account.provider {
            case .google:
                results += page.items ?? []
                if let token = page.nextPageToken, !token.isEmpty {
                    var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)!
                    parts.queryItems?.append(.init(name: "pageToken", value: token))
                    parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
                    next = parts.url
                }
            case .outlook:
                guard let items = page.value else { throw CalendarAccessError.invalidResponse }
                results += items
                if let link = page.nextLink {
                    guard let url = URL(string: link) else { throw CalendarAccessError.invalidResponse }
                    next = url
                }
            }
        }
        return results
    }

    func calendars(for account: CalendarAccount) async throws -> [CalendarChoice] {
        let url: URL
        switch account.provider {
        case .google:
            url = googleAPI.appending(path: "users/me/calendarList").appending(queryItems: [
                .init(name: "minAccessRole", value: "reader"),
                .init(name: "fields", value: "nextPageToken,items(id,summary,summaryOverride,accessRole,backgroundColor)")
            ])
        case .outlook:
            url = outlookAPI.appending(queryItems: [.init(name: "$select", value: "id,name,canEdit,hexColor")])
        }
        let calendars: [RemoteCalendar] = try await list(url, for: account)
        return calendars.map { $0.choice(for: account) }
    }

    func events(in calendar: CalendarChoice, interval: DateInterval) async throws -> [AgendaEntry] {
        let url: URL
        switch calendar.account.provider {
        case .google:
            url = calendar.eventURL.appending(queryItems: [
                .init(name: "timeMin", value: interval.start.ISO8601Format()),
                .init(name: "timeMax", value: interval.end.ISO8601Format()),
                .init(name: "singleEvents", value: "true"),
                .init(name: "showDeleted", value: "false"),
                .init(name: "fields", value: "nextPageToken,items(id,status,summary,start,end)")
            ])
        case .outlook:
            url = outlookAPI.appending(component: calendar.remoteID).appending(path: "calendarView")
                .appending(queryItems: [
                    .init(name: "startDateTime", value: interval.start.ISO8601Format()),
                    .init(name: "endDateTime", value: interval.end.ISO8601Format()),
                    .init(name: "$select", value: "id,subject,start,end,isAllDay,isCancelled,originalStartTimeZone")
                ])
        }
        let events: [RemoteEvent] = try await list(url, for: calendar.account)
        return events.compactMap { $0.entry(in: calendar) }
    }

    func add(_ draft: EventDraft, to calendar: CalendarChoice) async throws {
        guard calendar.writable, calendar.account.canExport else { throw CalendarAccessError.unavailable }
        var request = URLRequest(url: calendar.eventURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try draft.body(for: calendar.account.provider)
        _ = try await send(request, for: calendar.account)
    }
}

private extension CalendarChoice {
    var eventURL: URL {
        let base = account.provider == .google ? googleAPI.appending(path: "calendars") : outlookAPI
        return base.appending(component: remoteID).appending(path: "events")
    }
}

private struct RemoteCalendar: Decodable {
    let id: String
    let summary, summaryOverride, accessRole, backgroundColor: String?
    let name, hexColor: String?
    let canEdit: Bool?

    func choice(for account: CalendarAccount) -> CalendarChoice {
        let google = account.provider == .google
        let label = google ? (summaryOverride ?? summary) : name
        let writable = google ? ["owner", "writer", "writerWithoutPrivateAccess"].contains(accessRole ?? "")
                              : canEdit == true
        let hex = (google ? backgroundColor : hexColor)?.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let rgb = hex.flatMap { $0.count == 6 ? UInt32($0, radix: 16) : nil } ?? (google ? 0x4285F4 : 0x0078D4)
        let color = CGColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                            blue: CGFloat(rgb & 255) / 255, alpha: 1)
        return CalendarChoice(account: account, remoteID: id, name: label ?? id, color: color, writable: writable)
    }
}

private struct RemoteEvent: Decodable {
    let id: String
    let start, end: Boundary?
    let summary, status, subject, originalStartTimeZone: String?
    let isAllDay, isCancelled: Bool?

    struct Boundary: Decodable {
        let date, dateTime: String?

        func instant(outlook: Bool, allDay: Bool, local: TimeZone, original: TimeZone?) -> Date? {
            let day = Date.ISO8601FormatStyle(timeZone: local).year().month().day()
            if let date { return try? Date(date, strategy: day) }
            guard var text = dateTime else { return nil }
            // Graph defaults to UTC without a suffix. Google returns RFC 3339 with an offset.
            if outlook && !text.hasSuffix("Z") { text += "Z" }
            let format = Date.ISO8601FormatStyle(includingFractionalSeconds: text.contains("."))
            guard let instant = try? Date(text, strategy: format) else { return nil }
            guard allDay else { return instant }

            // Graph can return a floating midnight or the UTC instant of the original midnight.
            let source = text.contains("T00:00:00") ? .gmt : (original ?? local)
            let date = instant.ISO8601Format(.init(timeZone: source).year().month().day())
            return try? Date(date, strategy: day)
        }
    }

    func entry(in calendar: CalendarChoice, local: TimeZone = .current) -> AgendaEntry? {
        guard status != "cancelled", isCancelled != true else { return nil }
        let outlook = calendar.account.provider == .outlook
        let allDay = outlook ? isAllDay == true : start?.date != nil
        let original = originalStartTimeZone.flatMap(TimeZone.init(identifier:))
        guard let start = start?.instant(outlook: outlook, allDay: allDay, local: local, original: original),
              let end = end?.instant(outlook: outlook, allDay: allDay, local: local, original: original),
              start <= end else { return nil }
        let title = (outlook ? subject : summary) ?? ""
        return AgendaEntry(id: "\(calendar.id):\(id)", title: title.isEmpty ? "Untitled event" : title,
                           start: start, end: end, allDay: allDay, calendar: calendar)
    }
}

extension EventDraft {
    func body(for provider: CalendarProvider) throws -> Data {
        func boundary(_ instant: Date) -> [String: String] {
            if allDay {
                let day = instant.ISO8601Format(.init(timeZone: timeZone).year().month().day())
                if provider == .google { return ["date": day] }
                return ["dateTime": day + "T00:00:00", "timeZone": timeZone.identifier]
            }
            let utc = instant.ISO8601Format()
            if provider == .google { return ["dateTime": utc] }
            return ["dateTime": String(utc.dropLast()), "timeZone": "UTC"]
        }
        var payload: [String: Any] = ["start": boundary(start), "end": boundary(end)]
        switch provider {
        case .google: payload["summary"] = title
        case .outlook:
            payload["subject"] = title
            payload["isAllDay"] = allDay
            payload["transactionId"] = id.uuidString
        }
        return try JSONSerialization.data(withJSONObject: payload)
    }
}
