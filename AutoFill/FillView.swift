import OwnPassCore
import SwiftUI

struct ConfiguredView: View {
    let done: () -> Void

    var body: some View {
        Page {
            MarkTile(size: 72)
            Text("OwnPass AutoFill is on").font(.display())
            Hint("Open OwnPass and unlock it once, so that AutoFill has your vault.")
            Primary(text: "Done", action: done)
        }
    }
}

/// The unlock form, and after it whatever needs the open vault. The keys are only held while this is on screen.
struct UnlockedVault<Content: View>: View {
    let title: String
    let cancel: () -> Void
    @ViewBuilder let content: (Snapshot, Unlocked, Pins) -> Content

    private let snapshot = AppGroup.snapshot?.load()
    @State private var opened: (me: Unlocked, pins: Pins)?
    @State private var password = ""
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Page {
                if let snapshot, let opened {
                    content(snapshot, opened.me, opened.pins)
                } else if snapshot == nil {
                    Hint("Open OwnPass and unlock it once, so that AutoFill has your vault.")
                } else {
                    unlockForm
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) }
            }
        }
        .task {
            if biometric { unlockWithBiometrics() }
        }
    }

    private var biometric: Bool {
        snapshot.map { Biometrics.isEnabled(for: $0.account.id) } ?? false
    }

    @ViewBuilder
    private var unlockForm: some View {
        Hint(snapshot?.account.email ?? "")
        if biometric {
            Primary(text: "Unlock with \(Biometrics.name)", enabled: !busy, symbol: Biometrics.symbol) {
                unlockWithBiometrics()
            }
        }
        Input(label: "Master password", value: $password, secret: true)
        Problem(message: message)
        Primary(text: busy ? "Please wait" : "Unlock", enabled: !busy && !password.isEmpty) {
            open { try await $0.unlock(password: password) }
        }
    }

    private func unlockWithBiometrics() {
        open { snapshot in
            guard let key = try await Biometrics.vaultKey(for: snapshot.account.id) else { return nil }

            return try snapshot.unlock(vaultKey: key)
        }
    }

    private func open(_ unlock: @escaping @MainActor (Snapshot) async throws -> Unlocked?) {
        guard let snapshot, !busy else { return }
        busy = true
        message = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                if let me = try await unlock(snapshot) {
                    opened = (me, try Pins(AppGroup.store, accountId: me.account.id))
                    password = ""
                }
            } catch {
                message = error.localizedDescription
            }
        }
    }
}

struct FillView: View {
    let urls: [String]
    let fill: (String, String) -> Void
    let cancel: () -> Void

    var body: some View {
        UnlockedVault(title: "Fill with OwnPass", cancel: cancel) { snapshot, me, pins in
            LoginList(all: snapshot.logins(me, pins: pins), urls: urls, fill: fill)
        }
    }
}

private struct LoginList: View {
    let all: [Login]
    let urls: [String]
    let fill: (String, String) -> Void
    @State private var query = ""
    @State private var searching = false
    @State private var asking: Login?

    var body: some View {
        list
    }

    @ViewBuilder
    private var list: some View {
        let needles = query.lowercased().split(separator: " ")
        let here = all.filter { login in urls.contains { login.isFor($0) } }
        let shown = searching
            ? all.filter { login in needles.allSatisfy { "\(login.item.name) \(login.username)".lowercased().contains($0) } }
            : here
        Hint(urls.first ?? "")
        if searching { Input(label: "Search your vault", value: $query) }
        if shown.isEmpty {
            Hint(searching ? "Nothing found." : "You have no login for this address yet.")
        } else {
            Card {
                LazyVStack(spacing: 0) {
                    ForEach(shown) { login in
                        Button {
                            // A login saved for another address is only filled after the person has seen where it goes.
                            if urls.contains(where: { login.isFor($0) }) {
                                fill(login.username, login.password)
                            } else {
                                asking = login
                            }
                        } label: {
                            HStack(spacing: 12) {
                                TypeTile(type: login.item.type)
                                VStack(alignment: .leading) {
                                    Text(login.item.name).font(.medium()).foregroundStyle(Color.opNavy).lineLimit(1)
                                    Hint(login.username.isEmpty ? "No username" : login.username)
                                }
                                Spacer()
                                Text("Fill").font(.bold())
                            }
                            .padding(.horizontal, 12).frame(minHeight: 62)
                        }
                        Divider()
                    }
                }
            }
        }
        if !searching {
            Button("Search the whole vault") { searching = true }.frame(maxWidth: .infinity, minHeight: 44)
        }
        Color.clear.frame(height: 0)
            .alert("Fill in here?", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { login in
                Button("Fill") { fill(login.username, login.password) }
                Button("Cancel", role: .cancel) {}
            } message: { login in
                Text("\"\(login.item.name)\" is not saved for \(urls.first ?? "this app"). Only fill it in if you trust this address.")
            }
    }
}
