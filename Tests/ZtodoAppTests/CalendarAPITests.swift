import CoreGraphics
import CryptoKit
import Foundation
import Testing
import ZtodoCore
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
        let login = try CalendarLogin(.connect(provider), clientID: id)
        let url = login.url
        #expect(url.host == (google ? "accounts.google.com" : "login.microsoftonline.com"))
        #expect(parameter("response_type", in: url) == "code")
        #expect(parameter("code_challenge_method", in: url) == "S256")
        #expect(parameter("client_id", in: url) == id)
        let redirect = try #require(parameter("redirect_uri", in: url))
        #expect(redirect == (google ? "com.googleusercontent.apps.123-abc:/oauth2callback" : "msauth.studio.z08.ztodo://auth"))
        let scope = try #require(parameter("scope", in: url))
        let scopes = Set(scope.split(separator: " ").map(String.init))
        #expect(scopes.contains(google ? "https://www.googleapis.com/auth/calendar.events.readonly"
                                       : "https://graph.microsoft.com/Calendars.ReadBasic"))
        #expect(provider.hasCalendarAccess(scope))
        #expect(!provider.hasCalendarAccess(scope, forExport: true))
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
        let other = try CalendarLogin(.connect(provider), clientID: id)
        let state = try #require(parameter("state", in: url))
        if !google {
            let normalized = try #require(URL(string: "\(redirect)/?state=\(state)&code=ok"))
            #expect(try field("code", in: login.exchangeRequest(callback: normalized)) == "ok")
            #expect(provider.hasCalendarAccess("openid profile Calendars.ReadWrite"))
            #expect(provider.hasCalendarAccess("openid Calendars.Read"))
            #expect(!provider.hasCalendarAccess("openid Calendars.Read", forExport: true))
        }
        for invalid in [try callback(other), URL(string: "\(redirect)/wrong?state=\(state)&code=x")!,
                        URL(string: "\(redirect)?code=x")!, URL(string: "\(redirect)?state=\(state)&state=other&code=x")!] {
            #expect(throws: CalendarAccessError.callback) { try login.exchangeRequest(callback: invalid) }
        }
        #expect(throws: CalendarAccessError.denied) {
            try login.exchangeRequest(callback: URL(string: "\(redirect)?state=\(state)&error=access_denied")!)
        }
    }

    @Test(arguments: CalendarProvider.allCases)
    func exportRequiresFreshConsentForTheSameAccount(_ provider: CalendarProvider) async throws {
        let id = provider == .google ? googleClient : microsoftClient
        let read = try CalendarLogin(.connect(provider), clientID: id)
        let scopes = provider.calendarScopes(forExport: false).joined(separator: " ")
        let readOnly = #"{"access_token":"access","refresh_token":"old","scope":"\#(scopes)","expires_in":3600}"#
        let transport = ScriptedHTTP([
            (200, readOnly), (200, profile), (200, readOnly),
            (200, granted), (200, #"{"sub":"someone-else"}"#),
            (200, granted), (200, profile)
        ])
        let tokens = MemoryTokens()
        let client = CalendarClient(transport: transport, keychain: tokens)
        let account = try await client.connect(read, callback: callback(read))
        #expect(!account.canExport)
        let choice = CalendarChoice(account: account, remoteID: "a", name: "Owner",
                                    color: CGColor(gray: 1, alpha: 1), writable: true)
        let draft = EventDraft(title: "Title", date: interval.start, allDay: false, calendar: .current)
        await #expect(throws: CalendarAccessError.unavailable) { try await client.add(draft, to: choice) }
        let export = try CalendarLogin(.export(account))
        let requested = try #require(parameter("scope", in: export.url))
        #expect(provider.hasCalendarAccess(requested, forExport: true))
        await #expect(throws: CalendarAccessError.denied) { try await client.connect(export, callback: callback(export)) }
        await #expect(throws: CalendarAccessError.wrongAccount) { try await client.connect(export, callback: callback(export)) }
        #expect(try tokens.read(account.id) == "old")
        let other = CalendarAccount(provider: provider, clientID: id, subject: "someone-else", name: "")
        #expect(throws: CalendarAccessError.signIn) { try tokens.read(other.id) }
        let upgraded = try await client.connect(export, callback: callback(export))
        #expect(account.id == upgraded.id)
        #expect(upgraded.canExport)
        #expect(try tokens.read(account.id) == "refresh")
        #expect(await transport.requests.allSatisfy { $0.url?.path.hasSuffix("/events") == false })
    }

    @Test(arguments: CalendarProvider.allCases)
    func reconnectRejectsAnotherAccountBeforeSavingAnyToken(_ provider: CalendarProvider) async throws {
        let id = provider == .google ? googleClient : microsoftClient
        let original = CalendarAccount(provider: provider, clientID: id, subject: "user1", name: "Home")
        let other = CalendarAccount(provider: provider, clientID: id, subject: "user2", name: "Work")
        let tokens = MemoryTokens()
        tokens.save("existing", for: original.id)
        let transport = ScriptedHTTP([(200, granted), (200, #"{"sub":"user2"}"#)])
        let client = CalendarClient(transport: transport, keychain: tokens)
        let login = try CalendarLogin(.reconnect(original))
        let scopes = try #require(parameter("scope", in: login.url))
        #expect(!provider.hasCalendarAccess(scopes, forExport: true))
        await #expect(throws: CalendarAccessError.wrongAccount) {
            try await client.connect(login, callback: callback(login))
        }
        #expect(try tokens.read(original.id) == "existing")
        #expect(throws: CalendarAccessError.signIn) { try tokens.read(other.id) }
    }

    @Test func existingAccountWithoutRecordedGrantDoesNotEnableWriting() throws {
        let data = Data(#"{"provider":"google","clientID":"123-abc.apps.googleusercontent.com","id":"old","name":"Home"}"#.utf8)
        let account = try JSONDecoder().decode(CalendarAccount.self, from: data)
        #expect(!account.canExport)
    }

    @Test @MainActor func meetingChangesReplaceOnlyTheAgendaAndKeepTheFollowUp() async throws {
        let fixture = try WorkspaceFixture()
        let calendars = #"{"items":[{"id":"home","summary":"Home","accessRole":"owner"}]}"#
        let today = Calendar.current.startOfDay(for: Date()).addingTimeInterval(36000)
        func event(_ id: String, minutes: Double) -> String {
            let date = today.addingTimeInterval(minutes * 60)
            let start = date.ISO8601Format()
            let end = date.addingTimeInterval(1800).ISO8601Format()
            return #"{"id":"\#(id)","summary":"\#(id)","start":{"dateTime":"\#(start)"},"end":{"dateTime":"\#(end)"}}"#
        }
        let initial = event("Standup", minutes: 0)
        let moved = event("Standup", minutes: 60)
        let added = event("Design", minutes: 120)
        let transport = ScriptedHTTP([
            (200, granted), (200, profile), (200, calendars),
            (200, calendars), (200, #"{"items":[\#(initial),\#(initial)]}"#),
            (200, calendars), (200, #"{"items":[\#(moved),\#(added)]}"#),
            (503, "{}"), (200, calendars), (429, "{}"),
            (200, calendars), (200, #"{"items":[{"id":"Standup","status":"cancelled"},\#(added)]}"#),
            (200, calendars), (200, #"{"items":[]}"#)
        ])
        let client = CalendarClient(transport: transport, keychain: MemoryTokens())
        let workspace = Workspace(storage: fixture.storage, timer: fixture.makeTimer(), defaults: fixture.defaults,
                                  calendarService: client)
        let model = workspace.calendars
        let week = workspace.schedule.week
        model.configure(.google, clientID: googleClient)
        await model.connect(.connect(.google), for: week) { url, _ in
            let state = try #require(parameter("state", in: url))
            let redirect = try #require(parameter("redirect_uri", in: url))
            return try #require(URL(string: "\(redirect)?state=\(state)&code=test"))
        }
        await model.refreshTask?.value
        let id = try #require(model.choices.first?.id)
        model.select(id, enabled: true, for: week)
        await model.refreshTask?.value
        #expect(model.entries.count == 1)
        #expect(workspace.planner.items.isEmpty)
        let meeting = try #require(model.entries.first)
        #expect(meeting.overlaps(workspace.schedule.todayInterval))
        workspace.createTask("Follow up on \(meeting.title)", on: workspace.schedule.today)
        model.refresh(for: week)
        await model.refreshTask?.value
        #expect(model.entries.map(\.title) == ["Standup", "Design"])
        #expect(model.entries.first?.start == today.addingTimeInterval(3600))
        for _ in 0..<2 {
            model.refresh(for: week)
            await model.refreshTask?.value
            #expect(model.entries.map(\.title) == ["Standup", "Design"])
            #expect(!model.accountErrors.isEmpty)
        }
        model.refresh(for: week)
        await model.refreshTask?.value
        #expect(model.entries.map(\.title) == ["Design"])
        #expect(model.accountErrors.isEmpty)
        model.refresh(for: week)
        await model.refreshTask?.value
        #expect(model.entries.isEmpty)
        #expect(workspace.planner.items.map(\.title) == ["Follow up on Standup"])
        #expect(await transport.requests.dropFirst().allSatisfy { $0.httpMethod == "GET" })
    }

    @Test func offlineDisconnectStillRemovesTheLocalCredential() async throws {
        let tokens = MemoryTokens()
        let account = CalendarAccount(provider: .google, clientID: googleClient, subject: "1", name: "Home")
        tokens.save("local", for: account.id)
        let client = CalendarClient(transport: ScriptedHTTP([(503, "{}")]), keychain: tokens)
        #expect(try await client.disconnect(account) == .googleRevocationFailed)
        #expect(throws: CalendarAccessError.signIn) { try tokens.read(account.id) }
    }

    @Test func reducedGrantCannotSendAnExportAfterTokenRotation() async throws {
        let account = CalendarAccount(provider: .outlook, clientID: microsoftClient, subject: "user1",
                                      name: "Home", canExport: true)
        let calendar = CalendarChoice(account: account, remoteID: "home", name: "Home",
                                      color: CGColor(gray: 1, alpha: 1), writable: true)
        let tokens = MemoryTokens()
        tokens.save("old", for: account.id)
        let transport = ScriptedHTTP([
            (200, #"{"access_token":"read","refresh_token":"new","scope":"Calendars.ReadBasic","expires_in":3600}"#)
        ])
        let client = CalendarClient(transport: transport, keychain: tokens)
        let draft = EventDraft(title: "Title", date: Date(), allDay: true, calendar: .current)
        await #expect(throws: CalendarAccessError.signIn) { try await client.add(draft, to: calendar) }
        #expect(try tokens.read(account.id) == "new")
        #expect(await transport.requests.map(\.url) == [CalendarProvider.outlook.tokenURL])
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
            (200, "{}"), (200, "")
        ])
        let tokens = MemoryTokens()
        let client = CalendarClient(transport: transport, keychain: tokens)
        let owner = CalendarAccount(provider: .google, clientID: googleClient, subject: "user1", name: "Home")
        let login = try CalendarLogin(.export(owner))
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
        #expect(try await client.disconnect(account) == .removed)
        let revoke = try #require(await transport.requests.last)
        #expect(revoke.url?.absoluteString == "https://oauth2.googleapis.com/revoke")
        #expect(field("token", in: revoke) == "refresh")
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
        let owner = CalendarAccount(provider: .outlook, clientID: microsoftClient, subject: "user1", name: "Office")
        let login = try CalendarLogin(.export(owner))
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
        #expect(try await client.disconnect(account) == .removed)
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
        let login = try CalendarLogin(.connect(.google), clientID: googleClient)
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
