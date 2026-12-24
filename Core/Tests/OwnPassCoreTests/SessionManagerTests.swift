import Foundation
import Testing
@testable import OwnPassCore

@MainActor
struct SessionManagerTests {
    @Test func logsInWithTheClientIdOfThisApp() async throws {
        let salt = String(repeating: "0", count: 32)
        let transport = FakeTransport { request, _ in
            if request.url.contains("/v1/auth/prelogin") {
                return (200, .object(["kdf": .object([
                    "version": .int(1), "algorithm": .string("argon2id"), "memoryKiB": .int(19456),
                    "iterations": .int(2), "parallelism": .int(1), "salt": .string(salt),
                ])]))
            }

            return (200, .object(["status": .string("mfa_required"), "pendingToken": .string("pending")]))
        }
        let sut = SessionManager(transport: transport, devices: DeviceStore(MemoryStore()))

        let step = try await sut.login(server: "vault.example.com", email: " Alice@Example.com ", password: "secret")

        let body = try JSON.parse(try #require(transport.requests.last?.body))
        #expect(body["client"]?.stringValue == "ios-app")
        #expect(body["email"]?.stringValue == "alice@example.com")
        guard case .mfa = step else {
            Issue.record("Expected the second factor")

            return
        }
    }
}
