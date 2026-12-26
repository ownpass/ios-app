import Foundation

/// `parent` is nil at the top.
public struct Folder: Equatable, Identifiable {
    public let id: String
    public let name: String
    public var parent: String?
    public var depth = 0
}

public let maxFolderName = 100

/// The folders of the signed in account and which record is in which (crypto-spec 7.11). They are private to it, also
/// for shared records.
@MainActor
public final class Folders {
    private static let path = "/v1/account/folders"
    private static let attempts = 3

    private let api: APIClient
    private let me: Unlocked
    /// Keys this app does not know stay as they are.
    private var doc = Folders.empty
    private var revision = 0

    /// False until loaded, and on a server that has no folders.
    public private(set) var available = false

    public init(api: APIClient, me: Unlocked) {
        self.api = api
        self.me = me
    }

    public func load() async throws {
        let stored: JSON
        do {
            stored = try await api.json("GET", Self.path)
        } catch let error as APIError where error.status == 404 {
            available = false

            return
        }
        // An older one than seen before is a server going back in time.
        let number = try stored.int("revision")
        if number >= revision {
            if let data = stored["data"]?.stringValue {
                doc = try Self.parse(try decrypt(key, data, aad: AAD.folders(me.account.id)))
            } else {
                doc = Self.empty
            }
            revision = number
        }
        available = true
    }

    /// The folders inside one folder, or at the top, by name.
    public func children(_ parent: String?) -> [Folder] {
        Self.all(doc)
            .filter { Self.parent(in: doc, of: $0.id) == parent }
            .map { Folder(id: $0.id, name: $0.name, parent: parent) }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    /// Every folder, each followed by what is inside it.
    public func tree() -> [Folder] {
        func walk(_ parent: String?, _ depth: Int) -> [Folder] {
            children(parent).flatMap { folder -> [Folder] in
                var entry = folder
                entry.depth = depth

                return [entry] + walk(folder.id, depth + 1)
            }
        }

        return walk(nil, 0)
    }

    public func get(_ id: String) -> Folder? {
        Self.all(doc).first { $0.id == id }.map { Folder(id: $0.id, name: $0.name, parent: Self.parent(in: doc, of: id)) }
    }

    /// The folders from the top down to this one.
    public func path(_ id: String?) -> [Folder] {
        guard let folder = id.flatMap(get) else { return [] }

        return path(folder.parent) + [folder]
    }

    /// The folder a record is in, nil for none.
    public func folderOf(_ recordId: String) -> String? {
        let id = doc["items"]?[recordId]?.stringValue

        return Self.all(doc).contains { $0.id == id } ? id : nil
    }

    @discardableResult
    public func create(_ name: String, parent: String?) async throws -> String {
        let id = UUID().uuidString.lowercased()
        let clean = try Self.cleanName(name)
        try await change { folders, _ in
            folders.append(.object(["id": .string(id), "name": .string(clean), "parent": Self.value(parent)]))
        }

        return id
    }

    /// Renames a folder, moves it, or both.
    public func update(_ id: String, name: String, parent: String?) async throws {
        let clean = try Self.cleanName(name)
        try await change { folders, _ in
            guard let index = folders.firstIndex(where: { $0["id"]?.stringValue == id }),
                  var folder = folders[index].objectValue
            else { throw OwnPassError("That folder is gone.") }
            let current = JSON.object(["folders": .array(folders)])
            var above = parent
            while let next = above {
                if next == id { throw OwnPassError("A folder cannot be moved into itself.") }
                above = Self.parent(in: current, of: next)
            }
            folder["name"] = .string(clean)
            folder["parent"] = Self.value(parent)
            folders[index] = .object(folder)
        }
    }

    /// Deletes a folder. What was in it moves up one level.
    public func remove(_ id: String) async throws {
        try await change { folders, items in
            guard folders.contains(where: { $0["id"]?.stringValue == id }) else { return }
            let up = Self.parent(in: .object(["folders": .array(folders)]), of: id)
            folders = folders.compactMap { entry in
                guard var folder = entry.objectValue, folder["id"]?.stringValue != id else { return nil }
                if folder["parent"]?.stringValue == id { folder["parent"] = Self.value(up) }

                return .object(folder)
            }
            for (record, folder) in items where folder.stringValue == id {
                items[record] = up.map { .string($0) }
            }
        }
    }

    /// Puts a record in a folder, or in none with nil.
    public func place(_ recordId: String, in folder: String?) async throws {
        try await change { folders, items in
            if let folder, !folders.contains(where: { $0["id"]?.stringValue == folder }) {
                throw OwnPassError("That folder is gone.")
            }
            items[recordId] = folder.map { .string($0) }
        }
    }

    /// Applies a change and stores the result. When another device wrote first, its document is read and the change is
    /// made again on top of it.
    private func change(_ apply: (inout [JSON], inout [String: JSON]) throws -> Void) async throws {
        if !available { try await load() }
        if !available { throw OwnPassError("This server has no folders yet.") }
        var attempt = 1
        while true {
            var next = doc.objectValue ?? [:]
            var folders = next["folders"]?.arrayValue ?? []
            var items = next["items"]?.objectValue ?? [:]
            try apply(&folders, &items)
            next["folders"] = .array(folders)
            next["items"] = .object(items)
            let written = JSON.object(next)
            let data = try encrypt(key, padPayload(written.text), aad: AAD.folders(me.account.id))
            do {
                let stored = try await api.json(
                    "PUT", Self.path, body: .object(["data": .string(data), "expectedRevision": .int(revision)])
                )
                doc = written
                revision = try stored.int("revision")

                return
            } catch let error as APIError where error.status == 412 || error.status == 413 {
                if error.status == 413 { throw OwnPassError("There are too many folders and filed items to store.") }
                if attempt >= Self.attempts { throw OwnPassError("The folders keep changing elsewhere. Try again.") }
                attempt += 1
                try await load()
            }
        }
    }

    // From the account key and not the vault key, so that rotating the vault key leaves it readable.
    private var key: Data { hkdf(me.secretKey, "ownpass/v1/folders") }

    private static var empty: JSON { .object(["v": .int(1), "folders": .array([]), "items": .object([:])]) }

    private static func parse(_ data: Data) throws -> JSON {
        let value = try JSON.parse(data)
        guard value["v"]?.intValue == 1 else { throw OwnPassError("The folders were written by a newer version of OwnPass.") }
        guard let folders = value["folders"]?.arrayValue, value["items"]?.objectValue != nil,
              folders.allSatisfy({ $0["id"]?.stringValue != nil && $0["name"]?.stringValue != nil })
        else { throw OwnPassError("The folders are damaged.") }

        return value
    }

    private static func value(_ parent: String?) -> JSON { parent.map { .string($0) } ?? .null }

    private static func all(_ doc: JSON) -> [Folder] {
        (doc["folders"]?.arrayValue ?? []).compactMap { entry in
            guard let id = entry["id"]?.stringValue, let name = entry["name"]?.stringValue else { return nil }

            return Folder(id: id, name: name, parent: entry["parent"]?.stringValue)
        }
    }

    /// The parent a folder is shown under. One that is missing, or leads in a circle, puts the folder at the top.
    private static func parent(in doc: JSON, of id: String) -> String? {
        let byId = Dictionary(all(doc).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let parent = byId[id]?.parent
        var seen: Set<String> = [id]
        var next = parent
        while let current = next {
            if !seen.insert(current).inserted || byId[current] == nil { return nil }
            next = byId[current]?.parent
        }

        return parent
    }

    private static func cleanName(_ name: String) throws -> String {
        let clean = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxFolderName))
        if clean.isEmpty { throw OwnPassError("A folder needs a name.") }

        return clean
    }
}
