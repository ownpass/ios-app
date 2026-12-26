import Foundation

/// The domain whose icon belongs to a website field, or nil when it is not a public website.
public func iconDomain(_ value: String) -> String? {
    guard let origin = originOf(value) else { return nil }
    let host = origin.components(separatedBy: "://").last?.split(separator: ":").first.map(String.init) ?? ""

    return host.range(of: "\\.[a-z][a-z0-9-]+\\z", options: .regularExpression) != nil ? host : nil
}

/// Website icons, fetched by the OwnPass server. They are kept in memory only, since stored icons would tell what is in
/// the vault. Make a new one after unlocking.
@MainActor
public final class SiteIcons {
    private let api: APIClient
    /// By domain. Empty data stands for a website without an icon.
    private var found: [String: Data] = [:]
    private var enabled: Bool?

    public init(api: APIClient) {
        self.api = api
    }

    public func load(_ url: String) async -> Data? {
        guard let domain = iconDomain(url) else { return nil }
        if let known = found[domain] { return known.isEmpty ? nil : known }
        do {
            if enabled == nil {
                // The server does icons, and the account did not turn them off.
                var wanted = try await api.json("GET", "/v1/server", auth: .none)["icons"]?.boolValue ?? false
                if wanted { wanted = try await api.json("GET", "/v1/account")["websiteIcons"]?.boolValue ?? true }
                enabled = wanted
            }
            if enabled != true { return nil }
            let answer = try await api.json("POST", "/v1/icons", body: .object(["domain": .string(domain)]))
            let data = answer["icon"]?["data"]?.stringValue.flatMap { Data(base64Encoded: $0) } ?? Data()
            found[domain] = data

            return data.isEmpty ? nil : data
        } catch {
            // Without a connection, or over the limit: the type icon stays, and it is asked again later.
            return nil
        }
    }
}
