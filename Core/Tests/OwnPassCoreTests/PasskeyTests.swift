import Crypto
import Foundation
import Testing
@testable import OwnPassCore

private func vector() throws -> (input: JSON, output: JSON) {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { root.deleteLastPathComponent() }
    let json = try JSON.parse(Data(contentsOf: root.appendingPathComponent("docs/test-vectors/passkeys-v1.json")))

    return (try json.child("input"), try json.child("output"))
}

private func entry(_ privateKey: String, id: String = "aaaa", rpId: String = "example.com") -> JSON {
    .object([
        "credentialId": .string(id), "rpId": .string(rpId), "userHandle": .string("dXNlcg"), "userName": .string("alice"),
        "userDisplayName": .string("Alice"), "algorithm": .int(-7), "privateKey": .string(privateKey),
        "createdAt": .string("2027-01-02T00:00:00Z"),
    ])
}

struct PasskeyTests {
    @Test func signsTheVectorSoThatItsPublicKeyVerifies() throws {
        let (input, output) = try vector()
        let passkey = try #require(Passkey(entry(try input.string("privateKey"))))
        let hash = Data(SHA256.hash(data: try Data(base64URL: try output.string("clientDataJSON"))))

        let assertion = try passkey.sign(clientDataHash: hash)

        #expect(assertion.authenticatorData.base64URL == (try output.string("authenticatorData")))
        let key = try P256.Signing.PublicKey(derRepresentation: try Data(base64URL: try output.string("publicKey")))
        let signature = try P256.Signing.ECDSASignature(derRepresentation: assertion.signature)
        #expect(key.isValidSignature(signature, for: assertion.authenticatorData + hash))
    }

    @Test func leavesOutEntriesItDoesNotUnderstand() {
        #expect(Passkey(.object(["rpId": .string("example.com")])) == nil)
    }

    @Test func removesOnePasskeyAndKeepsTheRest() {
        let payload = JSON.object(["tag": .int(1), "passkeys": .array([entry("AAAA"), .object(["future": .bool(true)])])])

        let result = removingPasskey("aaaa", from: payload)

        #expect(result == .object(["tag": .int(1), "passkeys": .array([.object(["future": .bool(true)])])]))
    }

    @Test func removesTheKeyWithTheLastPasskey() {
        let payload = JSON.object(["passkeys": .array([entry("AAAA")])])

        let result = removingPasskey("aaaa", from: payload)

        #expect(result == .object([:]))
    }
}
