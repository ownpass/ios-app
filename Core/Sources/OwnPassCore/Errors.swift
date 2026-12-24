import Foundation

/// A problem the person can be told about as it is.
public struct OwnPassError: LocalizedError, Equatable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}
