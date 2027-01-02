import OwnPassCore
import SwiftUI

struct NoPasskeyRegistrationView: View {
    let cancel: () -> Void

    var body: some View {
        Page {
            MarkTile(size: 72)
            Text("Save it elsewhere for now").font(.display())
            Hint("OwnPass on iPhone signs in with your passkeys, but cannot save new ones yet. Make it on a computer with the OwnPass browser extension, or choose another place to save it.")
            Primary(text: "Close", action: cancel)
        }
    }
}

/// Unlocks the copy of the vault and signs in with one of the passkeys of the website.
struct PasskeyListView: View {
    let rpId: String
    let allowed: [Data]
    let use: (Passkey) throws -> Void
    let cancel: () -> Void

    var body: some View {
        UnlockedVault(title: "Sign in with OwnPass", cancel: cancel) { snapshot, me, pins in
            PasskeyChoices(rpId: rpId, found: passkeys(for: rpId, allowed: allowed, in: snapshot.items(me, pins: pins)), use: use)
        }
    }
}

private struct PasskeyChoices: View {
    let rpId: String
    let found: [StoredPasskey]
    let use: (Passkey) throws -> Void
    @State private var message: String?

    var body: some View {
        Hint(rpId)
        Problem(message: message)
        if found.isEmpty {
            Hint("You have no passkey for this website in OwnPass.")
        }
        ForEach(found) { stored in
            Primary(text: stored.passkey.userName.isEmpty ? stored.itemName : stored.passkey.userName) {
                do {
                    try use(stored.passkey)
                } catch {
                    message = error.localizedDescription
                }
            }
        }
    }
}
