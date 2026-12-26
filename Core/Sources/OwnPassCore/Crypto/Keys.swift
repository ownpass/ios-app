import Foundation

/// The two keys that come out of a master password (crypto-spec 5.2).
public struct RootKeys: Sendable {
    public let authKey: Data
    public let kek: Data
}

public func deriveRoot(_ password: String, _ kdf: Kdf) throws -> RootKeys {
    let root = try argon2id(password, kdf)

    return RootKeys(authKey: hkdf(root, "ownpass/v1/auth"), kek: hkdf(root, "ownpass/v1/kek"))
}

/// `deriveRoot` away from the main thread: it takes about a second.
func deriveRootInBackground(_ password: String, _ kdf: Kdf) async throws -> RootKeys {
    try await Task.detached(priority: .userInitiated) { try deriveRoot(password, kdf) }.value
}

/// Associated data: what each ciphertext is bound to (crypto-spec 6.3).
public enum AAD {
    public static func vaultKey(_ accountId: String) -> String { "ownpass/v1/vault-key:\(accountId)" }
    public static func folders(_ accountId: String) -> String { "ownpass/v1/folders:\(accountId)" }
    public static func privateKey(_ accountId: String) -> String { "ownpass/v1/account-private-key:\(accountId)" }
    public static func itemKey(_ ownerId: String, _ recordId: String) -> String { "ownpass/v1/item-key:\(ownerId):\(recordId)" }
    public static func itemData(_ ownerId: String, _ recordId: String) -> String { "ownpass/v1/item-data:\(ownerId):\(recordId)" }
    public static func shareKey(_ ownerId: String, _ recipientId: String, _ recordId: String) -> String {
        "ownpass/v1/share-key:\(ownerId):\(recipientId):\(recordId)"
    }
}

/// A UUIDv7: a millisecond timestamp followed by random bits.
public func uuidv7(now: Date = Date()) -> String {
    var bytes = [UInt8](randomBytes(16))
    let millis = UInt64(now.timeIntervalSince1970 * 1000)
    for i in 0..<6 { bytes[i] = UInt8(truncatingIfNeeded: millis >> (8 * (5 - i))) }
    bytes[6] = (bytes[6] & 0x0f) | 0x70
    bytes[8] = (bytes[8] & 0x3f) | 0x80
    let hex = Array(Data(bytes).hex)

    return [hex[0..<8], hex[8..<12], hex[12..<16], hex[16..<20], hex[20..<32]].map { String($0) }.joined(separator: "-")
}

/// Eight groups of four hex digits that people compare out of band.
public func fingerprint(_ publicKey: Data) -> String {
    let hex = Array(sha256(Data("ownpass/v1/fingerprint".utf8) + publicKey).prefix(16).map { String(format: "%02x", $0) }.joined())

    return stride(from: 0, to: hex.count, by: 4).map { String(hex[$0..<$0 + 4]) }.joined(separator: "-")
}

private func shareWrapKey(
    _ shared: Data, ownerId: String, recipientId: String, recordId: String, ownerPublic: Data, recipientPublic: Data
) -> Data {
    hkdf(shared, "ownpass/v1/share:\(ownerId):\(recipientId):\(recordId):\(ownerPublic.hex):\(recipientPublic.hex)")
}

/// The owner wraps an item key for a recipient (crypto-spec 7.8.2).
public func wrapForRecipient(
    itemKey: Data, ownerId: String, ownerSecret: Data, recipientId: String, recipientPublic: Data, recordId: String,
    nonce: Data = randomBytes(12)
) throws -> String {
    let wrap = shareWrapKey(
        try x25519(ownerSecret, recipientPublic), ownerId: ownerId, recipientId: recipientId, recordId: recordId,
        ownerPublic: try x25519PublicKey(ownerSecret), recipientPublic: recipientPublic
    )

    return try encrypt(wrap, itemKey, aad: AAD.shareKey(ownerId, recipientId, recordId), nonce: nonce)
}

/// The recipient unwraps the share key the owner made.
public func unwrapShare(
    _ shareKey: String, ownerId: String, ownerPublic: Data, recipientId: String, recipientSecret: Data, recordId: String
) throws -> Data {
    let wrap = shareWrapKey(
        try x25519(recipientSecret, ownerPublic), ownerId: ownerId, recipientId: recipientId, recordId: recordId,
        ownerPublic: ownerPublic, recipientPublic: try x25519PublicKey(recipientSecret)
    )

    return try decrypt(wrap, shareKey, aad: AAD.shareKey(ownerId, recipientId, recordId))
}

/// A payload is padded with spaces to a multiple of 256 bytes (crypto-spec 7.2).
public func padPayload(_ json: String) -> Data {
    let bytes = Data(json.utf8)
    let size = max(256, (bytes.count + 255) / 256 * 256)

    return bytes + Data(repeating: UInt8(ascii: " "), count: size - bytes.count)
}
