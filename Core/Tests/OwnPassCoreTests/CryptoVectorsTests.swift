import Foundation
import Testing
@testable import OwnPassCore

/// The shared vectors of ownpass/spec, checked out next to this repository under the name `docs`.
private func vectors() throws -> (input: JSON, output: JSON) {
    // Up from this file: OwnPassCoreTests, Tests, Core and this repository.
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { root.deleteLastPathComponent() }
    let json = try JSON.parse(Data(contentsOf: root.appendingPathComponent("docs/test-vectors/crypto-v1.json")))

    return (try json.child("input"), try json.child("output"))
}

struct CryptoVectorsTests {
    @Test func derivesTheRootKeysOfTheVectors() throws {
        let (input, output) = try vectors()
        let kdf = try Kdf(try input.child("kdf"))

        let keys = try deriveRoot(try input.string("password"), kdf)

        #expect(keys.authKey.hex == (try output.string("authKey")))
        #expect(keys.kek.hex == (try output.string("kek")))
    }

    @Test func encryptsTheItemDataOfTheVectors() throws {
        let (input, output) = try vectors()
        let aad = AAD.itemData(try input.string("accountId"), try input.string("itemId"))
        let key = try Data(hex: try input.string("itemKey"))
        let nonce = try Data(hex: try input.child("nonces").string("itemData"))

        let encrypted = try encrypt(key, padPayload(try input.string("payload")), aad: aad, nonce: nonce)

        #expect(encrypted == (try output.string("itemData")))
    }

    @Test func wrapsTheShareKeyOfTheVectors() throws {
        let (input, output) = try vectors()
        let recipient = try input.child("recipient")

        let key = try wrapForRecipient(
            itemKey: try Data(hex: try input.string("itemKey")),
            ownerId: try input.string("accountId"),
            ownerSecret: try Data(hex: try input.string("accountSecretKey")),
            recipientId: try recipient.string("accountId"),
            recipientPublic: try Data(base64URL: try output.string("recipientPublicKey")),
            recordId: try input.string("itemId"),
            nonce: try Data(hex: try input.child("nonces").string("shareKey"))
        )

        #expect(key == (try output.string("shareKey")))
    }

    @Test func showsTheFingerprintAndRecoveryTextOfTheVectors() throws {
        let (input, output) = try vectors()
        let recovery = try Data(hex: try input.string("recoveryKey"))

        let print = fingerprintOf(try output.string("accountPublicKey"))
        let text = (recovery + sha256(recovery).prefix(2)).base32

        #expect(print == (try output.string("accountFingerprint")))
        #expect(text == (try output.string("recoveryKeyText")).replacingOccurrences(of: "-", with: ""))
    }

    @Test func refusesACiphertextUnderAnotherRecord() throws {
        let (input, output) = try vectors()
        let key = try Data(hex: try input.string("itemKey"))
        let data = try output.string("itemData")
        let owner = try input.string("accountId")

        #expect(throws: (any Error).self) { try decrypt(key, data, aad: AAD.itemData(owner, "another")) }
    }

    @Test func refusesALowOrderPublicKey() throws {
        let secret = Data(repeating: 7, count: 32)

        #expect(throws: (any Error).self) { try x25519(secret, Data(repeating: 0, count: 32)) }
    }

    @Test(arguments: [
        Kdf(version: 2, algorithm: "argon2id", memoryKiB: 65536, iterations: 3, parallelism: 1, salt: String(repeating: "0", count: 32)),
        Kdf(version: 1, algorithm: "argon2i", memoryKiB: 65536, iterations: 3, parallelism: 1, salt: String(repeating: "0", count: 32)),
        Kdf(version: 1, algorithm: "argon2id", memoryKiB: 19455, iterations: 3, parallelism: 1, salt: String(repeating: "0", count: 32)),
        Kdf(version: 1, algorithm: "argon2id", memoryKiB: 262145, iterations: 3, parallelism: 1, salt: String(repeating: "0", count: 32)),
        Kdf(version: 1, algorithm: "argon2id", memoryKiB: 65536, iterations: 1, parallelism: 1, salt: String(repeating: "0", count: 32)),
        Kdf(version: 1, algorithm: "argon2id", memoryKiB: 65536, iterations: 11, parallelism: 1, salt: String(repeating: "0", count: 32)),
        Kdf(version: 1, algorithm: "argon2id", memoryKiB: 65536, iterations: 3, parallelism: 2, salt: String(repeating: "0", count: 32)),
        Kdf(version: 1, algorithm: "argon2id", memoryKiB: 65536, iterations: 3, parallelism: 1, salt: "00"),
    ])
    func refusesSettingsOutsideTheTable(kdf: Kdf) {
        #expect(throws: (any Error).self) { try kdf.requireAllowed() }
    }
}
