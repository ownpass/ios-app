import Crypto
import Foundation

public struct TOTPOptions {
    public let key: Data
    public let digits: Int
    public let period: Int
}

/// A code and how many seconds it stays valid.
public struct TOTPCode: Equatable {
    public let code: String
    public let left: Int
    public let period: Int
}

private func setupKey(_ text: String) -> Data? {
    var clean = text.uppercased().filter { !$0.isWhitespace && $0 != "-" }
    while clean.hasSuffix("=") { clean.removeLast() }
    let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
    if clean.count < 16 { return nil }
    var buffer = 0
    var bits = 0
    var out = Data()
    for character in clean {
        guard let value = alphabet.firstIndex(of: character) else { return nil }
        buffer = ((buffer << 5) | value) & 0xfff
        bits += 5
        if bits >= 8 {
            bits -= 8
            out.append(UInt8(truncatingIfNeeded: buffer >> bits))
        }
    }

    return out
}

/// Takes a setup key, or the otpauth:// address behind a QR code. Nil when it is neither (RFC 6238, SHA-1 only).
public func parseTOTP(_ value: String) -> TOTPOptions? {
    var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
    var digits = 6
    var period = 30
    if text.lowercased().hasPrefix("otpauth:") {
        guard text.lowercased().hasPrefix("otpauth://totp/"), let mark = text.firstIndex(of: "?") else { return nil }
        var query: [String: String] = [:]
        for pair in text[text.index(after: mark)...].split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let raw = parts.count > 1 ? parts[1].replacingOccurrences(of: "+", with: " ") : ""
            guard let decoded = raw.removingPercentEncoding else { return nil }
            query[String(parts[0])] = decoded
        }
        if (query["algorithm"] ?? "SHA1").uppercased() != "SHA1" { return nil }
        if let given = query["digits"] {
            guard let number = Int(given) else { return nil }
            digits = number
        }
        if let given = query["period"] {
            guard let number = Int(given) else { return nil }
            period = number
        }
        if !(6...8).contains(digits) || period <= 0 { return nil }
        text = query["secret"] ?? ""
    }

    return setupKey(text).map { TOTPOptions(key: $0, digits: digits, period: period) }
}

public func totpCode(_ value: String, now: Date = Date()) -> TOTPCode? {
    guard let options = parseTOTP(value) else { return nil }
    let seconds = Int(now.timeIntervalSince1970)
    let counter = UInt64(seconds / options.period).bigEndian
    let message = withUnsafeBytes(of: counter) { Data($0) }
    let hash = Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: SymmetricKey(data: options.key)))
    let offset = Int(hash[19] & 15)
    let number = hash[offset..<offset + 4].reduce(0) { ($0 << 8) | Int($1) } & 0x7fff_ffff
    let modulus = (0..<options.digits).reduce(1) { total, _ in total * 10 }
    let code = String(number % modulus)

    return TOTPCode(
        code: String(repeating: "0", count: options.digits - code.count) + code,
        left: options.period - seconds % options.period, period: options.period
    )
}
