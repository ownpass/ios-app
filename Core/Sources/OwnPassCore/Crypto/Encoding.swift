import Foundation

private let base64URLCharacters = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
private let base32Alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")

/// Byte and text encodings used by the OwnPass formats.
public extension Data {
    var base64URL: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    init(base64URL text: String) throws {
        guard text.allSatisfy(base64URLCharacters.contains) else { throw OwnPassError("Not base64url") }
        var padded = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        padded += String(repeating: "=", count: (4 - padded.count % 4) % 4)
        guard let data = Data(base64Encoded: padded) else { throw OwnPassError("Not base64url") }
        self = data
    }

    var hex: String {
        map { String(format: "%02x", $0) }.joined()
    }

    init(hex text: String) throws {
        let characters = Array(text)
        guard characters.count % 2 == 0, characters.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
            throw OwnPassError("Not hex")
        }
        self = Data(stride(from: 0, to: characters.count, by: 2).map { UInt8(String(characters[$0...$0 + 1]), radix: 16)! })
    }

    var base32: String {
        var out = ""
        var buffer = 0
        var bits = 0
        for byte in self {
            buffer = ((buffer << 8) | Int(byte)) & 0xffff
            bits += 8
            while bits >= 5 {
                bits -= 5
                out.append(base32Alphabet[(buffer >> bits) & 31])
            }
        }
        if bits > 0 { out.append(base32Alphabet[(buffer << (5 - bits)) & 31]) }

        return out
    }

    /// Decodes RFC 4648 base32 and rejects other characters, a wrong length and non-zero trailing bits.
    init(base32 text: String, byteLength: Int) throws {
        var bits: [UInt8] = []
        for character in text {
            guard let value = base32Alphabet.firstIndex(of: character) else { throw OwnPassError("Not base32") }
            for shift in (0..<5).reversed() { bits.append(UInt8((value >> shift) & 1)) }
        }
        guard bits.count >= byteLength * 8, !bits[(byteLength * 8)...].contains(1) else {
            throw OwnPassError("Not the right length")
        }
        self = Data((0..<byteLength).map { index in
            bits[(index * 8)..<(index * 8 + 8)].reduce(0) { ($0 << 1) | $1 }
        })
    }
}
