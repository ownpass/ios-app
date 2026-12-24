import Foundation

/// The origin of an address. A bare host such as "example.com" means HTTPS. Nil when it is no web address.
public func originOf(_ value: String) -> String? {
    let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty || text.contains(where: \.isWhitespace) { return nil }
    let hasScheme = text.range(of: "^[a-zA-Z][a-zA-Z0-9+.-]*://", options: .regularExpression) != nil
    guard let url = safeURL(hasScheme ? text : "https://\(text)"),
          let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
          let scheme = components.scheme?.lowercased(),
          let host = components.host?.lowercased(), !host.isEmpty
    else { return nil }
    let port = components.port.flatMap { $0 == (scheme == "https" ? 443 : 80) ? nil : ":\($0)" } ?? ""

    return "\(scheme)://\(host)\(port)"
}

/// Whether an address stored on an item is the website at `target`. Scheme, host and port all have to be equal, so a
/// subdomain is another site.
public func sameSite(_ stored: String, _ target: String) -> Bool {
    guard let origin = originOf(stored) else { return false }

    return origin == originOf(target)
}

/// What of an item goes into a form.
public struct Login: Identifiable {
    public let item: Item
    public let urls: [String]
    public let username: String
    public let password: String

    public var id: String { item.id }

    public func isFor(_ url: String) -> Bool { urls.contains { sameSite($0, url) } }
}

public func loginOf(_ types: [ItemType], _ item: Item) -> Login {
    let fields = typeOf(types, item).fields
    let value = { (name: String?) in name.flatMap { item.fields[$0] } ?? "" }
    let username = value("username")
    // Where to fill is what the item itself says: its website and the others added to it, one on each line.
    let urls = [value(fields.first { $0.kind == "url" }?.name)]
        + value("otherUrls").split(separator: "\n").map(String.init)

    return Login(
        item: item,
        urls: urls.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty },
        username: username.isEmpty ? value(fields.first { $0.kind == "email" }?.name) : username,
        password: value(fields.first { $0.flags.contains("password") }?.name)
    )
}

/// Everything that has something to fill in, by name.
public func logins(_ types: [ItemType], _ items: [Item]) -> [Login] {
    items.map { loginOf(types, $0) }
        .filter { !$0.password.isEmpty || !$0.username.isEmpty }
        .sorted { $0.item.name.lowercased() < $1.item.name.lowercased() }
}
