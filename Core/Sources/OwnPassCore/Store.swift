import Foundation

/// Small values the app remembers between launches. Never a password, key, session token or plaintext.
public protocol KeyValueStore: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
}

public final class DefaultsStore: KeyValueStore {
    private let defaults: UserDefaults

    public init(_ defaults: UserDefaults) {
        self.defaults = defaults
    }

    public func data(forKey key: String) -> Data? { defaults.data(forKey: key) }

    public func set(_ data: Data?, forKey key: String) { defaults.set(data, forKey: key) }
}

public final class MemoryStore: KeyValueStore {
    private var values: [String: Data] = [:]

    public init() {}

    public func data(forKey key: String) -> Data? { values[key] }

    public func set(_ data: Data?, forKey key: String) { values[key] = data }
}

extension KeyValueStore {
    /// Damaged content throws: starting empty would silently forget every pin.
    func load<Value: Decodable>(_ type: Value.Type, _ key: String) throws -> Value? {
        try data(forKey: key).map { try JSONDecoder().decode(type, from: $0) }
    }

    func save<Value: Encodable>(_ value: Value, _ key: String) {
        set(try? JSONEncoder().encode(value), forKey: key)
    }
}

/// The proof that this phone is a known device of an account.
public struct KnownDevice: Codable, Equatable {
    public let id: String
    public let token: String
}

/// What the login screen starts with.
public struct LastLogin: Codable, Equatable {
    public let server: String
    public let email: String
}

public struct DeviceStore {
    private let store: KeyValueStore

    public init(_ store: KeyValueStore) {
        self.store = store
    }

    public func device(server: String, email: String) -> KnownDevice? {
        (try? store.load(KnownDevice.self, "device \(server) \(email)")) ?? nil
    }

    public func saveDevice(server: String, email: String, device: KnownDevice) {
        store.save(device, "device \(server) \(email)")
    }

    public func lastLogin() -> LastLogin? {
        (try? store.load(LastLogin.self, "lastLogin")) ?? nil
    }

    public func saveLastLogin(_ login: LastLogin) {
        store.save(login, "lastLogin")
    }
}
