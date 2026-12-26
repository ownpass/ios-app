import Foundation
import Testing
@testable import OwnPassCore

/// Holds the folder document as the server does.
private final class FolderServer: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: JSON = .null
    private var revision = 0

    var data: String? { lock.withLock { stored.stringValue } }

    func transport() -> FakeTransport {
        FakeTransport { [self] request, _ in
            lock.withLock {
                if request.method == "GET" { return (200, .object(["data": stored, "revision": .int(revision)])) }
                let body = try? JSON.parse(request.body ?? Data())
                if body?["expectedRevision"]?.intValue != revision { return (412, .object([:])) }
                stored = body?["data"] ?? .null
                revision += 1

                return (200, .object(["revision": .int(revision)]))
            }
        }
    }
}

@MainActor
private func folders(_ server: FolderServer) async throws -> Folders {
    let sut = Folders(api: APIClient(transport: server.transport(), server: "https://vault.example.com"), me: try alice())
    try await sut.load()

    return sut
}

@MainActor
private func paths(_ sut: Folders) -> [String] {
    sut.tree().map { sut.path($0.id).map(\.name).joined(separator: "/") }
}

@MainActor
struct FoldersTests {
    @Test func readsBackWhatAnotherDeviceWrote() async throws {
        let server = FolderServer()
        let writer = try await folders(server)
        let work = try await writer.create("Work", parent: nil)
        try await writer.create("Servers", parent: work)

        let reader = try await folders(server)

        #expect(paths(reader) == ["Work", "Work/Servers"])
        #expect(server.data?.contains("Work") == false)
    }

    @Test func makesTheChangeAgainWhenAnotherDeviceWroteFirst() async throws {
        let server = FolderServer()
        let first = try await folders(server)
        let second = try await folders(server)
        try await first.create("Home", parent: nil)

        try await second.create("Work", parent: nil)

        #expect(paths(second) == ["Home", "Work"])
    }

    @Test func movesWhatIsInADeletedFolderUp() async throws {
        // Arrange
        let sut = try await folders(FolderServer())
        let work = try await sut.create("Work", parent: nil)
        let servers = try await sut.create("Servers", parent: work)
        try await sut.place("record", in: servers)

        // Act
        try await sut.remove(servers)

        // Assert
        #expect(sut.folderOf("record") == work)
    }

    @Test func takesARecordOutOfItsFolder() async throws {
        let sut = try await folders(FolderServer())
        try await sut.place("record", in: try await sut.create("Work", parent: nil))

        try await sut.place("record", in: nil)

        #expect(sut.folderOf("record") == nil)
    }

    @Test func refusesToMoveAFolderIntoItself() async throws {
        let sut = try await folders(FolderServer())
        let work = try await sut.create("Work", parent: nil)
        let servers = try await sut.create("Servers", parent: work)

        await #expect(throws: (any Error).self) { try await sut.update(work, name: "Work", parent: servers) }
    }
}
