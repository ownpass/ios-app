import OwnPassCore
import SwiftUI

@main
struct OwnPassApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .overlay(alignment: .bottom) {
                    if let text = model.toastText {
                        Text(text).font(.text(14)).foregroundStyle(.white)
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .background(Color.opNavy, in: Capsule())
                            .padding(.bottom, 80)
                    }
                }
                // No passwords in the picture of the app switcher.
                .overlay {
                    if phase != .active {
                        ZStack {
                            Color.porcelain.ignoresSafeArea()
                            MarkTile(size: 72)
                        }
                    }
                }
                .preferredColorScheme(.light)
                .tint(.greenDark)
                .onChange(of: phase) { old, new in
                    if new == .background { model.onLeave() }
                    if new == .active { model.onReturn() }
                }
                // The vault locks when the phone does (crypto-spec 8.1).
                .onReceive(NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataWillBecomeUnavailableNotification
                )) { _ in model.lock() }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        switch app.state {
        case .loggedOut:
            if let step = app.step {
                LoginStepView(step: step)
            } else {
                LoginView()
            }
        case .locked:
            UnlockView()
        case .unlocked:
            TabView {
                VaultView().tabItem { Label("Vault", systemImage: "lock.rectangle.stack") }
                NavigationStack { GeneratorView() }.tabItem { Label("Generator", systemImage: "dice") }
                NavigationStack { SettingsView() }.tabItem { Label("Settings", systemImage: "slider.horizontal.3") }
            }
        }
    }
}
