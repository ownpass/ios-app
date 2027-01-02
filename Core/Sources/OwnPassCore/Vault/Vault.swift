import Foundation

/// What this device has seen of a record, to notice a server that goes back in time (crypto-spec 7.5).
public struct Seen: Codable, Equatable {
    public let revision: Int
    public let deleted: Bool
}

public struct SyncReport: Equatable {
    /// Things that look like a misbehaving server. The person is told, and nothing is overwritten.
    public var warnings: [String] = []
    /// Ids of records that could not be decrypted.
    public var unreadable: [String] = []
}

/// `conflictCopy` is set when someone else changed the record first: the edit was kept as that new item.
public struct SaveResult {
    public let item: Item
    public var conflictCopy: Item?
}

/// A share with the item key wrapped for its recipient, ready to upload.
public struct WrappedShare {
    public let recipientId: String
    public let access: Access
    public let key: String
}

public struct ChangedKey: Equatable {
    public let pinned: String
    public let offered: String
}

/// The decrypted records of one unlocked session, and everything that changes them. Drop it when the session locks.
@MainActor
public final class Vault {
    private let api: APIClient
    private let me: Unlocked
    private let store: KeyValueStore
    public let pins: Pins

    public private(set) var items: [String: Item] = [:]
    public private(set) var types: [ItemType] = builtinTypes
    /// The definitions as the server sent them, for the copy that AutoFill reads.
    public private(set) var rawTypes: [JSON] = []
    /// The records behind `items` as the server stores them, so ciphertext only.
    public private(set) var records: [String: JSON] = [:]
    /// Owners whose key changed since it was pinned. Their items are not shown until the person decides.
    public private(set) var blocked: [String: ChangedKey] = [:]

    public var accountId: String { me.account.id }

    private var cursor: String?
    private var seen: [String: Seen]

    public init(api: APIClient, me: Unlocked, store: KeyValueStore, pins: Pins) throws {
        self.api = api
        self.me = me
        self.store = store
        self.pins = pins
        seen = try store.load([String: Seen].self, "seen \(me.account.id)") ?? [:]
    }

    public func loadTypes() async throws {
        rawTypes = try await api.json("GET", "/v1/item-types").arrayValue ?? []
        types = mergeTypes(rawTypes)
    }

    /// Brings the records up to date with the change feed, or does a full sync when there is no cursor yet.
    public func sync() async throws -> SyncReport {
        var report = SyncReport()
        defer { saveSeen() }
        do {
            try await pull(&report)
        } catch let error as APIError where error.status == 410 {
            // The server forgot the position we kept: read everything again instead of trusting our copy.
            cursor = nil
            try await pull(&report)
        }

        return report
    }

    /// After the person accepted a changed key: read everything again, now with the new pin.
    public func resync() async throws -> SyncReport {
        cursor = nil
        blocked = [:]

        return try await sync()
    }

    private func pull(_ report: inout SyncReport) async throws {
        let full = cursor == nil
        var present: Set<String> = []
        var next = cursor
        var more = true
        while more {
            var query = [("limit", "200")]
            if let next { query.append(("since", next)) }
            let page = try await api.json("GET", "/v1/records", query: query)
            for record in try page.list("records") {
                present.insert(try record.string("id"))
                try apply(record, &report)
            }
            next = try page.string("cursor")
            more = try page.bool("hasMore")
        }

        if full {
            for item in items.values.filter({ !present.contains($0.id) }) {
                // A shared record may leave the list when the share ends. One of ours may not just disappear.
                if item.access == .owner, seen[item.id]?.deleted == false {
                    report.warnings.append("The server dropped \"\(item.name)\" without telling you it was deleted.")
                }
                drop(item.id)
            }
        }
        cursor = next
    }

    private func apply(_ record: JSON, _ report: inout SyncReport) throws {
        let id = try record.string("id")
        let revision = try record.int("revision")
        let before = seen[id]
        if let deletedAt = record["deletedAt"], !deletedAt.isNull {
            drop(id)
            // Only our own delete is for good. A share that ended can be given again (crypto-spec 7.8.5).
            let gone = try before?.deleted == true || record.string("ownerId") == accountId
            seen[id] = Seen(revision: max(revision, before?.revision ?? 0), deleted: gone)

            return
        }
        if before?.deleted == true {
            report.warnings.append("The server sent back a record that was deleted. It was ignored.")

            return
        }
        if let before, revision < before.revision {
            report.warnings.append("The server sent an older version of a record than this device saw before. It was ignored.")

            return
        }
        do {
            _ = keep(try open(record), record)
        } catch let error as PinChangedError {
            blocked[error.accountId] = ChangedKey(pinned: error.pinned, offered: error.offered)
            items.values.filter { $0.ownerId == error.accountId }.forEach { drop($0.id) }
        } catch {
            report.unreadable.append(id)
        }
    }

    private func open(_ record: JSON) throws -> Item {
        try openRecord(record, me: me, checkPin: pins.check)
    }

    public func create(type: String, name: String, fields: [String: String]) async throws -> Item {
        let item = try await createFrom(.object([
            "v": .int(1), "type": .string(type), "name": .string(name),
            "fields": .object(fields.filter { !$0.value.isEmpty }.mapValues(JSON.string)),
        ]))
        saveSeen()

        return item
    }

    private func createFrom(_ payload: JSON) async throws -> Item {
        let id = uuidv7()
        let itemKey = randomBytes(32)
        let record = try await api.json("POST", "/v1/records", body: .object([
            "id": .string(id),
            "key": .string(try encrypt(me.vaultKey, itemKey, aad: AAD.itemKey(accountId, id))),
            "data": .string(try seal(itemKey, accountId, id, payload)),
        ]))

        return keep(try open(record), record)
    }

    /// Saves an edit of `item` as it was when the person started editing. An empty value removes a field. When the record
    /// changed since, nothing is overwritten: if the contents differ, our version is kept as a new item named
    /// "(conflict)" and the server's version stays (crypto-spec 7.6).
    public func update(_ item: Item, name: String, fields: [String: String]) async throws -> SaveResult {
        var payload = item.payload.objectValue ?? [:]
        var values = payload["fields"]?.objectValue ?? [:]
        for (field, value) in fields { values[field] = value.isEmpty ? nil : .string(value) }
        payload["fields"] = .object(values)
        payload["name"] = .string(name)
        defer { saveSeen() }
        do {
            let body = JSON.object(["data": .string(try seal(item.itemKey, item.ownerId, item.id, .object(payload)))])
            let record = try await api.json("PUT", "/v1/records/\(item.id)", body: body, headers: ifMatch(item))

            return SaveResult(item: keep(try open(record), record))
        } catch let error as APIError where error.status == 412 {}

        let record = try await api.json("GET", "/v1/records/\(item.id)")
        let latest = keep(try open(record), record)
        if latest.name == name, sameFields(latest.payload["fields"], payload["fields"]) { return SaveResult(item: latest) }

        // The groups of an item are sealed to its record id (crypto-spec 7.9), so a copy starts without them.
        payload["sharing"] = nil
        payload["name"] = .string("\(name) (conflict)")

        return SaveResult(item: latest, conflictCopy: try await createFrom(.object(payload)))
    }

    /// Takes a passkey off an item. Not worth a conflict copy: a record changed elsewhere fails with 412.
    public func removePasskey(_ item: Item, credentialId: String) async throws {
        let data = try seal(item.itemKey, item.ownerId, item.id, removingPasskey(credentialId, from: item.payload))
        let record = try await api.json("PUT", "/v1/records/\(item.id)", body: .object(["data": .string(data)]), headers: ifMatch(item))
        defer { saveSeen() }
        _ = keep(try open(record), record)
    }

    /// Deletes one of our own records: the server keeps a tombstone so other devices learn of it.
    public func delete(_ item: Item) async throws {
        try await api.send("DELETE", "/v1/records/\(item.id)", headers: ifMatch(item))
        forget(item.id, Seen(revision: item.revision + 1, deleted: true))
    }

    /// Removes a record somebody shared with us from our own list. The owner keeps it.
    public func leave(_ item: Item) async throws {
        try await api.send("DELETE", "/v1/records/\(item.id)/shares/\(accountId)")
        forget(item.id, Seen(revision: item.revision, deleted: false))
    }

    /// Replaces the item key (crypto-spec 7.8.5). `wrap` makes a share key for every recipient that stays. The server
    /// deletes every other share in the same step, so a removed person cannot read later edits.
    public func rotate(_ item: Item, wrap: (Data) throws -> [WrappedShare]) async throws -> Item {
        let itemKey = randomBytes(32)
        let shares = try wrap(itemKey).map {
            JSON.object([
                "recipientId": .string($0.recipientId), "access": .string($0.access.rawValue), "key": .string($0.key),
            ])
        }
        let body = JSON.object([
            "key": .string(try encrypt(me.vaultKey, itemKey, aad: AAD.itemKey(accountId, item.id))),
            "data": .string(try seal(itemKey, accountId, item.id, item.payload)),
            "shares": .array(shares),
        ])
        let record = try await api.json("POST", "/v1/records/\(item.id)/rotate", body: body, headers: ifMatch(item))
        defer { saveSeen() }

        return keep(try open(record), record)
    }

    /// Takes over the shares of an item after they changed on the server.
    func sharesChanged(_ id: String, _ change: ([Share]) -> [Share]) {
        if var item = items[id] {
            item.shares = change(item.shares)
            items[id] = item
        }
    }

    private func sameFields(_ a: JSON?, _ b: JSON?) -> Bool {
        let first = a?.objectValue ?? [:]
        let second = b?.objectValue ?? [:]

        return Set(first.keys).union(second.keys).allSatisfy {
            (first[$0]?.stringValue ?? "") == (second[$0]?.stringValue ?? "")
        }
    }

    private func ifMatch(_ item: Item) -> [String: String] {
        ["If-Match": "\"\(item.revision)\""]
    }

    private func seal(_ itemKey: Data, _ ownerId: String, _ id: String, _ payload: JSON) throws -> String {
        try encrypt(itemKey, padPayload(payload.text), aad: AAD.itemData(ownerId, id))
    }

    private func keep(_ item: Item, _ record: JSON) -> Item {
        // Sharing groups (crypto-spec 7.9) are records but not items. This app does not manage them yet.
        if item.type == "@group" {
            drop(item.id)
        } else {
            items[item.id] = item
            records[item.id] = record
        }
        seen[item.id] = Seen(revision: item.revision, deleted: false)

        return item
    }

    private func drop(_ id: String) {
        items[id] = nil
        records[id] = nil
    }

    private func forget(_ id: String, _ last: Seen) {
        drop(id)
        seen[id] = last
        saveSeen()
    }

    private func saveSeen() {
        store.save(seen, "seen \(accountId)")
    }
}
