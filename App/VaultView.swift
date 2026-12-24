import OwnPassCore
import SwiftUI

/// What the person has to know about the last sync.
private struct Warnings: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let vault = app.vault {
            ForEach(vault.blocked.keys.sorted(), id: \.self) { owner in
                if let key = vault.blocked[owner] {
                    Card {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("The key of \(app.sharing?.name(of: owner) ?? "an account") changed").font(.bold())
                            Hint("Their items are hidden. Compare the new fingerprint with them before you accept it.")
                            Hint("Before: \(fingerprintOf(key.pinned))")
                            Hint("Now: \(fingerprintOf(key.offered))")
                            Button("Accept the new key") { app.acceptKey(owner) }
                        }
                        .padding(16)
                    }
                }
            }
            ForEach(app.report?.warnings ?? [], id: \.self) { Text($0).foregroundStyle(Color.amber) }
            if let count = app.report?.unreadable.count, count > 0 {
                Text("\(count) items cannot be decrypted.").foregroundStyle(Color.amber)
            }
        }
    }
}

private struct Row {
    let item: Item
    let type: ItemType
}

struct VaultView: View {
    @Environment(AppModel.self) private var app
    @State private var path: [String] = []
    @State private var query = ""
    @State private var filter: String?
    @State private var adding = false

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let vault = app.vault {
                    list(vault)
                } else {
                    Page { Problem(message: app.message) }
                }
            }
            .navigationTitle("Vault")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { MarkTile(size: 32) }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { app.lockNow() } label: { Image(systemName: "lock") }.accessibilityLabel("Lock vault")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add item")
                }
            }
            .navigationDestination(for: String.self) { ItemView(id: $0) }
            .sheet(isPresented: $adding) {
                NewItemView { made in
                    adding = false
                    path = [made]
                }
            }
        }
    }

    private func list(_ vault: Vault) -> some View {
        let types = vault.types
        let rows = vault.items.values.map { Row(item: $0, type: typeOf(types, $0)) }
            .sorted { $0.item.name.lowercased() < $1.item.name.lowercased() }
        let counts = Dictionary(grouping: rows, by: \.type.id).mapValues(\.count)
        let chosen = filter.flatMap { counts[$0] == nil ? nil : $0 }
        let needles = query.lowercased().split(separator: " ")
        let shown = rows.filter { row in
            let subtitle = row.type.fields.first { $0.name == row.type.subtitle && !$0.secret }
                .flatMap { row.item.fields[$0.name] } ?? ""
            let text = "\(row.item.name) \(subtitle) \(row.type.label)".lowercased()

            return (chosen == nil || row.type.id == chosen) && needles.allSatisfy { text.contains($0) }
        }
        let label = { (id: String) -> String in
            let type = rows.first { $0.type.id == id }?.type

            return type?.plural ?? type?.label ?? id
        }

        return Page {
            Menu {
                Button("All items (\(rows.count))") { filter = nil }
                ForEach(counts.keys.sorted { label($0).lowercased() < label($1).lowercased() }, id: \.self) { id in
                    Button { filter = id } label: { Label("\(label(id)) (\(counts[id] ?? 0))", systemImage: typeSymbol(id)) }
                }
            } label: {
                HStack {
                    Text(chosen.map(label) ?? "All items").font(.medium())
                    Text("\(chosen.flatMap { counts[$0] } ?? rows.count)").foregroundStyle(Color.muted)
                    Image(systemName: "chevron.down").font(.footnote)
                }
                .foregroundStyle(Color.opNavy)
                .padding(.horizontal, 16).frame(minHeight: 44)
                .background(.white, in: Capsule())
            }
            Problem(message: app.message)
            Warnings()
            if app.busy { Hint("Please wait") }
            if !app.busy, shown.isEmpty {
                Hint(rows.isEmpty ? "Your vault is empty. Tap + to add your first item." : "Nothing found.")
            }
            if !shown.isEmpty {
                Card {
                    LazyVStack(spacing: 0) {
                        ForEach(shown, id: \.item.id) { row in
                            ItemRow(item: row.item, type: row.type)
                            Divider()
                        }
                    }
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search your vault")
        .refreshable { app.sync() }
    }
}

private struct ItemRow: View {
    @Environment(AppModel.self) private var app
    let item: Item
    let type: ItemType

    var body: some View {
        let summary = summarize(item, type, nameOf: { app.sharing?.name(of: $0) })
        let primary = primaryField(item, type)
        HStack {
            NavigationLink(value: item.id) {
                HStack(spacing: 12) {
                    TypeTile(type: type.id, icons: app.icons, url: item.fields["url"] ?? "")
                    VStack(alignment: .leading) {
                        Text(item.name).font(.medium()).foregroundStyle(Color.opNavy).lineLimit(1)
                        Text(summary.text).font(.text(13)).lineLimit(1)
                            .foregroundStyle(summary.warning ? Color.amber : Color.muted)
                    }
                    Spacer()
                }
                .frame(minHeight: 62)
                .contentShape(Rectangle())
            }
            if let primary, !primary.flags.contains("barcode") {
                let otp = primary.flags.contains("otp")
                let what = otp ? "One-time code" : primary.label
                Button {
                    let value = item.fields[primary.name] ?? ""
                    guard let copied = otp ? totpCode(value)?.code : value else {
                        app.toast("This is not a valid setup key.")

                        return
                    }
                    app.copy(what, copied, secret: primary.secret)
                } label: {
                    Image(systemName: "doc.on.doc").frame(width: 44, height: 44)
                }
                .foregroundStyle(Color.muted)
                .accessibilityLabel("Copy \(item.name) \(what.lowercased())")
            } else {
                Image(systemName: "chevron.right").foregroundStyle(Color.muted).frame(width: 44)
            }
        }
        .padding(.leading, 12).padding(.trailing, 6)
    }
}
