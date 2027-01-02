import Foundation

/// The vault as the server stores it, kept on the phone for AutoFill, which runs apart from the app and has no session.
/// It holds ciphertext, wrapped keys and public data only (crypto-spec 7.3).
public struct Snapshot: Codable, Sendable {
    public let server: String
    public let account: Account
    public let keys: AccountKeys
    public let types: [JSON]
    public let records: [JSON]

    public init(server: String, account: Account, keys: AccountKeys, types: [JSON], records: [JSON]) {
        self.server = server
        self.account = account
        self.keys = keys
        self.types = types
        self.records = records
    }

    public func unlock(password: String) async throws -> Unlocked {
        let root = try await deriveRootInBackground(password, keys.kdf)

        return try openKeys(kek: root.kek, keys: keys, account: account)
    }

    public func unlock(vaultKey: Data) throws -> Unlocked {
        try openWithVaultKey(vaultKey, keys: keys, account: account)
    }

    /// Records that cannot be read, or whose owner's key changed, are left out. Groups are not items.
    public func logins(_ me: Unlocked, pins: Pins) -> [Login] {
        OwnPassCore.logins(mergeTypes(types), items(me, pins: pins))
    }

    public func items(_ me: Unlocked, pins: Pins) -> [Item] {
        records.compactMap { record in
            try? openRecord(record, me: me) { owner, key in
                // Only the app pins keys, after it showed them to the person.
                guard [.pinned, .verified].contains(pins.state(owner, key)) else { throw OwnPassError("Not pinned") }
            }
        }
        .filter { $0.type != "@group" }
    }
}

public struct SnapshotFile: Sendable {
    public let url: URL

    public init(directory: URL) {
        url = directory.appendingPathComponent("vault.json")
    }

    public func load() -> Snapshot? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
    }

    public func save(_ snapshot: Snapshot) throws {
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS)
        options.insert(.completeFileProtection)
        #endif
        try JSONEncoder().encode(snapshot).write(to: url, options: options)
    }

    public func delete() {
        try? FileManager.default.removeItem(at: url)
    }
}
