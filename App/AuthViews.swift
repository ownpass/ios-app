import OwnPassCore
import SwiftUI

private struct Intro: View {
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 8) {
            MarkTile(size: 72)
            Text(title).font(.display()).foregroundStyle(Color.opNavy).padding(.top, 8)
            Text(text).font(.text(14)).foregroundStyle(Color.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }
}

struct LoginView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var server = ""
    @State private var email = ""
    @State private var password = ""

    private var complete: Bool { !server.isEmpty && !email.isEmpty && !password.isEmpty }

    var body: some View {
        Page {
            Intro(title: "OwnPass", text: "Log in to your own server")
            Input(label: "Server", value: $server, keyboard: .URL)
            Input(label: "E-mail address", value: $email, keyboard: .emailAddress)
            Input(label: "Master password", value: $password, secret: true)
            Problem(message: app.message)
            Primary(text: app.busy ? "Please wait" : "Log in", enabled: !app.busy && complete) {
                app.login(server: server, email: email, password: password)
            }
            Button("I forgot my password") {
                do {
                    if let url = URL(string: try normalizeServerURL(server)) { openURL(url) }
                } catch {
                    app.message = error.localizedDescription
                }
            }
            .disabled(server.isEmpty)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            server = app.lastLogin?.server ?? ""
            email = app.lastLogin?.email ?? ""
        }
    }
}

struct LoginStepView: View {
    @Environment(AppModel.self) private var app
    let step: LoginStep
    @State private var name = UIDevice.current.name
    @State private var code = ""

    init(step: LoginStep) {
        self.step = step
    }

    var body: some View {
        let email = app.lastLogin?.email ?? ""
        Page {
            Button { app.cancelLogin() } label: { Label("Back", systemImage: "chevron.left") }
            switch step {
            case .device:
                Intro(title: "Approve this phone", text: "This phone is new to your account. We will send a code to:\n\(email)")
                Input(label: "Device name", value: $name)
                Problem(message: app.message)
                Primary(text: "Send the code", enabled: !app.busy && !name.isEmpty) { app.registerDevice(name) }
            case .code(let deviceId):
                Intro(title: "Approve this phone", text: "Enter the code we sent to:\n\(email)")
                Input(label: "Activation code", value: $code)
                Problem(message: app.message)
                Primary(text: "Approve phone", enabled: !app.busy && !code.isEmpty) { app.activate(deviceId, code) }
                Button("Send a new code") { app.resendCode(deviceId) }.frame(maxWidth: .infinity)
            case .mfa:
                Intro(title: "Two-step verification", text: "Enter the code from your authenticator app.")
                Input(label: "Code", value: $code, keyboard: .numberPad)
                Problem(message: app.message)
                Primary(text: "Continue", enabled: !app.busy && !code.isEmpty) { app.verifyMfa(code) }
            case .done:
                EmptyView()
            }
        }
    }
}

struct UnlockView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    @State private var password = ""
    @State private var asked = false

    var body: some View {
        let last = app.lastLogin
        let host = last?.server.replacingOccurrences(of: "https://", with: "")
        Page {
            Intro(title: "Vault locked", text: [last?.email, host].compactMap { $0 }.joined(separator: "\n"))
            if app.biometricOn {
                Button { app.unlockWithBiometrics() } label: {
                    Image(systemName: Biometrics.symbol).font(.system(size: 48))
                        .frame(width: 96, height: 96)
                        .background(Color.greenTint, in: Circle())
                }
                .accessibilityLabel("Unlock with \(Biometrics.name)")
                .disabled(app.busy)
                .frame(maxWidth: .infinity)
            }
            Input(label: "Master password", value: $password, secret: true)
            Problem(message: app.message)
            Primary(text: app.busy ? "Please wait" : "Unlock", enabled: !app.busy && !password.isEmpty) {
                app.unlock(password)
            }
            Button("Log out") { app.logout() }.frame(maxWidth: .infinity)
        }
        .onAppear { ask() }
        .onChange(of: phase) { ask() }
    }

    /// Only on a screen the person looks at.
    private func ask() {
        if phase == .active, app.biometricOn, !app.lockedByHand, !asked {
            asked = true
            app.unlockWithBiometrics()
        }
    }
}
