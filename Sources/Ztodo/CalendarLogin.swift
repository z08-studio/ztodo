import CryptoKit
import Foundation

enum CalendarProvider: String, CaseIterable, Identifiable, Codable, Sendable {
    case google, outlook

    var id: Self { self }
    var title: String { self == .google ? "Google Calendar" : "Outlook Calendar" }
    var clientIDKey: String { self == .google ? "ZtodoGoogleClientID" : "ZtodoMicrosoftClientID" }

    func accepts(_ clientID: String) -> Bool {
        switch self {
        case .google:
            clientID.wholeMatch(of: /[a-zA-Z0-9-]+\.apps\.googleusercontent\.com/) != nil
        case .outlook:
            UUID(uuidString: clientID) != nil
        }
    }

    var authorizeURL: URL {
        self == .google
            ? URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!
            : URL(string: "https://login.microsoftonline.com/common/oauth2/v2.0/authorize")!
    }

    var tokenURL: URL {
        self == .google
            ? URL(string: "https://oauth2.googleapis.com/token")!
            : URL(string: "https://login.microsoftonline.com/common/oauth2/v2.0/token")!
    }

    var userInfoURL: URL {
        self == .google
            ? URL(string: "https://openidconnect.googleapis.com/v1/userinfo")!
            : URL(string: "https://graph.microsoft.com/oidc/userinfo")!
    }

    func calendarScopes(forExport: Bool) -> [String] {
        switch self {
        case .google:
            ["https://www.googleapis.com/auth/calendar.calendarlist.readonly",
             forExport ? "https://www.googleapis.com/auth/calendar.events"
                       : "https://www.googleapis.com/auth/calendar.events.readonly"]
        case .outlook:
            [forExport ? "https://graph.microsoft.com/Calendars.ReadWrite"
                       : "https://graph.microsoft.com/Calendars.ReadBasic"]
        }
    }

    func hasCalendarAccess(_ scope: String, forExport: Bool = false) -> Bool {
        let granted = Set(scope.split(separator: " ").map(String.init))
        switch self {
        case .google:
            return granted.isSuperset(of: calendarScopes(forExport: true))
                || (!forExport && granted.isSuperset(of: calendarScopes(forExport: false)))
        case .outlook:
            // Graph may shorten scopes to the permission name in the token response.
            let allowed = forExport ? ["Calendars.ReadWrite"] : ["Calendars.ReadBasic", "Calendars.Read", "Calendars.ReadWrite"]
            return allowed.contains { granted.contains($0) || granted.contains("https://graph.microsoft.com/" + $0) }
        }
    }
}

struct CalendarAccount: Codable, Identifiable, Equatable, Sendable {
    let provider: CalendarProvider
    let clientID: String
    let id: String
    let name: String
    // Accounts saved before the permission split must opt in before the next export.
    private let exportAuthorized: Bool?
    var canExport: Bool { exportAuthorized == true }

    init(provider: CalendarProvider, clientID: String, subject: String, name: String, canExport: Bool = false) {
        self.provider = provider
        self.clientID = clientID
        self.name = name
        exportAuthorized = canExport
        // A calendar ID (and even a user's email) can occur under multiple accounts.
        id = provider.rawValue + "." + digest("\(clientID):\(subject)")
    }

    var calendarPrefix: String { id + ":" }
}

private func base64URL(_ bytes: Data) -> String {
    bytes.base64EncodedString().replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
}

private func digest(_ value: String) -> String {
    base64URL(Data(SHA256.hash(data: Data(value.utf8))))
}

private func nonce() -> String {
    base64URL(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })
}

enum CalendarAuthorization: Sendable {
    case connect(CalendarProvider)
    case reconnect(CalendarAccount)
    case export(CalendarAccount)

    var provider: CalendarProvider {
        switch self {
        case .connect(let provider): provider
        case .reconnect(let account), .export(let account): account.provider
        }
    }

    var account: CalendarAccount? {
        switch self {
        case .connect: nil
        case .reconnect(let account), .export(let account): account
        }
    }

    var requestsWrite: Bool {
        if case .export = self { return true }
        return false
    }
}

struct CalendarLogin: Sendable {
    var provider: CalendarProvider { authorization.provider }
    let clientID: String
    let authorization: CalendarAuthorization
    let scheme: String
    private let redirectURI: String
    private let state = nonce()
    private let verifier = nonce()

    init(_ authorization: CalendarAuthorization, clientID defaultID: String? = nil) throws {
        let provider = authorization.provider
        let clientID = authorization.account?.clientID ?? defaultID ?? ""
        guard provider.accepts(clientID) else { throw CalendarAccessError.configuration }
        self.clientID = clientID
        self.authorization = authorization
        switch provider {
        case .google:
            scheme = clientID.split(separator: ".").reversed().joined(separator: ".")
            redirectURI = scheme + ":/oauth2callback"
        case .outlook:
            scheme = "msauth.studio.z08.ztodo"
            redirectURI = scheme + "://auth"
        }
    }

    var url: URL {
        // Installed Google clients need a new consent flow with the full set of requested scopes.
        var scopes = ["openid", "email"] + provider.calendarScopes(forExport: authorization.requestsWrite)
        if provider == .outlook { scopes.append("offline_access") }
        var parameters: [URLQueryItem] = [
            .init(name: "client_id", value: clientID),
            .init(name: "response_type", value: "code"),
            .init(name: "redirect_uri", value: redirectURI),
            .init(name: "scope", value: scopes.joined(separator: " ")),
            .init(name: "state", value: state),
            .init(name: "code_challenge", value: digest(verifier)),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "prompt", value: provider == .google ? "select_account consent" : "select_account")
        ]
        if provider == .google { parameters.append(.init(name: "access_type", value: "offline")) }
        return provider.authorizeURL.appending(queryItems: parameters)
    }

    func exchangeRequest(callback: URL) throws -> URLRequest {
        guard var parts = URLComponents(url: callback, resolvingAgainstBaseURL: false),
              let query = parts.queryItems else { throw CalendarAccessError.callback }
        parts.query = nil
        // Entra can append a slash to a redirect with an empty path.
        if provider == .outlook && parts.percentEncodedPath == "/" { parts.path = "" }
        guard parts.string == redirectURI,
              query.filter({ $0.name == "state" }).map(\.value) == [state] else {
            throw CalendarAccessError.callback
        }
        if let error = query.first(where: { $0.name == "error" }) {
            throw error.value == "access_denied" ? CalendarAccessError.denied : .configuration
        }
        let codes = query.filter { $0.name == "code" }
        guard codes.count == 1, let code = codes[0].value, !code.isEmpty else {
            throw CalendarAccessError.callback
        }
        return provider.tokenRequest(["client_id": clientID, "grant_type": "authorization_code",
                                      "redirect_uri": redirectURI, "code": code, "code_verifier": verifier])
    }
}

extension CalendarProvider {
    func tokenRequest(_ fields: [String: String]) -> URLRequest {
        Self.formRequest(to: tokenURL, fields: fields)
    }

    static func formRequest(to url: URL, fields: [String: String]) -> URLRequest {
        // Form decoders treat literal "+" as a space, including in an opaque refresh token.
        let unreserved = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let body = fields.map { name, value in
            name + "=" + value.addingPercentEncoding(withAllowedCharacters: unreserved)!
        }.joined(separator: "&")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(body.utf8)
        return request
    }
}

enum CalendarAccessError: LocalizedError, Equatable {
    case configuration, callback, denied, wrongAccount, signIn, unavailable, keychain, invalidResponse, service(Int)

    var errorDescription: String? {
        switch self {
        case .configuration: "Check the OAuth client ID and redirect URI in Calendar Settings."
        case .callback: "Couldn’t verify the sign-in response. Please try again."
        case .denied: "Calendar permission was not granted. Sign in and allow calendar access."
        case .wrongAccount: "Sign in with the account shown for the selected calendar."
        case .signIn: "Sign in again to restore access to this account."
        case .unavailable: "This calendar is no longer writable. Choose another calendar in Settings."
        case .keychain: "Couldn’t access the login keychain. Unlock it and try again."
        case .invalidResponse: "The calendar service returned an unexpected response. Try refreshing."
        case .service(let status): "The calendar service returned HTTP \(status). Please try again later."
        }
    }
}
