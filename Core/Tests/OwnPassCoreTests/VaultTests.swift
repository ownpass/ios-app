import Foundation
import Testing
@testable import OwnPassCore

@MainActor
private func vault(_ transport: FakeTransport) throws -> Vault {
    let store = MemoryStore()

    return try Vault(
        api: APIClient(transport: transport, server: "https://vault.example.com"),
        me: try alice(), store: store, pins: try Pins(store, accountId: aliceId)
    )
}

@MainActor
struct VaultTests {
    @Test func decryptsTheRecordsOfASync() async throws {
        let first = try record("r1", revision: 1, password: "hunter2")
        let sut = try vault(FakeTransport { _, _ in (200, page([first])) })

        let report = try await sut.sync()

        #expect(report == SyncReport())
        #expect(sut.items["r1"]?.fields["password"] == "hunter2")
    }

    @Test func ignoresAnOlderRevisionAndWarns() async throws {
        let newer = try record("r1", revision: 2, password: "new")
        let older = try record("r1", revision: 1, password: "old")
        let sut = try vault(FakeTransport { _, index in (200, page([index == 0 ? newer : older])) })
        _ = try await sut.sync()

        let report = try await sut.sync()

        #expect(report.warnings.count == 1)
        #expect(sut.items["r1"]?.fields["password"] == "new")
    }

    @Test func keepsUnknownPayloadKeysOnAnEdit() async throws {
        let first = try record("r1", revision: 1, password: "old")
        let transport = FakeTransport { request, _ in (200, request.method == "PUT" ? first : page([first])) }
        let sut = try vault(transport)
        _ = try await sut.sync()

        _ = try await sut.update(try #require(sut.items["r1"]), name: "Renamed", fields: ["password": "new"])

        let sent = try JSON.parse(try #require(transport.requests.last?.body))
        let itemKey = Data(repeating: 3, count: 32)
        let payload = try JSON.parse(try decrypt(itemKey, try sent.string("data"), aad: AAD.itemData(aliceId, "r1")))
        #expect(payload["extra"]?.stringValue == "kept")
        #expect(payload["name"]?.stringValue == "Renamed")
    }

    @Test func offersTheLoginsOfASnapshot() throws {
        let me = try alice()
        let snapshot = Snapshot(
            server: "https://vault.example.com", account: me.account, keys: me.keys, types: [],
            records: [try record("r1", revision: 1, password: "hunter2")]
        )

        let logins = snapshot.logins(me, pins: try Pins(MemoryStore(), accountId: aliceId))

        #expect(logins.map(\.password) == ["hunter2"])
        #expect(logins.first?.isFor("https://example.com") == true)
        #expect(logins.first?.isFor("https://login.example.com") == false)
    }
}
