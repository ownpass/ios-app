import SwiftUI

/// Colours from the OwnPass brand kit.
extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255
        )
    }

    static let opGreen = Color(hex: 0x15B588)
    static let opNavy = Color(hex: 0x00263E)
    static let porcelain = Color(hex: 0xEEF0F3)
    static let opLine = Color(hex: 0xD8DCE4)
    static let muted = Color(hex: 0x586179)
    static let greenDark = Color(hex: 0x11826D)
    static let greenTint = Color(hex: 0xE0F4EE)
    static let amber = Color(hex: 0x855F10)
    static let opRed = Color(hex: 0xB3362B)
}

extension Font {
    static func text(_ size: CGFloat = 16, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom("RedHatText-Regular", size: size, relativeTo: style)
    }

    static func medium(_ size: CGFloat = 16) -> Font { .custom("RedHatText-Medium", size: size, relativeTo: .body) }

    static func bold(_ size: CGFloat = 16) -> Font { .custom("RedHatText-Bold", size: size, relativeTo: .body) }

    static func display(_ size: CGFloat = 24) -> Font { .custom("RedHatDisplay-Bold", size: size, relativeTo: .title) }

    static func mono(_ size: CGFloat = 16) -> Font { .custom("SourceCodePro-Regular", size: size, relativeTo: .body) }
}

/// Picks out the digits and symbols, so that a password is easier to read and type over.
func highlighted(_ password: String) -> AttributedString {
    password.reduce(into: AttributedString()) { result, character in
        var part = AttributedString(String(character))
        if character.isNumber {
            part.foregroundColor = .greenDark
        } else if !character.isLetter, !character.isWhitespace {
            part.foregroundColor = .amber
        }
        result += part
    }
}

/// The icons of the types, and one for a type the server added.
func typeSymbol(_ id: String) -> String {
    [
        "login": "key", "mfa": "timer", "note": "doc.text", "card": "creditcard", "loyalty": "barcode",
        "wifi": "wifi", "identity": "person.text.rectangle", "bank": "building.columns", "ssh": "terminal",
        "database": "cylinder", "licence": "rosette", "contact": "person", "recovery": "arrow.counterclockwise",
        "api": "curlybraces", "email": "envelope", "subscription": "calendar", "crypto": "bitcoinsign.circle",
    ][id] ?? "plus.square"
}
