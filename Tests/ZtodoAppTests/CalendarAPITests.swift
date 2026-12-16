import CryptoKit
import Foundation
import Testing
import os
@testable import Ztodo

private final class MemoryTokens: RefreshTokenStore {
    private let values = OSAllocatedUnfairLock(initialState: [String: String]())

    func read(_ id: String) throws -> String {
        guard let token = values.withLock({ $0[id] }) else { throw CalendarAccessError.signIn }
        return token
    }

    func save(_ token: String, for id: String) { values.withLock { $0[id] = token } }
    func remove(_ id: String) { values.withLock { $0[id] = nil } }
}

private actor ScriptedHTTP: CalendarTransport {
    private var responses: [(Int, String)]
    private(set) var requests = [URLRequest]()

    init(_ responses: [(Int, String)]) { self.responses = responses }

    func send(_ request: URLRequest) throws -> (Data, Int) {
        requests.append(request)
        guard !responses.isEmpty else {
            Issue.record("Unexpected HTTP request")
            throw CalendarAccessError.invalidResponse
        }
        let (status, body) = responses.removeFirst()
        return (Data(body.utf8), status)
    }
}

// Model a response that arrives even though the account was disconnected in the meantime.
private actor DelayedRefresh: CalendarTransport {
    private var waiter: CheckedContinuation<Void, Never>?
    private var response: CheckedContinuation<Void, Never>?

    func waitForRequest() async {
        if response == nil { await withCheckedContinuation { waiter = $0 } }
    }

    func finish() { response?.resume() }

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        guard request.url == CalendarProvider.outlook.tokenURL else {
            Issue.record("Disconnected account sent a calendar request")
            throw CalendarAccessError.signIn
        }
        await withCheckedContinuation { continuation in
            response = continuation
            waiter?.resume()
        }
        return (Data(granted.utf8), 200)
    }
}

private func parameter(_ name: String, in url: URL?) -> String? {
    guard let url else { return nil }
    return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
}

private func field(_ name: String, in request: URLRequest) -> String? {
    let form = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
    return parameter(name, in: URL(string: "https://example.com/?" + form))
}

private func callback(_ login: CalendarLogin, code: String = "a%2Bb%3D%26c") throws -> URL {
    let state = try #require(parameter("state", in: login.url))
    let redirect = try #require(parameter("redirect_uri", in: login.url))
    return try #require(URL(string: "\(redirect)?state=\(state)&code=\(code)"))
}

private let googleClient = "123-abc.apps.googleusercontent.com"
private let microsoftClient = "00000000-1234-1234-1234-123456789012"
private let interval = DateInterval(start: Date(timeIntervalSince1970: 1_800_000_000), duration: 604800)
private let granted = #"{"access_token":"access","refresh_token":"refresh","expires_in":3600}"#
private let profile = #"{"sub":"user1","email":"calendar@example.com"}"#

struct CalendarAPITests {
    @Test(arguments: CalendarProvider.allCases)
    func authorizationIsBoundToClientCallbackAndPKCE(_ provider: CalendarProvider) throws {
        let google = provider == .google
        let id = google ? googleClient : microsoftClient
        let login = try CalendarLogin(provider: provider, clientID: id)
        let url = login.url
        #expect(url.host == (google ? "accounts.google.com" : "login.microsoftonline.com"))
        #expect(parameter("response_type", in: url) == "code")
        #expect(parameter("code_challenge_method", in: url) == "S256")
        #expect(parameter("client_id", in: url) == id)
        let redirect = try #require(parameter("redirect_uri", in: url))
        #expect(redirect == (google ? "com.googleusercontent.apps.123-abc:/oauth2callback" : "msauth.studio.z08.ztodo://auth"))
        let scope = try #require(parameter("scope", in: url))
        #expect(provider.calendarScopes.allSatisfy { scope.contains($0) })
        #expect(google ? parameter("access_type", in: url) == "offline" : scope.contains("offline_access"))
        let response = try callback(login)
        let exchange = try login.exchangeRequest(callback: response)
        #expect(exchange.url == provider.tokenURL)
        #expect(exchange.httpMethod == "POST")
        #expect(field("redirect_uri", in: exchange) == redirect)
        #expect(field("client_secret", in: exchange) == nil)
        #expect(field("code", in: exchange) == "a+b=&c")
        let verifier = try #require(field("code_verifier", in: exchange))
        let hash = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "=", with: "")
        #expect(hash == parameter("code_challenge", in: url))
        #expect(url.absoluteString.contains(verifier) == false)
        let other = try CalendarLogin(provider: provider, clientID: id)
        let state = try #require(parameter("state", in: url))
        if !google {
            let normalized = try #require(URL(string: "\(redirect)/?state=\(state)&code=ok"))
            #expect(try field("code", in: login.exchangeRequest(callback: normalized)) == "ok")
            #expect(provider.hasCalendarAccess("openid profile Calendars.ReadWrite"))
            #expect(!provider.hasCalendarAccess("openid Calendars.Read"))
        }
        for invalid in [try callback(other), URL(string: "\(redirect)/wrong?state=\(state)&code=x")!,
                        URL(string: "\(redirect)?code=x")!, URL(string: "\(redirect)?state=\(state)&state=other&code=x")!] {
            #expect(throws: CalendarAccessError.callback) { try login.exchangeRequest(callback: invalid) }
        }
        #expect(throws: CalendarAccessError.denied) {
            try login.exchangeRequest(callback: URL(string: "\(redirect)?state=\(state)&error=access_denied")!)
        }
    }

    @Test func googleLoginPagesEventsAndDisconnect() async throws {
        let transport = ScriptedHTTP([
            (200, granted), (200, profile),
            (200, #"{"items":[{"id":"abc#x/y@group","summary":"Work","accessRole":"writer"}],"nextPageToken":"a+b/c="}"#),
            (200, #"{"items":[{"id":"2","summary":"Shared","accessRole":"reader"}]}"#),
            (200, #"""
            {"items":[
              {"id":"skip","status":"cancelled"},
              {"id":"one","summary":"All day","start":{"date":"2027-01-16"},"end":{"date":"2027-01-17"}}
            ],"nextPageToken":"two"}
            """#),
            (200, #"""
            {"items":[{"id":"two","start":{"dateTime":"2027-01-16T16:00:01.000+08:00"},
              "end":{"dateTime":"2027-01-16T17:00:01+08:00"}}]}
            """#),
            (200, "{}")
        ])
        let tokens = MemoryTokens()
        let client = CalendarClient(transport: transport, keychain: tokens)
        let login = try CalendarLogin(provider: .google, clientID: googleClient)
        let account = try await client.connect(login, callback: callback(login))
        #expect(account.name == "calendar@example.com")
        #expect(try tokens.read(account.id) == "refresh")
        let calendars = try await client.calendars(for: account)
        try #require(calendars.count == 2)
        #expect(calendars.map(\.writable) == [true, false])
        let events = try await client.events(in: calendars[0], interval: interval)
        try #require(events.count == 2)
        #expect(events[0].allDay)
        #expect(events[0].start == Calendar.current.startOfDay(for: events[0].start))
        #expect(!events[1].allDay)
        #expect(events[1].start.ISO8601Format() == "2027-01-16T08:00:01Z")
        let draft = EventDraft(title: "Title", date: interval.start, allDay: false, calendar: .current)
        try await client.add(draft, to: calendars[0])
        await #expect(throws: CalendarAccessError.unavailable) { try await client.add(draft, to: calendars[1]) }
        let requests = await transport.requests
        try #require(requests.count == 7)
        #expect(requests[1].url == CalendarProvider.google.userInfoURL)
        #expect(requests.dropFirst().allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer access" })
        #expect(parameter("pageToken", in: requests[3].url) == "a+b/c=")
        #expect(requests[3].url?.absoluteString.contains("a%2Bb") == true)
        #expect(parameter("singleEvents", in: requests[4].url) == "true")
        #expect(parameter("timeMin", in: requests[4].url) == interval.start.ISO8601Format())
        #expect(parameter("pageToken", in: requests[5].url) == "two")
        #expect(requests[6].httpMethod == "POST")
        #expect(requests[6].url?.absoluteString.hasSuffix("/calendars/abc%23x%2Fy@group/events") == true)
        try await client.disconnect(account)
        await #expect(throws: CalendarAccessError.signIn) { try await client.calendars(for: account) }
    }

    @Test func graphRefreshRotationCalendarViewAndWrite() async throws {
        let transport = ScriptedHTTP([
            (200, granted), (200, profile), (401, "{}"),
            (200, #"{"access_token":"second","refresh_token":"rotated","expires_in":3600}"#),
            (200, #"{"value":[{"id":"a=","name":"Office","canEdit":true}],"@odata.nextLink":"https://graph.microsoft.com/v1.0/me/calendars?$skip=1"}"#),
            (200, #"{"value":[{"id":"b","name":"Team","canEdit":false}]}"#),
            (200, #"""
            {"value":[
              {"id":"1","subject":"Call","start":{"dateTime":"2027-01-16T01:02:03.1234567","timeZone":"UTC"},
               "end":{"dateTime":"2027-01-16T01:32:03.1234567","timeZone":"UTC"}},
              {"id":"2","isAllDay":true,"start":{"dateTime":"2027-01-16T00:00:00.0000000"},
               "end":{"dateTime":"2027-01-17T00:00:00.0000000"}},
              {"id":"3","isCancelled":true}
            ]}
            """#), (201, "{}")
        ])
        let tokens = MemoryTokens()
        let client = CalendarClient(transport: transport, keychain: tokens)
        let login = try CalendarLogin(provider: .outlook, clientID: microsoftClient)
        let account = try await client.connect(login, callback: callback(login))
        let calendars = try await client.calendars(for: account)
        try #require(calendars.count == 2)
        #expect(calendars.map(\.writable) == [true, false])
        #expect(try tokens.read(account.id) == "rotated")
        let events = try await client.events(in: calendars[0], interval: interval)
        try #require(events.count == 2)
        #expect(events[0].start.ISO8601Format() == "2027-01-16T01:02:03Z")
        #expect(events[1].allDay)
        #expect(events[1].start.ISO8601Format(.init(timeZone: .current).year().month().day()) == "2027-01-16")
        let draft = EventDraft(title: "Task", date: interval.start, allDay: true, calendar: .current)
        try await client.add(draft, to: calendars[0])
        let requests = await transport.requests
        try #require(requests.count == 8)
        #expect(field("grant_type", in: requests[3]) == "refresh_token")
        #expect(field("refresh_token", in: requests[3]) == "refresh")
        #expect(requests[4].value(forHTTPHeaderField: "Authorization") == "Bearer second")
        #expect(requests[6].url?.path == "/v1.0/me/calendars/a=/calendarView")
        #expect(parameter("endDateTime", in: requests[6].url) == interval.end.ISO8601Format())
        #expect(requests[7].httpMethod == "POST")
        #expect(requests[7].url?.path == "/v1.0/me/calendars/a=/events")
    }

    @Test func untrustedGraphPaginationNeverReceivesCredentials() async throws {
        let transport = ScriptedHTTP([
            (200, granted), (200, #"{"value":[],"@odata.nextLink":"https://example.org/trap"}"#)
        ])
        let tokens = MemoryTokens()
        let account = CalendarAccount(provider: .outlook, clientID: microsoftClient, subject: "1", name: "Test")
        tokens.save("previous", for: account.id)
        let client = CalendarClient(transport: transport, keychain: tokens)
        await #expect(throws: CalendarAccessError.invalidResponse) { try await client.calendars(for: account) }
        #expect(await transport.requests.count == 2)
    }

    @Test func disconnectDuringRefreshCannotRestoreCredentials() async throws {
        let transport = DelayedRefresh()
        let tokens = MemoryTokens()
        let account = CalendarAccount(provider: .outlook, clientID: microsoftClient, subject: "1", name: "Test")
        tokens.save("previous", for: account.id)
        let client = CalendarClient(transport: transport, keychain: tokens)
        let read = Task { try await client.calendars(for: account) }
        await transport.waitForRequest()
        try await client.disconnect(account)
        await transport.finish()
        await #expect(throws: CancellationError.self) { try await read.value }
        #expect(throws: CalendarAccessError.signIn) { try tokens.read(account.id) }
    }

    @Test func missingCalendarGrantAndRevokedRefreshStayDisconnected() async throws {
        let transport = ScriptedHTTP([
            (200, #"{"access_token":"access","refresh_token":"refresh","scope":"openid email","expires_in":3600}"#),
            (400, #"{"error":"invalid_grant"}"#)
        ])
        let tokens = MemoryTokens()
        let client = CalendarClient(transport: transport, keychain: tokens)
        let login = try CalendarLogin(provider: .google, clientID: googleClient)
        await #expect(throws: CalendarAccessError.denied) { try await client.connect(login, callback: callback(login)) }
        let account = CalendarAccount(provider: .google, clientID: googleClient, subject: "1", name: "Test")
        tokens.save("revoked", for: account.id)
        await #expect(throws: CalendarAccessError.signIn) { try await client.calendars(for: account) }
        #expect(await transport.requests.count == 2)
    }

    @Test(arguments: CalendarProvider.allCases)
    func exportsOnlyConfirmedFieldsAndPreservesLocalDays(_ provider: CalendarProvider) throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let date = try Date("2026-03-09T03:15:00Z", strategy: .iso8601)
        for allDay in [true, false] {
            let draft = EventDraft(title: "Test", date: date, allDay: allDay, calendar: cal)
            let payload = try #require(JSONSerialization.jsonObject(with: draft.body(for: provider)) as? [String: Any])
            let start = try #require(payload["start"] as? [String: String])
            let end = try #require(payload["end"] as? [String: String])
            if provider == .google {
                #expect(Set(payload.keys) == ["summary", "start", "end"])
                #expect(start == (allDay ? ["date": "2026-03-08"] : ["dateTime": "2026-03-09T03:15:00Z"]))
                #expect(end == (allDay ? ["date": "2026-03-09"] : ["dateTime": "2026-03-09T03:45:00Z"]))
            } else {
                #expect(Set(payload.keys) == ["subject", "isAllDay", "transactionId", "start", "end"])
                #expect(payload["isAllDay"] as? Bool == allDay)
                #expect(start["timeZone"] == (allDay ? "America/Los_Angeles" : "UTC"))
                #expect(start["dateTime"] == (allDay ? "2026-03-08T00:00:00" : "2026-03-09T03:15:00"))
                #expect(end["dateTime"] == (allDay ? "2026-03-09T00:00:00" : "2026-03-09T03:45:00"))
            }
        }
    }
}
