import Foundation
@testable import OwnPassCore

/// Answers requests from a closure, and remembers them.
final class FakeTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [HTTPRequest] = []
    private let answer: @Sendable (HTTPRequest, Int) -> (Int, JSON)

    init(_ answer: @escaping @Sendable (HTTPRequest, Int) -> (Int, JSON)) {
        self.answer = answer
    }

    var requests: [HTTPRequest] { lock.withLock { log } }

    func execute(_ request: HTTPRequest) async throws -> HTTPResponse {
        let index = lock.withLock {
            log.append(request)

            return log.count - 1
        }
        let (status, body) = answer(request, index)

        return HTTPResponse(status: status, body: body.data())
    }
}

let aliceId = "0193a7c0-0000-7000-8000-000000000001"

func alice() throws -> Unlocked {
    let secret = Data(repeating: 2, count: 32)
    let account = Account(
        id: aliceId, name: "Alice", email: "alice@example.com", role: "user", mfaEnabled: false,
        publicKey: try x25519PublicKey(secret).base64URL
    )
    let kdf = Kdf(version: 1, algorithm: "argon2id", memoryKiB: 19456, iterations: 2, parallelism: 1, salt: String(repeating: "0", count: 32))
    let keys = AccountKeys(accountId: aliceId, kdf: kdf, protectedVaultKey: "", encryptedPrivateKey: "")

    return Unlocked(account: account, keys: keys, vaultKey: Data(repeating: 1, count: 32), secretKey: secret)
}

/// A record of Alice as the server would return it.
func record(_ id: String, revision: Int, password: String, deleted: Bool = false) throws -> JSON {
    let me = try alice()
    let itemKey = Data(repeating: 3, count: 32)
    let payload = JSON.object([
        "v": .int(1), "type": .string("login"), "name": .string("Example"), "extra": .string("kept"),
        "fields": .object(["password": .string(password), "url": .string("https://example.com")]),
    ])

    return .object([
        "id": .string(id), "ownerId": .string(aliceId), "revision": .int(revision), "access": .string("owner"),
        "keyType": .string("vault"), "createdAt": .string("2026-01-01T00:00:00Z"), "updatedAt": .string("2026-01-01T00:00:00Z"),
        "deletedAt": deleted ? .string("2026-01-02T00:00:00Z") : .null,
        "key": .string(try encrypt(me.vaultKey, itemKey, aad: AAD.itemKey(aliceId, id))),
        "data": .string(try encrypt(itemKey, padPayload(payload.text), aad: AAD.itemData(aliceId, id))),
    ])
}

func page(_ records: [JSON]) -> JSON {
    .object(["records": .array(records), "cursor": .string("1"), "hasMore": .bool(false)])
}
