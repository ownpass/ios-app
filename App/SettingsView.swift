import AuthenticationServices
import OwnPassCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var settings = app.settings
        Page {
            if let account = app.account {
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            MarkTile(size: 40)
                            VStack(alignment: .leading) {
                                Text(account.name).font(.bold())
                                Hint("\(account.email) · \(app.lastLogin?.server.replacingOccurrences(of: "https://", with: "") ?? "")")
                            }
                        }
                        Hint(app.busy ? "Syncing" : app.syncedAt.map { "Synced at \($0.formatted(date: .omitted, time: .shortened))" } ?? "Not synced")
                        Button("Sync now") { app.sync() }.disabled(app.busy)
                    }
                    .padding(16)
                }
            }
            Problem(message: app.message)

            SectionTitle("Security and filling in")
            Card {
                VStack(spacing: 14) {
                    Toggle("Unlock with \(Biometrics.name)", isOn: Binding(
                        get: { app.biometricOn },
                        set: { $0 ? app.turnOnBiometrics() : app.turnOffBiometrics() }
                    ))
                    choice("Lock automatically", Binding(get: { settings.lockAfterSeconds }, set: { app.setLockAfter($0) }), [
                        (0, "As soon as you leave"), (30, "After 30 seconds away"), (60, "After 1 minute away"),
                    ])
                    choice("Clear clipboard", $settings.clipboardSeconds, [
                        (10, "After 10 seconds"), (30, "After 30 seconds"), (60, "After 1 minute"),
                    ])
                }
                .font(.text())
                .padding(16)
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("AutoFill").font(.text())
                    if AppGroup.available {
                        Hint(app.autofillOn
                            ? "On. It uses the vault as it was at the last sync."
                            : "Off. Turn on OwnPass under Passwords in the iPhone settings.")
                        Button("Open AutoFill settings") {
                            Task { try? await ASSettingsHelper.openCredentialProviderAppSettings() }
                        }
                    } else {
                        Hint("Not available in this installation: it was signed without the app group AutoFill needs.")
                    }
                }
                .padding(16)
            }

            SectionTitle("Account")
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Master password, recovery and devices").font(.text())
                    Button("Open the web control panel") {
                        if let server = app.lastLogin?.server, let url = URL(string: server) { openURL(url) }
                    }
                }
                .padding(16)
            }
            Button("Log out", role: .destructive) { app.logout() }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .task { await app.refreshAutofill() }
    }

    private func choice(_ label: String, _ value: Binding<Int>, _ options: [(Int, String)]) -> some View {
        HStack {
            Text(label)
            Spacer()
            Picker(label, selection: value) {
                ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
            }
        }
    }
}
