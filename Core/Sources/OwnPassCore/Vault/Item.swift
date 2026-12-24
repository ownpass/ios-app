import Foundation

public enum Access: String, Codable, Sendable {
    case owner, edit, view

    init(wire: String) throws {
        guard let access = Access(rawValue: wire) else { throw OwnPassError("Unknown access level") }
        self = access
    }
}

public struct Share: Equatable, Sendable {
    public let recipientId: String
    public let access: Access

    init(_ json: JSON) throws {
        recipientId = try json.string("recipientId")
        access = try Access(wire: try json.string("access"))
    }
}

/// A decrypted record. It only ever exists in memory while the vault is unlocked.
public struct Item: Identifiable, CustomStringConvertible {
    public let id: String
    public let ownerId: String
    public let revision: Int
    public let access: Access
    public let type: String
    public let name: String
    public let fields: [String: String]
    public var shares: [Share]
    public let createdAt: String
    public let updatedAt: String
    let itemKey: Data
    /// The whole decrypted payload, so that keys this app does not know survive a rewrite (crypto-spec 7.2).
    let payload: JSON

    public var description: String { "Item(\(id))" }
}

/// Decrypts one record: the item key from the vault key (ours) or from the share key (shared with us).
/// `checkPin` is asked about the key of another owner before it is used.
func openRecord(_ record: JSON, me: Unlocked, checkPin: (String, String) throws -> Void) throws -> Item {
    let id = try record.string("id")
    let ownerId = try record.string("ownerId")
    let key = try record.string("key")
    let data = try record.string("data")
    let itemKey: Data
    if try record.string("keyType") == "share" {
        let ownerPublicKey = try record.string("ownerPublicKey")
        try checkPin(ownerId, ownerPublicKey)
        itemKey = try unwrapShare(
            key, ownerId: ownerId, ownerPublic: try Data(base64URL: ownerPublicKey), recipientId: me.account.id,
            recipientSecret: me.secretKey, recordId: id
        )
    } else {
        itemKey = try decrypt(me.vaultKey, key, aad: AAD.itemKey(ownerId, id))
    }
    let payload = try JSON.parse(try decrypt(itemKey, data, aad: AAD.itemData(ownerId, id)))
    guard payload["v"] == .int(1) else { throw OwnPassError("This record was written by a newer version of OwnPass.") }
    let fields = try payload.child("fields").objectValue ?? [:]

    return Item(
        id: id,
        ownerId: ownerId,
        revision: try record.int("revision"),
        access: try Access(wire: try record.string("access")),
        type: try payload.string("type"),
        name: try payload.string("name"),
        fields: fields.compactMapValues(\.stringValue),
        shares: try (record["shares"]?.arrayValue ?? []).map(Share.init),
        createdAt: try record.string("createdAt"),
        updatedAt: try record.string("updatedAt"),
        itemKey: itemKey,
        payload: payload
    )
}
