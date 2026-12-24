import Foundation

/// Any JSON value. Records and payloads are kept as this, so that keys this app does not know survive a rewrite
/// (crypto-spec 7.2).
public enum JSON: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSON])
    case object([String: JSON])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSON].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSON].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    public static func parse(_ data: Data) throws -> JSON {
        try JSONDecoder().decode(JSON.self, from: data)
    }

    public static func parse(_ text: String) throws -> JSON {
        try parse(Data(text.utf8))
    }

    public func data() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]

        // Only a number that is not finite cannot be encoded, and JSON text never holds one.
        return (try? encoder.encode(self)) ?? Data()
    }

    public var text: String { String(decoding: data(), as: UTF8.self) }

    public subscript(key: String) -> JSON? {
        if case .object(let object) = self { return object[key] }

        return nil
    }

    public var stringValue: String? {
        if case .string(let value) = self { return value }

        return nil
    }

    public var intValue: Int? {
        if case .int(let value) = self { return value }

        return nil
    }

    public var boolValue: Bool? {
        if case .bool(let value) = self { return value }

        return nil
    }

    public var arrayValue: [JSON]? {
        if case .array(let value) = self { return value }

        return nil
    }

    public var objectValue: [String: JSON]? {
        if case .object(let value) = self { return value }

        return nil
    }

    public var isNull: Bool { self == .null }

    // Readers for values that have to be there.

    public func string(_ key: String) throws -> String {
        guard let value = self[key]?.stringValue else { throw JSONShapeError(key: key) }

        return value
    }

    public func int(_ key: String) throws -> Int {
        guard let value = self[key]?.intValue else { throw JSONShapeError(key: key) }

        return value
    }

    public func bool(_ key: String) throws -> Bool {
        guard let value = self[key]?.boolValue else { throw JSONShapeError(key: key) }

        return value
    }

    public func child(_ key: String) throws -> JSON {
        guard let value = self[key], value.objectValue != nil else { throw JSONShapeError(key: key) }

        return value
    }

    public func list(_ key: String) throws -> [JSON] {
        guard let value = self[key]?.arrayValue else { throw JSONShapeError(key: key) }

        return value
    }
}

/// An answer that lacks something it must have.
public struct JSONShapeError: LocalizedError {
    public let key: String

    public var errorDescription: String? { "The server sent an answer without \"\(key)\"." }
}
