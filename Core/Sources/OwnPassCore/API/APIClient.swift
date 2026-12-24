import Foundation

/// The id this app logs in with.
public let clientID = "ios-app"

public struct FieldError: Equatable, Sendable {
    public let field: String
    public let message: String
}

/// A problem+json answer of the server (docs/openapi.yaml, Problem).
public struct APIError: LocalizedError, Sendable {
    public let status: Int
    public let message: String
    public let code: String
    public let errors: [FieldError]

    public var errorDescription: String? { message }
}

/// The tokens of a full session. They only ever live in memory.
public struct Tokens: Equatable, Sendable, CustomStringConvertible {
    let access: String
    let refresh: String

    init(_ json: JSON) throws {
        access = try json.string("accessToken")
        refresh = try json.string("refreshToken")
    }

    public var description: String { "Tokens(hidden)" }
}

/// Which token a request carries.
public enum Auth: Sendable {
    case none, access, pending
}

/// Adds https:// when no scheme is given and refuses plain HTTP.
public func normalizeServerURL(_ input: String) throws -> String {
    var trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    while trimmed.hasSuffix("/") { trimmed.removeLast() }
    if trimmed.isEmpty { throw OwnPassError("Enter the server address.") }
    if trimmed.lowercased().hasPrefix("http://") { throw OwnPassError("OwnPass requires HTTPS.") }

    return trimmed.lowercased().hasPrefix("https://") ? trimmed : "https://\(trimmed)"
}

/// The HTTP client of one server. An access token that the server refuses is refreshed once, and concurrent calls share
/// that refresh: using an old refresh token twice makes the server revoke the whole session.
@MainActor
public final class APIClient {
    public let server: String
    private let transport: HTTPTransport
    private var tokens: Tokens?
    private var pending: String?
    private var refreshing: Task<Bool, Error>?

    /// Called when the session cannot be refreshed any more.
    public var onSessionLost: () -> Void = {}

    public init(transport: HTTPTransport, server: String) {
        self.transport = transport
        self.server = server
    }

    func setSession(_ session: Tokens?) {
        tokens = session
        pending = nil
    }

    func setPending(_ token: String) {
        pending = token
    }

    /// Returns the response body, which is empty for 204.
    @discardableResult
    public func send(
        _ method: String, _ path: String, body: JSON? = nil, auth: Auth = .access,
        query: [(String, String)] = [], headers: [String: String] = [:]
    ) async throws -> Data {
        let session = tokens
        let token: String? = switch auth {
        case .none: nil
        case .access: session?.access
        case .pending: pending
        }
        var response = try await once(method, path, body: body, token: token, query: query, extra: headers)
        if response.status == 401, auth == .access, let session, try await refresh(session) {
            response = try await once(method, path, body: body, token: tokens?.access, query: query, extra: headers)
        }
        guard (200...299).contains(response.status) else { throw problem(response) }

        return response.body
    }

    public func json(
        _ method: String, _ path: String, body: JSON? = nil, auth: Auth = .access,
        query: [(String, String)] = [], headers: [String: String] = [:]
    ) async throws -> JSON {
        try parse(try await send(method, path, body: body, auth: auth, query: query, headers: headers))
    }

    /// Exchanges the refresh token of `used`. Returns false when the session is gone.
    private func refresh(_ used: Tokens) async throws -> Bool {
        if let refreshing { return try await refreshing.value }
        guard let current = tokens else { return false }
        // Another call refreshed while this one was waiting.
        if current != used { return true }

        let task = Task { @MainActor () throws -> Bool in
            defer { refreshing = nil }
            let response = try await once(
                "POST", "/v1/auth/refresh", body: .object(["refreshToken": .string(used.refresh)]), token: nil
            )
            if (200...299).contains(response.status) {
                return replace(used, with: try Tokens(try parse(response.body)))
            }
            // A rate limit or a server fault says nothing about the token, so the session stays.
            if ![400, 401, 403].contains(response.status) { throw problem(response) }
            if replace(used, with: nil) { onSessionLost() }

            return false
        }
        refreshing = task

        return try await task.value
    }

    /// Does nothing when the session was ended or replaced in the meantime.
    private func replace(_ expected: Tokens, with next: Tokens?) -> Bool {
        guard tokens == expected else { return false }
        tokens = next

        return true
    }

    private func once(
        _ method: String, _ path: String, body: JSON?, token: String?,
        query: [(String, String)] = [], extra: [String: String] = [:]
    ) async throws -> HTTPResponse {
        var headers = extra
        headers["Accept"] = "application/json"
        if body != nil { headers["Content-Type"] = "application/json" }
        if let token { headers["Authorization"] = "Bearer \(token)" }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let search = query
            .map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&")
        let url = server + path + (search.isEmpty ? "" : "?\(search)")

        return try await transport.execute(HTTPRequest(method: method, url: url, headers: headers, body: body?.data()))
    }

    private func parse(_ data: Data) throws -> JSON {
        do {
            return try JSON.parse(data)
        } catch {
            throw APIError(status: 200, message: "This does not look like an OwnPass server.", code: "bad_response", errors: [])
        }
    }

    private func problem(_ response: HTTPResponse) -> APIError {
        let json = (try? JSON.parse(response.body)) ?? .object([:])
        let text = { (key: String) in json[key]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } }

        return APIError(
            status: response.status,
            message: text("detail") ?? text("title") ?? "The server answered with status \(response.status).",
            code: text("code") ?? "error",
            errors: (json["errors"]?.arrayValue ?? []).map {
                FieldError(field: $0["field"]?.stringValue ?? "", message: $0["message"]?.stringValue ?? "")
            }
        )
    }
}
