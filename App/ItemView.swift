import CoreImage.CIFilterBuiltins
import OwnPassCore
import SwiftUI

private func day(_ time: String) -> String {
    let parser = ISO8601DateFormatter()
    parser.formatOptions = [.withInternetDateTime]
    let precise = ISO8601DateFormatter()
    precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard let date = parser.date(from: time) ?? precise.date(from: time) else { return time }

    return date.formatted(date: .long, time: .omitted)
}

struct ItemView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var confirming = false
    @State private var editing: Item?
    @State private var removing: Passkey?

    init(id: String) {
        self.id = id
    }

    var body: some View {
        Page {
            if let vault = app.vault, let item = vault.items[id] {
                content(vault, item, typeOf(vault.types, item))
            } else {
                Hint(app.busy ? "Please wait" : "This item is not in your vault any more.")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) { actions }
        }
        .sheet(item: $editing) { item in
            NavigationStack { EditView(original: item) }
        }
    }

    @ViewBuilder
    private var actions: some View {
        if let item = app.vault?.items[id] {
            if item.access == .owner {
                NavigationLink { ShareView(id: id) } label: { Image(systemName: "person.badge.plus") }
                    .accessibilityLabel("Share")
            }
            if item.access != .view {
                Button {
                    app.message = nil
                    editing = item
                } label: { Image(systemName: "pencil") }
                    .accessibilityLabel("Edit")
            }
            Menu {
                Button(item.access == .owner ? "Delete" : "Remove from my vault", role: .destructive) { confirming = true }
            } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("More options")
        }
    }

    @ViewBuilder
    private func content(_ vault: Vault, _ item: Item, _ type: ItemType) -> some View {
        let owner = item.access == .owner
        HStack(spacing: 12) {
            TypeTile(type: type.id, icons: app.icons, url: item.fields["url"] ?? "")
            VStack(alignment: .leading) {
                Text(item.name).font(.display()).foregroundStyle(Color.opNavy)
                Hint("\(type.label) · changed \(day(item.updatedAt))")
                if !owner { Hint("Shared by \(app.sharing?.name(of: item.ownerId) ?? "someone")") }
            }
        }
        Problem(message: app.message)

        if let barcode = type.fields.first(where: { $0.flags.contains("barcode") && !(item.fields[$0.name] ?? "").isEmpty }) {
            let format = type.fields.first { $0.flags.contains("barcodeFormat") }.flatMap { item.fields[$0.name] }
            BarcodeView(number: item.fields[barcode.name] ?? "", format: format ?? "")
        }

        Card {
            ForEach(type.fields.filter { !(item.fields[$0.name] ?? "").isEmpty && !$0.flags.contains("barcodeFormat") }, id: \.name) { field in
                FieldRow(field: field, value: item.fields[field.name] ?? "")
                Divider()
            }
        }

        if !item.passkeys.isEmpty {
            Card {
                ForEach(item.passkeys) { passkey in
                    HStack {
                        VStack(alignment: .leading) {
                            Text("Passkey for \(passkey.rpId)").font(.medium()).foregroundStyle(Color.opNavy)
                            Hint(passkey.userName.isEmpty ? "No username" : passkey.userName)
                        }
                        Spacer()
                        if item.access != .view {
                            Button("Remove", role: .destructive) { removing = passkey }.disabled(app.busy)
                        }
                    }
                    .padding(12)
                    Divider()
                }
            }
            .confirmationDialog(
                "Remove this passkey?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                titleVisibility: .visible, presenting: removing
            ) { passkey in
                Button("Remove", role: .destructive) {
                    app.run({ try await vault.removePasskey(item, credentialId: passkey.credentialId) })
                }
            } message: { passkey in
                Text("You can no longer sign in to \(passkey.rpId) with it. Check that you have another way in.")
            }
        }

        if let primary = primaryField(item, type), !primary.flags.contains("otp") {
            Primary(text: "Copy \(primary.label.lowercased())", symbol: "doc.on.doc") {
                app.copy(primary.label, item.fields[primary.name] ?? "", secret: primary.secret)
            }
        }

        if let folders = app.folders, !folders.tree().isEmpty {
            FolderPicker(label: "Folder", folders: folders, chosen: Binding(
                get: { folders.folderOf(item.id) },
                set: { move(item.id, $0) }
            ))
        }

        Color.clear.frame(height: 0)
            .confirmationDialog(
                owner ? "Delete \(item.name)?" : "Remove \(item.name)?", isPresented: $confirming, titleVisibility: .visible
            ) {
                Button(owner ? "Delete" : "Remove", role: .destructive) {
                    app.run({
                        if owner {
                            try await vault.delete(item)
                        } else {
                            try await vault.leave(item)
                        }
                        // Tidying only: a place left behind for an item that is gone does no harm.
                        if let folders = app.folders, folders.folderOf(item.id) != nil {
                            try? await folders.place(item.id, in: nil)
                        }
                    }) { dismiss() }
                }
            } message: {
                Text(owner ? "This cannot be undone. People you shared it with lose it too." : "The owner keeps it.")
            }
    }

    private func move(_ itemId: String, _ folder: String?) {
        guard let folders = app.folders, folders.folderOf(itemId) != folder else { return }
        app.run({ try await folders.place(itemId, in: folder) }) {
            // The list follows the item, so it does not drop out of view.
            if app.folderFilter != nil { app.folderFilter = folder }
            app.toast("Item moved")
        }
    }
}

private struct FieldRow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    let field: ItemField
    let value: String
    @State private var revealed = false

    var body: some View {
        let otp = field.flags.contains("otp")
        TimelineView(.periodic(from: .now, by: otp ? 1 : 3600)) { timeline in
            let code = otp ? totpCode(value, now: timeline.date) : nil
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(field.label).font(.text(13)).foregroundStyle(Color.muted)
                    if let code {
                        let half = (code.code.count + 1) / 2
                        Text("\(code.code.prefix(half)) \(code.code.dropFirst(half))").font(.mono(22))
                        Hint("\(code.left) seconds left")
                    } else if otp {
                        Text("This is not a valid setup key.").foregroundStyle(Color.amber)
                    } else if field.secret, !revealed {
                        Text("••••••••••••")
                    } else if field.secret {
                        Text(highlighted(value)).font(.mono())
                    } else {
                        Text(verbatim: value).font(.text())
                    }
                    if field.flags.contains("expires"), let days = daysUntil(value), days <= 30 {
                        Text(expiryText(field.label, days)).foregroundStyle(Color.amber)
                    }
                }
                Spacer()
                if field.secret, !otp {
                    button(revealed ? "eye.slash" : "eye", "\(revealed ? "Hide" : "Show") \(field.label.lowercased())") {
                        revealed.toggle()
                    }
                }
                if field.kind == "url" || field.flags.contains("open"),
                   let url = safeURL(value.contains("://") ? value : "https://\(value)") {
                    button("arrow.up.right.square", "Open \(field.label.lowercased())") { openURL(url) }
                }
                if !otp || code != nil {
                    button("doc.on.doc", "Copy \(field.label.lowercased())") {
                        app.copy(field.label, code?.code ?? value, secret: field.secret)
                    }
                }
            }
            .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 10)
        }
    }

    private func button(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 40, height: 40) }
            .foregroundStyle(Color.muted)
            .accessibilityLabel(label)
    }
}

/// The number as a shop scanner reads it: EAN-13 when it is one, else Code 128, or a QR code when asked for.
private struct BarcodeView: View {
    let number: String
    let format: String
    @State private var brightness: CGFloat?

    var body: some View {
        let text = number.filter { !$0.isWhitespace && $0 != "-" }
        let drawable = !text.isEmpty && text.count <= 40 && text.allSatisfy { $0.isASCII && !$0.isNewline }
        let asked = format == "QR code" || format == "Code 128"
        let bars = drawable && !asked ? ean13(text) : nil
        if !drawable || (format == "EAN-13 or UPC-A" && bars == nil) {
            Text("This number cannot be drawn as a barcode.").foregroundStyle(Color.amber)
        } else {
            Card {
                VStack {
                    if let bars {
                        EANBars(bars: bars).frame(height: 120)
                    } else if let image = generate(text, qr: format == "QR code") {
                        Image(uiImage: image).interpolation(.none).resizable()
                            .aspectRatio(contentMode: format == "QR code" ? .fit : .fill)
                            .frame(width: format == "QR code" ? 220 : nil, height: format == "QR code" ? 220 : 120)
                    }
                    Text(number).font(.mono())
                }
                .frame(maxWidth: .infinity)
                .padding(16)
            }
            .onAppear {
                brightness = UIScreen.main.brightness
                UIScreen.main.brightness = 1
            }
            .onDisappear {
                if let brightness { UIScreen.main.brightness = brightness }
            }
            Hint("Screen brightness is raised while this is open.")
        }
    }

    private func generate(_ text: String, qr: Bool) -> UIImage? {
        let output: CIImage?
        if qr {
            let filter = CIFilter.qrCodeGenerator()
            filter.message = Data(text.utf8)
            output = filter.outputImage
        } else {
            let filter = CIFilter.code128BarcodeGenerator()
            filter.message = Data(text.utf8)
            output = filter.outputImage
        }
        guard let output else { return nil }
        let large = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))

        return CIContext().createCGImage(large, from: large.extent).map { UIImage(cgImage: $0) }
    }
}

private struct EANBars: View {
    let bars: [Bool]

    var body: some View {
        Canvas { context, size in
            // Eleven empty modules on each side, so that a scanner finds the start.
            let width = size.width / CGFloat(bars.count + 22)
            for (index, black) in bars.enumerated() where black {
                let bar = CGRect(x: CGFloat(index + 11) * width, y: 0, width: width + 0.3, height: size.height)
                context.fill(Path(bar), with: .color(.black))
            }
        }
    }
}
