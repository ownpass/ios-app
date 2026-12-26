import OwnPassCore
import SwiftUI

struct NewItemView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let onCreated: (String) -> Void
    @State private var query = ""

    init(onCreated: @escaping (String) -> Void) {
        self.onCreated = onCreated
    }

    var body: some View {
        NavigationStack {
            Page {
                if let vault = app.vault {
                    let found = searchTypes(vault.types, query)
                    if found.isEmpty {
                        Hint("No type matches.")
                    } else {
                        Card {
                            ForEach(found, id: \.id) { type in
                                NavigationLink {
                                    EditView(newType: type, onCreated: onCreated)
                                } label: {
                                    HStack(spacing: 14) {
                                        Image(systemName: typeSymbol(type.id)).frame(width: 24)
                                        Text(type.label).font(.text())
                                        Spacer()
                                    }
                                    .foregroundStyle(Color.opNavy)
                                    .padding(.horizontal, 16).frame(minHeight: 56)
                                    .contentShape(Rectangle())
                                }
                                Divider()
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search item types")
            .navigationTitle("New item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .onAppear { app.message = nil }
        }
    }
}

/// Which field the generator was opened for.
private struct FieldName: Identifiable {
    let id: String
}

struct EditView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// The item as it was when editing started: a sync in between must show up as a conflict, not be overwritten.
    private let original: Item?
    private let newType: ItemType?
    private let onCreated: (String) -> Void
    @State private var title: String
    @State private var values: [String: String]
    @State private var generating: FieldName?
    /// Where a new item goes. Starts as the folder on screen.
    @State private var folder: String?

    init(original: Item) {
        self.original = original
        newType = nil
        onCreated = { _ in }
        _title = State(initialValue: original.name)
        _values = State(initialValue: original.fields)
    }

    init(newType: ItemType, onCreated: @escaping (String) -> Void) {
        original = nil
        self.newType = newType
        self.onCreated = onCreated
        _title = State(initialValue: "")
        _values = State(initialValue: Dictionary(uniqueKeysWithValues: newType.fields
            .filter { !$0.choices.isEmpty && !$0.flags.contains("optional") }
            .map { ($0.name, $0.choices[0]) }))
    }

    private var type: ItemType? {
        if let newType { return newType }

        return original.flatMap { item in app.vault.map { typeOf($0.types, item) } }
    }

    private var complete: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty
            && (type?.fields.allSatisfy { $0.flags.contains("optional") || !(values[$0.name] ?? "").isEmpty } ?? false)
    }

    var body: some View {
        Page {
            Problem(message: app.message)
            Input(label: "Title", value: $title)
            ForEach(type?.fields ?? [], id: \.name) { field(for: $0) }
            if original == nil, let folders = app.folders, !folders.tree().isEmpty {
                FolderPicker(label: "Folder", folders: folders, chosen: $folder)
            }
        }
        .onAppear { if original == nil, folder == nil { folder = app.folderFilter } }
        .navigationTitle("\(original == nil ? "New" : "Edit") \(type?.label.lowercased() ?? "item")")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if original != nil {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }.disabled(!complete || app.busy)
            }
        }
        .sheet(item: $generating) { field in
            NavigationStack {
                GeneratorView { password in
                    values[field.id] = password
                    generating = nil
                }
            }
        }
    }

    @ViewBuilder
    private func field(for field: ItemField) -> some View {
        let value = Binding(get: { values[field.name] ?? "" }, set: { values[field.name] = $0 })
        let optional = field.flags.contains("optional")
        let label = optional ? "\(field.label) (optional)" : field.label
        if !field.choices.isEmpty {
            Card {
                HStack {
                    Text(label).font(.text())
                    Spacer()
                    Picker(label, selection: value) {
                        if optional { Text("Not set").tag("") }
                        ForEach(field.choices, id: \.self) { Text($0).tag($0) }
                        // A value that another client wrote stays selectable.
                        if !value.wrappedValue.isEmpty, !field.choices.contains(value.wrappedValue) {
                            Text(value.wrappedValue).tag(value.wrappedValue)
                        }
                    }
                }
                .padding(.horizontal, 16).frame(minHeight: 48)
            }
        } else if field.flags.contains("password") {
            Input(label: label, value: value, mono: true) {
                Button {
                    value.wrappedValue = randomPassword(length: 20, lower: true, upper: true, digits: true, symbols: true).text
                } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel("Generate")
                Button { generating = FieldName(id: field.name) } label: { Image(systemName: "slider.horizontal.3") }
                    .accessibilityLabel("Generator options")
            }
            if !value.wrappedValue.isEmpty { Hint("\(strength(value.wrappedValue).rawValue) password") }
        } else if field.flags.contains("otp") {
            Input(label: "\(label) setup key", value: value, secret: true)
            if !value.wrappedValue.isEmpty, parseTOTP(value.wrappedValue) == nil {
                Hint("This is not a setup key or otpauth:// address.")
            }
        } else if field.kind == "textarea" {
            Input(label: label, value: value, lines: 3, mono: field.secret)
        } else if field.secret {
            Input(label: label, value: value, secret: true)
        } else if field.kind == "date" {
            Input(label: "\(label), as 2027-01-31", value: value, keyboard: .numbersAndPunctuation)
        } else {
            Input(
                label: label, value: value,
                keyboard: field.kind == "url" ? .URL : field.kind == "email" ? .emailAddress : .default
            )
        }
    }

    private func save() {
        guard let vault = app.vault else { return }
        let name = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        let edited = values
        if let original {
            var conflict: Item?
            app.run({ conflict = try await vault.update(original, name: name, fields: edited).conflictCopy }) {
                if let conflict {
                    app.message = "Someone else changed this item. Your version is saved as \"\(conflict.name)\"."
                }
                dismiss()
            }
        } else if let newType {
            var made: Item?
            let chosen = folder
            var filed = true
            app.run({
                let item = try await vault.create(type: newType.id, name: name, fields: edited)
                made = item
                // The item is saved by now, so failing here must not look like it was not.
                if let chosen {
                    do {
                        try await app.folders?.place(item.id, in: chosen)
                    } catch {
                        filed = false
                    }
                }
            }) {
                if !filed { app.toast("The item is saved, but it could not be put in the folder.") }
                if app.folderFilter != nil { app.folderFilter = filed ? chosen : nil }
                if let made { onCreated(made.id) }
            }
        }
    }
}
