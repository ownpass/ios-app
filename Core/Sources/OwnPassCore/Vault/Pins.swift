import Foundation

public enum PinState: Sendable {
    case new, pinned, verified, changed
}

/// The public key first seen for an account.
public struct Pin: Codable, Equatable, Sendable {
    public var publicKey: String
    public var verified: Bool

    public init(publicKey: String, verified: Bool) {
        self.publicKey = publicKey
        self.verified = verified
    }
}

/// The key an account offers is not the one pinned for it. Nothing is shared with it or shown from it.
public struct PinChangedError: LocalizedError {
    public let accountId: String
    public let pinned: String
    public let offered: String

    public var errorDescription: String? { "The key of this account changed." }
}

/// Trust on first use: the first key seen for an account is pinned, and a different one is refused until accepted.
/// Pins live on this device only, never on the server (crypto-spec 7.8.6).
public final class Pins {
    private let store: KeyValueStore
    private let key: String
    private var pins: [String: Pin]

    public init(_ store: KeyValueStore, accountId: String) throws {
        self.store = store
        key = "pins \(accountId)"
        pins = try store.load([String: Pin].self, key) ?? [:]
    }

    public func state(_ accountId: String, _ publicKey: String) -> PinState {
        guard let pin = pins[accountId] else { return .new }
        if pin.publicKey != publicKey { return .changed }

        return pin.verified ? .verified : .pinned
    }

    /// Pins a key the first time it is seen. Throws when a different key is pinned already.
    public func check(_ accountId: String, _ publicKey: String) throws {
        switch state(accountId, publicKey) {
        case .changed: throw PinChangedError(accountId: accountId, pinned: pins[accountId]!.publicKey, offered: publicKey)
        case .new: set(accountId, Pin(publicKey: publicKey, verified: false))
        case .pinned, .verified: break
        }
    }

    /// The person compared the fingerprint out of band.
    public func verify(_ accountId: String) {
        if let pin = pins[accountId] { set(accountId, Pin(publicKey: pin.publicKey, verified: true)) }
    }

    /// The person accepted a changed key. It is pinned again and has to be verified again.
    public func accept(_ accountId: String, _ publicKey: String) {
        set(accountId, Pin(publicKey: publicKey, verified: false))
    }

    private func set(_ accountId: String, _ pin: Pin) {
        pins[accountId] = pin
        store.save(pins, key)
    }
}

public func fingerprintOf(_ publicKey: String) -> String {
    (try? fingerprint(Data(base64URL: publicKey))) ?? "not a key"
}
