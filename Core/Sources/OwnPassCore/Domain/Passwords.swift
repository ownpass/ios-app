import Foundation

/// A generated password. `bits` counts the choices the generator really made.
public struct Generated: Equatable {
    public let text: String
    public let bits: Double

    public init(text: String, bits: Double) {
        self.text = text
        self.bits = bits
    }
}

public enum Strength: String {
    case weak = "Weak", fair = "Fair", strong = "Strong"
}

public func rate(_ bits: Double) -> Strength {
    bits < 60 ? .weak : bits < 90 ? .fair : .strong
}

/// A rough estimate, good enough to flag short or one-word passwords.
public func strength(_ password: String) -> Strength {
    var pool = 0
    if password.contains(where: { "a"..."z" ~= $0 }) { pool += 26 }
    if password.contains(where: { "A"..."Z" ~= $0 }) { pool += 26 }
    if password.contains(where: { "0"..."9" ~= $0 }) { pool += 10 }
    if password.contains(where: { !("a"..."z" ~= $0 || "A"..."Z" ~= $0 || "0"..."9" ~= $0) }) { pool += 10 }

    return rate(Double(password.utf16.count) * log2(Double(max(pool, 1))))
}

private func wordList(_ name: String) -> [String] {
    resource("words-\(name)", "txt").split(whereSeparator: \.isNewline).map(String.init)
}

private enum Words {
    static let eff = wordList("eff")
    static let adjectives = wordList("adjectives")
    static let nouns = wordList("nouns")
    static let verbs = wordList("verbs")
    static let adverbs = wordList("adverbs")
}

/// Swift's default generator is the secure one of the system.
public func randomPassword(length: Int, lower: Bool, upper: Bool, digits: Bool, symbols: Bool) -> Generated {
    let chars = Array(
        (lower ? "abcdefghijklmnopqrstuvwxyz" : "") + (upper ? "ABCDEFGHIJKLMNOPQRSTUVWXYZ" : "")
            + (digits ? "0123456789" : "") + (symbols ? "!@#$%^&*()" : "")
    )
    if chars.isEmpty { return Generated(text: "", bits: 0) }
    let text = String((0..<length).map { _ in chars.randomElement()! })

    return Generated(text: text, bits: Double(length) * log2(Double(chars.count)))
}

/// Random words from the EFF list, optionally with one digit behind one of them.
public func wordPassphrase(count: Int, separator: String, capitalize: Bool, number: Bool) -> Generated {
    var picked = (0..<count).map { _ in Words.eff.randomElement()! }
    if capitalize { picked = picked.map { $0.prefix(1).uppercased() + $0.dropFirst() } }
    var bits = Double(count) * log2(Double(Words.eff.count))
    if number {
        picked[Int.random(in: 0..<count)] += String(Int.random(in: 0...9))
        bits += log2(10.0 * Double(count))
    }

    return Generated(text: picked.joined(separator: separator), bits: bits)
}

/// Nonsense that reads as a sentence, such as "14 brave otters paint 3 wooden lanterns calmly."
public func sentencePassphrase(sentences: Int) -> Generated {
    let number = { String(Int.random(in: 2...99)) }
    let text = (0..<sentences).map { _ in
        [
            number(), Words.adjectives.randomElement()!, Words.nouns.randomElement()!, Words.verbs.randomElement()!,
            number(), Words.adjectives.randomElement()!, Words.nouns.randomElement()!, Words.adverbs.randomElement()!,
        ].joined(separator: " ") + "."
    }.joined(separator: " ")
    let pairs = log2(98.0) + log2(Double(Words.adjectives.count)) + log2(Double(Words.nouns.count))
    let clause = 2 * pairs + log2(Double(Words.verbs.count)) + log2(Double(Words.adverbs.count))

    return Generated(text: text, bits: Double(sentences) * clause)
}

/// Days until a date such as 2027-01-31, negative when it has passed. Nil when it is not a date.
public func daysUntil(_ value: String, today: Date = Date(), calendar: Calendar = .current) -> Int? {
    guard value.range(of: "^\\d{4}-\\d{2}-\\d{2}\\z", options: .regularExpression) != nil else { return nil }
    let parts = value.split(separator: "-").compactMap { Int($0) }
    var gregorian = Calendar(identifier: .gregorian)
    gregorian.timeZone = calendar.timeZone
    let wanted = DateComponents(year: parts[0], month: parts[1], day: parts[2])
    // A date such as 2027-02-30 would otherwise roll over into March.
    guard let date = gregorian.date(from: wanted),
          gregorian.dateComponents([.year, .month, .day], from: date) == wanted
    else { return nil }

    return gregorian.dateComponents([.day], from: gregorian.startOfDay(for: today), to: date).day
}

public func expiryText(_ label: String, _ days: Int) -> String {
    let renews = label.lowercased().contains("renew")
    let count = { (n: Int) in n == 1 ? "1 day" : "\(n) days" }
    if days < 0 { return renews ? "Renewal was due \(count(-days)) ago" : "Expired \(count(-days)) ago" }
    if days == 0 { return renews ? "Renews today" : "Expires today" }

    return "\(renews ? "Renews in" : "Expires in") \(count(days))"
}
