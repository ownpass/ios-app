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
            if app.foldersFailed { Text("Your folders could not be loaded.").foregroundStyle(Color.amber) }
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
    @State private var folderForm: FolderForm?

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
            .sheet(item: $folderForm) { form in
                NavigationStack {
                    FolderView(form: form, name: form.folderId.flatMap { app.folders?.get($0)?.name } ?? "")
                }
            }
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
        let folders = app.folders
        let tree = folders?.tree() ?? []
        // A folder that was deleted, here or on another device, shows everything again.
        let folder = tree.first { $0.id == app.folderFilter }
        let inFolder = { (id: String) -> Int in rows.filter { folders?.folderOf($0.item.id) == id }.count }
        // A search looks through the whole vault, also from inside a folder.
        let opened = needles.isEmpty ? folder : nil
        let subfolders = opened.flatMap { folders?.children($0.id) } ?? []
        let shown = rows.filter { row in
            let subtitle = row.type.fields.first { $0.name == row.type.subtitle && !$0.secret }
                .flatMap { row.item.fields[$0.name] } ?? ""
            let text = "\(row.item.name) \(subtitle) \(row.type.label)".lowercased()

            let here = folder != nil
                ? opened == nil || folders?.folderOf(row.item.id) == folder?.id
                : chosen == nil || row.type.id == chosen

            return here && needles.allSatisfy { text.contains($0) }
        }
        let label = { (id: String) -> String in
            let type = rows.first { $0.type.id == id }?.type

            return type?.plural ?? type?.label ?? id
        }

        return Page {
            Menu {
                Button("All items (\(rows.count))") {
                    filter = nil
                    app.folderFilter = nil
                }
                if folders?.available == true {
                    Section("Folders") {
                        ForEach(tree) { entry in
                            Button { app.folderFilter = entry.id } label: {
                                Label(
                                    "\(folders?.path(entry.id).map(\.name).joined(separator: " / ") ?? entry.name) (\(inFolder(entry.id)))",
                                    systemImage: "folder"
                                )
                            }
                        }
                        Button { folderForm = FolderForm(folderId: nil, parent: folder?.id) } label: {
                            Label("New folder", systemImage: "folder.badge.plus")
                        }
                        if let folder {
                            Button { folderForm = FolderForm(folderId: folder.id, parent: folder.parent) } label: {
                                Label("Edit folder", systemImage: "pencil")
                            }
                        }
                    }
                }
                Section("Types") {
                    ForEach(counts.keys.sorted { label($0).lowercased() < label($1).lowercased() }, id: \.self) { id in
                        Button {
                            filter = id
                            app.folderFilter = nil
                        } label: { Label("\(label(id)) (\(counts[id] ?? 0))", systemImage: typeSymbol(id)) }
                    }
                }
            } label: {
                HStack {
                    Text(folder?.name ?? chosen.map(label) ?? "All items").font(.medium()).lineLimit(1)
                    Text("\(folder.map { inFolder($0.id) } ?? chosen.flatMap { counts[$0] } ?? rows.count)")
                        .foregroundStyle(Color.muted)
                    Image(systemName: "chevron.down").font(.footnote)
                }
                .foregroundStyle(Color.opNavy)
                .padding(.horizontal, 16).frame(minHeight: 44)
                .background(.white, in: Capsule())
            }
            if let folder {
                Button { app.folderFilter = folder.parent } label: {
                    Label(folder.parent.flatMap { folders?.get($0)?.name } ?? "All items", systemImage: "chevron.left")
                }
                .frame(minHeight: 44)
            }
            Problem(message: app.message)
            Warnings()
            if app.busy { Hint("Please wait") }
            if !app.busy, shown.isEmpty, subfolders.isEmpty {
                Hint(rows.isEmpty ? "Your vault is empty. Tap + to add your first item."
                    : opened != nil ? "No items in this folder." : "Nothing found.")
            }
            if !shown.isEmpty || !subfolders.isEmpty {
                Card {
                    LazyVStack(spacing: 0) {
                        ForEach(subfolders) { sub in
                            FolderRow(folder: sub, count: inFolder(sub.id)) { app.folderFilter = sub.id }
                            Divider()
                        }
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

private struct FolderRow: View {
    let folder: Folder
    let count: Int
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: "folder").frame(width: 40, height: 40)
                VStack(alignment: .leading) {
                    Text(folder.name).font(.medium()).lineLimit(1)
                    Text(count == 1 ? "1 item" : "\(count) items").font(.text(13)).foregroundStyle(Color.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Color.muted).frame(width: 44)
            }
            .foregroundStyle(Color.opNavy)
            .frame(minHeight: 62)
            .contentShape(Rectangle())
        }
        .padding(.leading, 12).padding(.trailing, 6)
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
