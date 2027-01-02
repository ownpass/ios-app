import Crypto
import Foundation

private let es256 = JSON.int(-7)
private let passkeysKey = "passkeys"

/// A passkey for another website, kept in the payload of a login item (crypto-spec 7.12).
public struct Passkey: Equatable, Identifiable, Sendable, CustomStringConvertible {
    public let credentialId: String
    public let rpId: String
    public let userHandle: String
    public let userName: String
    /// PKCS#8, base64url.
    let privateKey: String

    public var id: String { credentialId }
    public var description: String { "Passkey(\(rpId))" }

    /// Nil for an entry this app does not understand. It stays in the record untouched.
    init?(_ json: JSON) {
        guard json["algorithm"] == es256,
              let credentialId = json["credentialId"]?.stringValue, !credentialId.isEmpty,
              let rpId = json["rpId"]?.stringValue, !rpId.isEmpty,
              let userHandle = json["userHandle"]?.stringValue,
              let userName = json["userName"]?.stringValue,
              let privateKey = json["privateKey"]?.stringValue
        else { return nil }
        self.credentialId = credentialId
        self.rpId = rpId
        self.userHandle = userHandle
        self.userName = userName
        self.privateKey = privateKey
    }
}

/// What a website gets back from a sign in. The relying party has been checked by iOS.
public struct PasskeyAssertion: Sendable {
    public let credentialId: Data
    public let userHandle: Data
    public let authenticatorData: Data
    /// DER, over the authenticator data and the hash of the client data.
    public let signature: Data
}

/// User present and verified, backup eligible and backed up. The counter stays 0, as the passkey is synced.
func authenticatorData(_ rpId: String) -> Data {
    Data(SHA256.hash(data: Data(rpId.utf8))) + Data([0x1d, 0, 0, 0, 0])
}

public extension Passkey {
    func sign(clientDataHash: Data) throws -> PasskeyAssertion {
        let key = try P256.Signing.PrivateKey(derRepresentation: try Data(base64URL: privateKey))
        let data = authenticatorData(rpId)

        return PasskeyAssertion(
            credentialId: try Data(base64URL: credentialId),
            userHandle: try Data(base64URL: userHandle),
            authenticatorData: data,
            signature: try key.signature(for: data + clientDataHash).derRepresentation
        )
    }
}

public extension Item {
    var passkeys: [Passkey] { (payload[passkeysKey]?.arrayValue ?? []).compactMap(Passkey.init) }
}

/// The payload without one passkey, and without the list when it was the last entry.
func removingPasskey(_ credentialId: String, from payload: JSON) -> JSON {
    var object = payload.objectValue ?? [:]
    let left = (object[passkeysKey]?.arrayValue ?? []).filter { Passkey($0)?.credentialId != credentialId }
    object[passkeysKey] = left.isEmpty ? nil : .array(left)

    return .object(object)
}

/// A passkey that can sign in, with the item it is kept in.
public struct StoredPasskey: Identifiable, Sendable {
    public let itemName: String
    public let passkey: Passkey

    public var id: String { passkey.credentialId }
}

/// The passkeys of a website, limited to those the website names when it names any.
public func passkeys(for rpId: String, allowed: [Data], in items: [Item]) -> [StoredPasskey] {
    let wanted = Set(allowed.map(\.base64URL))

    return items.flatMap { item in
        item.passkeys
            .filter { $0.rpId == rpId && (wanted.isEmpty || wanted.contains($0.credentialId)) }
            .map { StoredPasskey(itemName: item.name, passkey: $0) }
    }
}
