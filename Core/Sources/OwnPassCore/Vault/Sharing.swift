import Foundation

public struct DirectoryEntry: Equatable, Sendable {
    public let id: String
    public let name: String
    public let email: String
    public let publicKey: String
}

/// Someone on the server, with what this device knows about their key.
public struct Person: Identifiable, Equatable {
    public let entry: DirectoryEntry
    public let fingerprint: String
    public let state: PinState

    public var id: String { entry.id }
}

public struct Recipient: Identifiable {
    public let person: Person
    public let access: Access

    public var id: String { person.id }
}

/// Everything the owner of a record does with other accounts: find them, check their keys, share, change, revoke.
@MainActor
public final class Sharing {
    private let api: APIClient
    private let vault: Vault
    private let me: Unlocked
    private var directory: [String: DirectoryEntry] = [:]

    public init(api: APIClient, vault: Vault, me: Unlocked) {
        self.api = api
        self.vault = vault
        self.me = me
    }

    /// All active accounts. A self-hosted server is small, and the app needs every key to rotate a record.
    public func loadDirectory() async throws {
        var all: [String: DirectoryEntry] = [:]
        var cursor: String?
        repeat {
            var query = [("limit", "100")]
            if let cursor { query.append(("cursor", cursor)) }
            let page = try await api.json("GET", "/v1/directory", query: query)
            for json in try page.list("items") {
                let entry = DirectoryEntry(
                    id: try json.string("id"), name: try json.string("name"), email: try json.string("email"),
                    publicKey: try json.string("publicKey")
                )
                all[entry.id] = entry
            }
            cursor = page["nextCursor"]?.stringValue
        } while cursor != nil
        directory = all
    }

    /// Nil when the account is not in the directory (deactivated, for one).
    public func name(of accountId: String) -> String? { directory[accountId]?.name }

    /// The account with exactly this address, other than our own.
    public func find(email: String) -> Person? {
        let needle = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return directory.values.first { $0.id != vault.accountId && $0.email.lowercased() == needle }.map(person)
    }

    /// Everyone an item is shared with that the directory knows.
    public func recipients(_ item: Item) -> [Recipient] {
        item.shares.compactMap { share in
            directory[share.recipientId].map { Recipient(person: person($0), access: share.access) }
        }
    }

    public func share(_ item: Item, with accountId: String, access: Access) async throws {
        guard item.ownerId == vault.accountId, access != .owner else {
            throw OwnPassError("Only the owner can share an item.")
        }
        let entry = try trusted(accountId)
        let share = try Share(try await api.json("POST", "/v1/records/\(item.id)/shares", body: .object([
            "recipientId": .string(accountId),
            "access": .string(access.rawValue),
            "key": .string(try wrap(item.id, entry, item.itemKey)),
        ])))
        vault.sharesChanged(item.id) { $0.filter { $0.recipientId != accountId } + [share] }
    }

    public func setAccess(_ item: Item, _ accountId: String, _ access: Access) async throws {
        guard access != .owner else { throw OwnPassError("Unknown access level") }
        let share = try Share(try await api.json(
            "PATCH", "/v1/records/\(item.id)/shares/\(accountId)", body: .object(["access": .string(access.rawValue)])
        ))
        vault.sharesChanged(item.id) { $0.map { $0.recipientId == accountId ? share : $0 } }
    }

    /// Stops sharing with some people. The item key is replaced and everyone who stays gets the new one, so the people
    /// removed cannot read later edits. They may have kept a copy of what they already saw.
    public func revoke(_ item: Item, _ accountIds: Set<String>) async throws {
        // All keys are checked before any is used.
        let staying = try item.shares.filter { !accountIds.contains($0.recipientId) }
            .map { ($0, try trusted($0.recipientId)) }
        _ = try await vault.rotate(item) { itemKey in
            try staying.map { share, entry in
                WrappedShare(recipientId: share.recipientId, access: share.access, key: try wrap(item.id, entry, itemKey))
            }
        }
    }

    private func person(_ entry: DirectoryEntry) -> Person {
        Person(entry: entry, fingerprint: fingerprintOf(entry.publicKey), state: vault.pins.state(entry.id, entry.publicKey))
    }

    /// Refuses a key that differs from the pin, and pins one that is new (trust on first use).
    private func trusted(_ accountId: String) throws -> DirectoryEntry {
        guard let entry = directory[accountId] else { throw OwnPassError("This account is not on the server any more.") }
        try vault.pins.check(entry.id, entry.publicKey)

        return entry
    }

    private func wrap(_ recordId: String, _ entry: DirectoryEntry, _ itemKey: Data) throws -> String {
        try wrapForRecipient(
            itemKey: itemKey, ownerId: vault.accountId, ownerSecret: me.secretKey, recipientId: entry.id,
            recipientPublic: try Data(base64URL: entry.publicKey), recordId: recordId
        )
    }
}
