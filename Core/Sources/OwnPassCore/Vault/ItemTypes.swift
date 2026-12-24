import Foundation

public struct ItemField: Equatable, Sendable {
    public var name: String
    public var label: String
    public var kind: String
    public var flags: Set<String>
    public var choices: [String]

    public init(name: String, label: String, kind: String = "text", flags: Set<String> = [], choices: [String] = []) {
        self.name = name
        self.label = label
        self.kind = kind
        self.flags = flags
        self.choices = choices
    }

    public var secret: Bool { flags.contains("secret") }
}

public struct ItemType: Equatable, Sendable {
    public var id: String
    public var label: String
    public var plural: String?
    public var subtitle: String?
    public var fields: [ItemField]
}

private let kinds: Set = ["text", "textarea", "url", "email", "date"]
private let knownFlags: Set = [
    "secret", "password", "otp", "barcode", "barcodeFormat", "primary", "copy", "open", "optional", "expires",
]
private let typeKeys: Set = ["id", "label", "plural", "subtitle", "fields"]
private let fieldKeys = knownFlags.union(["name", "label", "type", "choices"])

private func text(_ value: JSON?, _ length: ClosedRange<Int>) -> String? {
    value?.stringValue.flatMap { length.contains($0.utf16.count) ? $0 : nil }
}

private func isFieldName(_ value: String) -> Bool {
    value.range(of: "^[a-z][A-Za-z0-9_]{0,31}\\z", options: .regularExpression) != nil
}

private func isTypeId(_ value: String) -> Bool {
    value.range(of: "^[a-z][a-z0-9-]{0,31}\\z", options: .regularExpression) != nil
}

private func parseField(_ raw: JSON) -> ItemField? {
    guard let object = raw.objectValue, object.keys.allSatisfy(fieldKeys.contains),
          let name = object["name"]?.stringValue, isFieldName(name),
          let label = text(object["label"], 1...60)
    else { return nil }
    var kind = "text"
    if let given = object["type"] {
        guard let value = given.stringValue, kinds.contains(value) else { return nil }
        kind = value
    }
    if knownFlags.contains(where: { object[$0] != nil && object[$0]?.boolValue == nil }) { return nil }
    var choices: [String] = []
    if let given = object["choices"] {
        guard let list = given.arrayValue, list.count <= 50 else { return nil }
        choices = list.compactMap { text($0, 0...60) }
        if choices.count != list.count { return nil }
    }

    return ItemField(
        name: name, label: label, kind: kind, flags: knownFlags.filter { object[$0]?.boolValue == true }, choices: choices
    )
}

/// A definition from the server is untrusted input (crypto-spec 7.7). It either validates in full or it is dropped:
/// unknown properties, wrong kinds, duplicate field names and a subtitle that names no field all make it invalid.
public func parseItemType(_ raw: JSON) -> ItemType? {
    guard let object = raw.objectValue, object.keys.allSatisfy(typeKeys.contains),
          let id = object["id"]?.stringValue, isTypeId(id),
          let label = text(object["label"], 1...60),
          let list = object["fields"]?.arrayValue, (1...40).contains(list.count)
    else { return nil }
    var plural: String?
    if let given = object["plural"] {
        guard let value = text(given, 0...60) else { return nil }
        plural = value
    }
    let fields = list.compactMap(parseField)
    guard fields.count == list.count, Set(fields.map(\.name)).count == fields.count else { return nil }
    var subtitle: String?
    if let given = object["subtitle"] {
        guard let value = given.stringValue, fields.contains(where: { $0.name == value }) else { return nil }
        subtitle = value
    }

    return ItemType(id: id, label: label, plural: plural, subtitle: subtitle, fields: fields)
}

func resource(_ name: String, _ type: String) -> String {
    guard let url = Bundle.module.url(forResource: name, withExtension: type),
          let text = try? String(contentsOf: url, encoding: .utf8)
    else { fatalError("\(name).\(type) is missing from the app") }

    return text
}

/// The types that ship with the app, a copy of web/src/vault/builtinTypes.json.
public let builtinTypes: [ItemType] = {
    let list = (try? JSON.parse(resource("builtinTypes", "json")))?.arrayValue ?? []
    let types = list.compactMap(parseItemType)
    precondition(!types.isEmpty && types.count == list.count, "A built-in item type is not valid.")

    return types
}()

/// The built-in types with the valid definitions of the server added and laid over them. A server definition can never
/// make a secret field of a built-in type visible: that flag stays, and a secret field it leaves out is put back.
public func mergeTypes(_ fromServer: [JSON]) -> [ItemType] {
    var types = builtinTypes
    for given in fromServer.compactMap(parseItemType) {
        let secrets = builtinTypes.first { $0.id == given.id }?.fields.filter(\.secret) ?? []
        var merged = given
        merged.fields = given.fields.map { field in
            var field = field
            if secrets.contains(where: { $0.name == field.name }) { field.flags.insert("secret") }

            return field
        }
        merged.fields += secrets.filter { secret in !merged.fields.contains { $0.name == secret.name } }
        if let at = types.firstIndex(where: { $0.id == given.id }) { types[at] = merged } else { types.append(merged) }
    }

    return types
}

/// Only web addresses are ever opened from an item (crypto-spec 7.7).
public func safeURL(_ value: String) -> URL? {
    let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
    // Anything a browser might read differently than the check below does is refused.
    if text.unicodeScalars.contains(where: { $0.value <= 32 || $0 == "\\" }) { return nil }
    guard let components = URLComponents(string: text),
          let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
          let host = components.host, !host.isEmpty
    else { return nil }

    return components.url
}
