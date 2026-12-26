import OwnPassCore
import SwiftUI

/// Picks a folder, or none. `without` leaves out folders that cannot be chosen.
struct FolderPicker: View {
    let label: String
    let folders: Folders
    @Binding var chosen: String?
    var without: Set<String> = []

    var body: some View {
        Card {
            HStack {
                Text(label).font(.text())
                Spacer()
                Picker(label, selection: $chosen) {
                    Text("No folder").tag(String?.none)
                    ForEach(folders.tree().filter { !without.contains($0.id) }) { folder in
                        Text(folders.path(folder.id).map(\.name).joined(separator: " / ")).tag(String?.some(folder.id))
                    }
                }
            }
            .padding(.horizontal, 16).frame(minHeight: 48)
        }
    }
}

/// Which folder screen is open: a new folder, or the one with `id`.
struct FolderForm: Identifiable {
    let folderId: String?
    let parent: String?

    var id: String { folderId ?? "new" }
}

/// Making a folder, or renaming, moving and deleting one.
struct FolderView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    private let folderId: String?
    @State private var name: String
    @State private var parent: String?
    @State private var confirming = false

    init(form: FolderForm, name: String) {
        folderId = form.folderId
        _name = State(initialValue: name)
        _parent = State(initialValue: form.parent)
    }

    var body: some View {
        Page {
            Problem(message: app.message)
            if let folders = app.folders {
                Input(label: "Name", value: $name)
                // A folder cannot go into itself or into what is inside it.
                FolderPicker(label: "Inside", folders: folders, chosen: $parent, without: Set(
                    folders.tree().filter { folder in folders.path(folder.id).contains { $0.id == folderId } }.map(\.id)
                ))
                if folderId != nil {
                    Button("Delete folder", role: .destructive) { confirming = true }.disabled(app.busy)
                }
            }
        }
        .navigationTitle(folderId == nil ? "New folder" : "Edit folder")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || app.busy)
            }
        }
        .confirmationDialog("Delete this folder?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Delete folder", role: .destructive) { delete() }
        } message: {
            Text("What is in it moves up one level. No items are deleted.")
        }
        .onAppear { app.message = nil }
    }

    private func save() {
        guard let folders = app.folders else { return }
        let title = name
        let inside = parent
        var saved = folderId
        app.run({
            if let folderId {
                try await folders.update(folderId, name: title, parent: inside)
            } else {
                saved = try await folders.create(title, parent: inside)
            }
        }) {
            app.folderFilter = saved
            dismiss()
        }
    }

    private func delete() {
        guard let folders = app.folders, let folderId else { return }
        let up = folders.get(folderId)?.parent
        app.run({ try await folders.remove(folderId) }) {
            app.folderFilter = up
            dismiss()
        }
    }
}
