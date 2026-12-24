import Foundation
import Testing
@testable import OwnPassCore

private func session(_ name: String) -> JSON {
    .object(["accessToken": .string("access-\(name)"), "refreshToken": .string("refresh-\(name)")])
}

@MainActor
struct APIClientTests {
    @Test func refreshesARefusedTokenOnceAndRepeatsTheCall() async throws {
        let transport = FakeTransport { request, _ in
            if request.url.hasSuffix("/v1/auth/refresh") { return (200, session("new")) }

            return request.headers["Authorization"] == "Bearer access-new" ? (200, .object([:])) : (401, .object([:]))
        }
        let api = APIClient(transport: transport, server: "https://vault.example.com")
        api.setSession(try Tokens(session("old")))

        _ = try await api.json("GET", "/v1/server")

        #expect(transport.requests.count == 3)
    }

    @Test func reportsALostSessionWhenTheRefreshIsRefused() async throws {
        let transport = FakeTransport { _, _ in (401, .object([:])) }
        let api = APIClient(transport: transport, server: "https://vault.example.com")
        api.setSession(try Tokens(session("old")))
        var lost = false
        api.onSessionLost = { lost = true }

        await #expect(throws: APIError.self) { try await api.send("GET", "/v1/server") }

        #expect(lost)
    }

    @Test(arguments: ["http://vault.example.com", "  "])
    func refusesAnAddressWithoutHTTPS(input: String) {
        #expect(throws: OwnPassError.self) { try normalizeServerURL(input) }
    }
}
