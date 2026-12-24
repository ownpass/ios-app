import OwnPassCore
import SwiftUI

private func stateText(_ state: PinState) -> String {
    switch state {
    case .verified: "Key verified"
    case .changed: "Key changed"
    case .pinned, .new: "Key not verified"
    }
}

/// Four groups of four on a line, so two people can read them out.
private func lines(_ fingerprint: String) -> String {
    let groups = fingerprint.uppercased().split(separator: "-").map(String.init)

    return stride(from: 0, to: groups.count, by: 4)
        .map { groups[$0..<min($0 + 4, groups.count)].joined(separator: " ") }
        .joined(separator: "\n")
}

private let levels: [(Access, String)] = [(.view, "Can view"), (.edit, "Can edit")]

struct ShareView: View {
    @Environment(AppModel.self) private var app
    let id: String
    @State private var email = ""
    @State private var access = Access.view
    @State private var removing: Person?
    /// Bumped after a pin changes, which is not observable by itself.
    @State private var pins = 0

    init(id: String) {
        self.id = id
    }

    var body: some View {
        Page {
            if let vault = app.vault, let sharing = app.sharing, let item = vault.items[id] {
                content(vault, sharing, item)
            } else {
                Hint("This item is not in your vault any more.")
            }
        }
        .navigationTitle("Share")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func content(_ vault: Vault, _ sharing: Sharing, _ item: Item) -> some View {
        let _ = pins
        Text(item.name).font(.display()).foregroundStyle(Color.opNavy)
        Problem(message: app.message)
        SectionTitle("Has access")
        Card {
            VStack(alignment: .leading) {
                Text("You").font(.medium())
                Hint("Owner")
            }
            .padding(16)
            ForEach(sharing.recipients(item)) { recipient in
                let person = recipient.person
                let level = recipient.access
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text(person.entry.name).font(.medium())
                    Hint("\(person.entry.email) · \(stateText(person.state))")
                    if person.state != .verified {
                        Text(lines(person.fingerprint)).font(.mono())
                        if person.state == .changed {
                            Text("Compare the new fingerprint before you accept it.").foregroundStyle(Color.amber)
                            Button("Accept the new key") { accept(vault, person) }
                        } else {
                            Button("I compared it") { verify(vault, person) }
                        }
                    }
                    Picker("Access", selection: Binding(
                        get: { level },
                        set: { next in app.run { try await sharing.setAccess(item, person.entry.id, next) } }
                    )) {
                        ForEach(levels, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    .pickerStyle(.segmented)
                    Button("Remove", role: .destructive) { removing = person }.disabled(app.busy)
                }
                .padding(16)
            }
        }

        SectionTitle("Add someone")
        Input(label: "E-mail address", value: $email, keyboard: .emailAddress)
        if !email.isEmpty {
            if let found = sharing.find(email: email) {
                if item.shares.contains(where: { $0.recipientId == found.entry.id }) {
                    Hint("This item is shared with \(found.entry.name) already.")
                } else {
                    add(vault, sharing, item, found)
                }
            } else {
                Hint("No account with this address.")
            }
        }

        Color.clear.frame(height: 0)
            .confirmationDialog(
                "Remove \(removing?.entry.name ?? "")?",
                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                titleVisibility: .visible, presenting: removing
            ) { person in
                Button("Remove", role: .destructive) {
                    app.run { try await sharing.revoke(item, [person.entry.id]) }
                }
            } message: { _ in
                Text("They will not see later changes. They may have kept a copy of what they already saw.")
            }
    }

    @ViewBuilder
    private func add(_ vault: Vault, _ sharing: Sharing, _ item: Item, _ found: Person) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("Check the key fingerprint of \(found.entry.name)").font(.bold())
                Hint("Compare it in person or by phone before you share.")
                Text(lines(found.fingerprint)).font(.mono())
                if found.state == .changed {
                    Text("This key is not the one seen before.").foregroundStyle(Color.amber)
                    Button("Accept the new key") { accept(vault, found) }
                } else {
                    Toggle("I compared it", isOn: Binding(
                        get: { found.state == .verified },
                        set: { if $0 { verify(vault, found) } }
                    ))
                    Picker("Access", selection: $access) {
                        ForEach(levels, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .padding(16)
        }
        Primary(text: "Share with \(found.entry.name)", enabled: !app.busy && found.state != .changed, symbol: "person.badge.plus") {
            app.run({ try await sharing.share(item, with: found.entry.id, access: access) }) { email = "" }
        }
    }

    private func verify(_ vault: Vault, _ person: Person) {
        try? vault.pins.check(person.entry.id, person.entry.publicKey)
        vault.pins.verify(person.entry.id)
        pins += 1
    }

    private func accept(_ vault: Vault, _ person: Person) {
        vault.pins.accept(person.entry.id, person.entry.publicKey)
        pins += 1
    }
}
