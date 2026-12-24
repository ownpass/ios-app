import Foundation

/// Other words people use for the built-in types, a copy of web/src/vault/typeHints.ts.
private let aliases: [String: String] = [
    "login": "website,site,account,password,sign in,username,web",
    "mfa": "authenticator,mfa,multi-factor,totp,one-time code,otp,2fa,two-factor,two-step,2-step verification",
    "note": "text,memo,document,secure note",
    "card": "credit card,debit card,bank card,visa,mastercard,payment",
    "loyalty": "shop,store,points,membership,barcode,rewards,customer card",
    "licence": "license,software,product key,serial",
    "wifi": "wi-fi,wireless,network,router,internet",
    "identity": "passport,id,id card,driving licence,driver license,document",
    "bank": "iban,account number,savings,checking",
    "contact": "person,address book,phone,address",
    "recovery": "backup codes,recovery key,reset code",
    "ssh": "key,private key,server,terminal,git",
    "api": "token,access key,developer,secret key",
    "database": "db,sql,mysql,postgres,mongo",
    "email": "mail,smtp,imap,inbox",
    "subscription": "renewal,membership,plan,streaming",
    "crypto": "wallet,seed phrase,bitcoin,ethereum,recovery phrase",
]

private let popular = ["login", "note", "card", "wifi", "loyalty", "mfa"]

/// A type the app does not know: nothing about its fields is assumed to be safe to show.
public func typeOf(_ types: [ItemType], _ item: Item) -> ItemType {
    var type = types.first { $0.id == item.type }
        ?? ItemType(id: item.type, label: item.type, plural: nil, subtitle: nil, fields: [])
    let listed = Set(type.fields.map(\.name))
    type.fields += item.fields.keys.filter { !listed.contains($0) }.sorted()
        .map { ItemField(name: $0, label: $0, flags: ["secret", "optional"]) }

    return type
}

func words(_ query: String) -> [String] {
    query.lowercased().split(separator: " ").map(String.init)
}

/// Every word has to match the name, an alias or a field label. The popular types come first.
public func searchTypes(_ types: [ItemType], _ query: String) -> [ItemType] {
    let needles = words(query)
    let found = types.filter { type in
        var texts = [type.label, type.plural ?? ""] + type.fields.map(\.label)
        texts += aliases[type.id]?.split(separator: ",").map(String.init) ?? []

        return needles.allSatisfy { needle in texts.contains { $0.lowercased().contains(needle) } }
    }
    let rank = { (type: ItemType) in popular.firstIndex(of: type.id) ?? popular.count }

    return found.sorted { (rank($0), $0.label) < (rank($1), $1.label) }
}

/// The line under the name of an item: what is wrong with it comes first.
public struct Summary: Equatable {
    public let text: String
    public let warning: Bool
}

public func summarize(_ item: Item, _ type: ItemType, nameOf: (String) -> String?, today: Date = Date()) -> Summary {
    var warnings: [String] = []
    if type.fields.contains(where: { field in
        field.flags.contains("password") && item.fields[field.name].map { strength($0) == .weak } == true
    }) {
        warnings.append("Weak password")
    }
    let expiring = type.fields.filter { $0.flags.contains("expires") }
        .compactMap { field in item.fields[field.name].flatMap { daysUntil($0, today: today) }.map { (field, $0) } }
        .min { $0.1 < $1.1 }
    if let (field, days) = expiring, days <= 30 { warnings.append(expiryText(field.label, days)) }

    let shown = type.fields.first { $0.name == type.subtitle && !$0.secret }.flatMap { item.fields[$0.name] } ?? type.label
    var sharing: String?
    if item.access != .owner {
        sharing = "Shared by \(nameOf(item.ownerId) ?? "someone")"
    } else if !item.shares.isEmpty {
        let one = item.shares.count == 1 ? nameOf(item.shares[0].recipientId) : nil
        sharing = "shared with " + (one ?? "\(item.shares.count) people")
    }
    var parts = warnings.isEmpty ? [shown] : warnings
    if let sharing {
        parts.insert(sharing, at: item.access != .owner ? 0 : parts.count)
    }
    let text = parts.joined(separator: " · ")

    return Summary(text: text.prefix(1).uppercased() + text.dropFirst(), warning: !warnings.isEmpty)
}

/// The field the copy button of a row takes: the primary one, else the one-time code.
public func primaryField(_ item: Item, _ type: ItemType) -> ItemField? {
    let filled = type.fields.filter { !(item.fields[$0.name] ?? "").isEmpty }

    return ["primary", "otp", "copy"].lazy.compactMap { flag in filled.first { $0.flags.contains(flag) } }.first
}
