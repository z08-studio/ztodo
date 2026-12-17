import Foundation
import Security

protocol RefreshTokenStore: Sendable {
    func read(_ accountID: String) throws -> String
    func save(_ token: String, for accountID: String) throws
    func remove(_ accountID: String) throws
}

struct CalendarKeychain: RefreshTokenStore {
    private func query(_ id: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "studio.z08.ztodo.calendar.refresh",
         kSecAttrAccount as String: id]
    }

    func read(_ accountID: String) throws -> String {
        var request = query(accountID)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { throw CalendarAccessError.signIn }
        guard status == errSecSuccess, let data = result as? Data,
              let token = String(data: data, encoding: .utf8), !token.isEmpty else {
            throw CalendarAccessError.keychain
        }
        return token
    }

    func save(_ token: String, for accountID: String) throws {
        let request = query(accountID)
        let attributes: [String: Any] = [
            kSecValueData as String: Data(token.utf8),
            kSecAttrLabel as String: "\(AppBrand.name) Calendar"
        ]
        var status = SecItemUpdate(request as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let item = request.merging(attributes) { _, value in value }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw CalendarAccessError.keychain }
    }

    func remove(_ accountID: String) throws {
        let status = SecItemDelete(query(accountID) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw CalendarAccessError.keychain }
    }
}

protocol CalendarTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, Int)
}

private final class CalendarHTTP: NSObject, CalendarTransport, URLSessionTaskDelegate {
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config)
    }()

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        let (data, response) = try await session.data(for: request, delegate: self)
        guard let http = response as? HTTPURLResponse else { throw CalendarAccessError.invalidResponse }
        return (data, http.statusCode)
    }

    // A redirect must never forward a bearer token or a token exchange body.
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private struct TokenResponse: Decodable {
    let accessToken: String
    let refreshToken: String?
    let expiresIn: Int
    let scope: String?
}

private struct UserInfo: Decodable {
    let sub: String
    let email: String?
    let name: String?
}

actor CalendarClient: CalendarService {
    private let transport: any CalendarTransport
    private let keychain: any RefreshTokenStore
    private var access = [String: (token: String, expires: Date)]()
    private var refreshing = [String: Task<String, Error>]()

    init(transport: any CalendarTransport = CalendarHTTP(), keychain: any RefreshTokenStore = CalendarKeychain()) {
        self.transport = transport
        self.keychain = keychain
    }

    func connect(_ login: CalendarLogin, callback: URL) async throws -> CalendarAccount {
        let response = try await tokens(login.exchangeRequest(callback: callback))
        let forExport = login.authorization.requestsWrite
        if let scope = response.scope, !login.provider.hasCalendarAccess(scope, forExport: forExport) {
            throw CalendarAccessError.denied
        }
        guard let refresh = response.refreshToken, !refresh.isEmpty else { throw CalendarAccessError.signIn }
        let info = try await authorized(URLRequest(url: login.provider.userInfoURL), token: response.accessToken)
        let user = try JSONDecoder().decode(UserInfo.self, from: info)
        guard !user.sub.isEmpty else { throw CalendarAccessError.invalidResponse }
        let account = CalendarAccount(provider: login.provider, clientID: login.clientID, subject: user.sub,
                                      name: user.email ?? user.name ?? login.provider.title, canExport: forExport)
        if let expected = login.authorization.account, expected.id != account.id {
            throw CalendarAccessError.wrongAccount
        }
        try Task.checkCancellation()
        try keychain.save(refresh, for: account.id)
        invalidate(account)
        cache(response, for: account)
        return account
    }

    func disconnect(_ account: CalendarAccount) async throws -> CalendarDisconnectResult {
        let refresh = account.provider == .google ? try? keychain.read(account.id) : nil
        try keychain.remove(account.id)
        invalidate(account)
        guard account.provider == .google else { return .removed }
        guard let refresh else { return .googleRevocationFailed }
        // Send credentials in the form body so that they never appear in a URL.
        var request = CalendarProvider.formRequest(to: URL(string: "https://oauth2.googleapis.com/revoke")!,
                                                   fields: ["token": refresh])
        request.timeoutInterval = 10
        let response = try? await transport.send(request)
        return response?.1 == 200 ? .removed : .googleRevocationFailed
    }

    private func invalidate(_ account: CalendarAccount) {
        refreshing.removeValue(forKey: account.id)?.cancel()
        access[account.id] = nil
    }

    private func tokens(_ request: URLRequest) async throws -> TokenResponse {
        let (data, status) = try await transport.send(request)
        guard status == 200 else {
            struct Failure: Decodable { let error: String }
            let failure = try? JSONDecoder().decode(Failure.self, from: data)
            switch failure?.error {
            case "invalid_grant", "interaction_required": throw CalendarAccessError.signIn
            case "invalid_client", "unauthorized_client", "invalid_request": throw CalendarAccessError.configuration
            case "access_denied", "invalid_scope": throw CalendarAccessError.denied
            default: throw CalendarAccessError.service(status)
            }
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let result = try decoder.decode(TokenResponse.self, from: data)
        guard !result.accessToken.isEmpty, result.expiresIn > 0 else { throw CalendarAccessError.invalidResponse }
        return result
    }

    private func cache(_ response: TokenResponse, for account: CalendarAccount) {
        access[account.id] = (response.accessToken, Date().addingTimeInterval(Double(response.expiresIn)))
    }

    private func token(for account: CalendarAccount) async throws -> String {
        let id = account.id
        if let cached = access[id], cached.expires.timeIntervalSinceNow > 60 { return cached.token }
        if let pending = refreshing[id] { return try await pending.value }

        // One exchange per account. A cancelled view refresh must not lose a rotated refresh token.
        let pending = Task {
            defer { if !Task.isCancelled { refreshing[id] = nil } }
            let refresh = try keychain.read(id)
            let response = try await tokens(account.provider.tokenRequest([
                "client_id": account.clientID, "grant_type": "refresh_token", "refresh_token": refresh
            ]))
            try Task.checkCancellation()
            if let next = response.refreshToken, !next.isEmpty, next != refresh {
                try keychain.save(next, for: id)
            }
            if let scope = response.scope, !account.provider.hasCalendarAccess(scope, forExport: account.canExport) {
                throw CalendarAccessError.signIn
            }
            cache(response, for: account)
            return response.accessToken
        }
        refreshing[id] = pending
        return try await pending.value
    }

    private func authorized(_ request: URLRequest, token: String) async throws -> Data {
        try Task.checkCancellation()
        var signed = request
        signed.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, status) = try await transport.send(signed)
        switch status {
        case 200..<300: return data
        case 401: throw CalendarAccessError.signIn
        case 403: throw CalendarAccessError.denied
        default: throw CalendarAccessError.service(status)
        }
    }

    func send(_ request: URLRequest, for account: CalendarAccount) async throws -> Data {
        // Microsoft supplies absolute pagination links. Only sign calls to the provider's API.
        let host = account.provider == .google ? "www.googleapis.com" : "graph.microsoft.com"
        guard let url = request.url, url.scheme == "https", url.host == host, url.port == nil,
              url.user == nil, url.password == nil else { throw CalendarAccessError.invalidResponse }
        try Task.checkCancellation()
        let current = try await token(for: account)
        do {
            return try await authorized(request, token: current)
        } catch CalendarAccessError.signIn {
            // Retry an explicitly rejected token once. Never replay a write after an ambiguous failure.
            if access[account.id]?.token == current { access[account.id] = nil }
            return try await authorized(request, token: token(for: account))
        }
    }
}
