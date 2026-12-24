import Foundation
import OwnPassCore

/// What the app and its AutoFill extension share. A build signed without the app group (a free Apple ID) still runs:
/// it keeps to itself, and AutoFill is not available.
enum AppGroup {
    static let id = "group.io.github.ownpass.ios"

    static let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)

    static var available: Bool { directory != nil }

    /// Ids, revisions, public keys and settings only.
    static let store: KeyValueStore = DefaultsStore(
        (available ? UserDefaults(suiteName: id) : nil) ?? .standard
    )

    static let snapshot = directory.map(SnapshotFile.init(directory:))
}
