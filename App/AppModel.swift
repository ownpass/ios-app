import AuthenticationServices
import Observation
import OwnPassCore
import SwiftUI
import UniformTypeIdentifiers

/// What the person chose on the settings screen.
@Observable
final class AppSettings {
    var lockAfterSeconds = UserDefaults.standard.object(forKey: "lockAfter") as? Int ?? 60 {
        didSet { UserDefaults.standard.set(lockAfterSeconds, forKey: "lockAfter") }
    }

    var clipboardSeconds = UserDefaults.standard.object(forKey: "clipboard") as? Int ?? 30 {
        didSet { UserDefaults.standard.set(clipboardSeconds, forKey: "clipboard") }
    }
}

/// The state behind the screens. Everything that belongs to an unlocked vault is dropped as soon as the session locks.
@MainActor
@Observable
final class AppModel {
    let settings = AppSettings()

    @ObservationIgnored private let manager = SessionManager(
        transport: URLSessionTransport(), devices: DeviceStore(AppGroup.store)
    )
    @ObservationIgnored private var openVault: Vault?
    @ObservationIgnored private var openSharing: Sharing?
    @ObservationIgnored private var openFolders: Folders?
    /// Lives as long as the open vault.
    @ObservationIgnored private(set) var icons: SiteIcons?
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    /// The session and the vault are not observable, so this is bumped when they may have changed.
    private var revision = 0

    private(set) var busy = false
    var message: String?
    private(set) var step: LoginStep?
    private(set) var report: SyncReport?
    private(set) var syncedAt: Date?
    /// The folder on screen, nil when the list is not one folder.
    var folderFilter: String?
    private(set) var foldersFailed = false
    /// The person tapped "Lock": do not ask for their face straight away.
    private(set) var lockedByHand = false
    /// Nil until iOS has been asked.
    private(set) var autofill: Bool?
    private(set) var toastText: String?

    init() {
        manager.lockAfter = TimeInterval(settings.lockAfterSeconds)
        // The server does not accept this session any more, so nothing kept for it may stay.
        manager.onSessionLost = { [weak self] in
            self?.forgetCopies()
            self?.changed()
        }
    }

    var state: SessionState { read { manager.state } }
    var vault: Vault? { read { openVault } }
    var sharing: Sharing? { read { openSharing } }
    var folders: Folders? { read { openFolders } }
    var account: Account? { read { manager.unlocked?.account } }
    var lastLogin: LastLogin? { read { manager.lastLogin } }
    var biometricOn: Bool { read { manager.accountId.map(Biometrics.isEnabled(for:)) == true } }

    private func read<Value>(_ value: () -> Value) -> Value {
        _ = revision

        return value()
    }

    /// Runs a call that takes a while. One at a time; the error message of a failure is shown.
    func run(_ action: @escaping @MainActor () async throws -> Void, then: @escaping @MainActor () -> Void = {}) {
        if busy { return }
        busy = true
        message = nil
        Task {
            do {
                try await action()
                busy = false
                then()
            } catch {
                busy = false
                message = error.localizedDescription
            }
            changed()
        }
    }

    /// Looks at the session again, and forgets everything of the vault when it is not unlocked any more.
    func changed() {
        if manager.state != .unlocked {
            openVault = nil
            openSharing = nil
            openFolders = nil
            folderFilter = nil
            foldersFailed = false
            icons = nil
            report = nil
            syncedAt = nil
        }
        revision += 1
        saveSnapshot()
    }

    // MARK: Logging in

    private func signIn(_ next: @escaping @MainActor () async throws -> LoginStep) {
        var result: LoginStep?
        run({ result = try await next() }) { [weak self] in
            if case .done = result {
                self?.step = nil
                self?.open()
            } else {
                self?.step = result
            }
        }
    }

    func login(server: String, email: String, password: String) {
        signIn { try await self.manager.login(server: server, email: email, password: password) }
    }

    func registerDevice(_ name: String) {
        signIn { try await self.manager.registerDevice(name: name) }
    }

    func activate(_ deviceId: String, _ code: String) {
        signIn { try await self.manager.activate(deviceId: deviceId, code: code) }
    }

    func verifyMfa(_ code: String) {
        signIn { try await self.manager.verifyMfa(code: code) }
    }

    func resendCode(_ deviceId: String) {
        run({ try await self.manager.resendCode(deviceId: deviceId) }) { self.toast("We sent a new code.") }
    }

    func cancelLogin() {
        step = nil
        message = nil
    }

    // MARK: Locking

    func unlock(_ password: String) {
        run({ try await self.manager.unlock(password: password) }) { self.open() }
    }

    func unlockWithBiometrics() {
        guard let id = manager.accountId else { return }
        var opened = false
        run({
            guard let key = try await Biometrics.vaultKey(for: id) else { return }
            do {
                try await self.manager.unlock(vaultKey: key)
                opened = true
            } catch let error as APIError {
                throw error
            } catch let error as URLError {
                throw error
            } catch {
                // The vault key was rotated: this copy is of no use any more.
                Biometrics.disable()
                throw OwnPassError("Enter your password. \(Biometrics.name) unlock has to be turned on again.")
            }
        }) { if opened { self.open() } }
    }

    func turnOnBiometrics() {
        guard let unlocked = manager.unlocked else { return }
        run { try await Biometrics.enable(accountId: unlocked.account.id, vaultKey: unlocked.vaultKey) }
    }

    func turnOffBiometrics() {
        Biometrics.disable()
        changed()
    }

    /// The lock button.
    func lockNow() {
        lockedByHand = true
        lock()
    }

    func lock() {
        if manager.state != .unlocked { return }
        manager.lock()
        message = nil
        changed()
    }

    func logout() {
        step = nil
        message = nil
        // Lock first: the screen changes at once, and the server is told in the background.
        manager.lock()
        forgetCopies()
        changed()
        // Not through run(): logging out must not be skipped because something else is busy.
        Task {
            await manager.logout()
            changed()
        }
    }

    private func forgetCopies() {
        Biometrics.disable()
        AppGroup.snapshot?.delete()
    }

    func onLeave() {
        manager.onLeave()
        if settings.lockAfterSeconds == 0 { lock() }
    }

    func onReturn() {
        manager.onReturn()
        changed()
        if openVault != nil { sync() }
        Task { await refreshAutofill() }
    }

    func setLockAfter(_ seconds: Int) {
        settings.lockAfterSeconds = seconds
        manager.lockAfter = TimeInterval(seconds)
    }

    // MARK: The vault

    /// Builds the vault of a session that was just unlocked, and reads it.
    private func open() {
        guard let unlocked = manager.unlocked, let api = manager.client else { return }
        let id = unlocked.account.id
        lockedByHand = false
        Biometrics.keepOnly(for: id)
        if let old = AppGroup.snapshot?.load(), old.account.id != id { AppGroup.snapshot?.delete() }
        do {
            let vault = try Vault(
                api: api, me: unlocked, store: AppGroup.store, pins: try Pins(AppGroup.store, accountId: id)
            )
            openVault = vault
            openSharing = Sharing(api: api, vault: vault, me: unlocked)
            openFolders = Folders(api: api, me: unlocked)
            icons = SiteIcons(api: api)
            revision += 1
            Task { await refreshAutofill() }
            sync()
        } catch {
            message = "What this phone knows about your vault is damaged. Delete the app and install it again."
        }
    }

    func sync() {
        guard let vault = openVault, let sharing = openSharing, let folders = openFolders else { return }
        var result: SyncReport?
        run({
            try await vault.loadTypes()
            try await sharing.loadDirectory()
            result = try await vault.sync()
            // Without them the vault is still usable, as one flat list.
            do {
                try await folders.load()
                self.foldersFailed = false
            } catch {
                self.foldersFailed = true
            }
        }) {
            if self.openVault === vault {
                self.report = result
                self.syncedAt = Date()
            }
        }
    }

    /// The person accepted the changed key of an owner.
    func acceptKey(_ accountId: String) {
        guard let vault = openVault, let changed = vault.blocked[accountId] else { return }
        var result: SyncReport?
        run({
            vault.pins.accept(accountId, changed.offered)
            result = try await vault.resync()
        }) { self.report = result }
    }

    // MARK: AutoFill

    var autofillOn: Bool { autofill == true }

    func refreshAutofill() async {
        autofill = await ASCredentialIdentityStore.shared.state().isEnabled
        saveSnapshot()
    }

    /// Keeps the copy that AutoFill reads up to date, and removes it when AutoFill is off.
    private func saveSnapshot() {
        guard let file = AppGroup.snapshot else { return }
        // Before the first look at the setting nothing is known, and the copy stays.
        if autofill == false { file.delete() }
        if autofill != true { return }
        guard let vault = openVault, syncedAt != nil, let unlocked = manager.unlocked, let api = manager.client else {
            return
        }
        try? file.save(Snapshot(
            server: api.server, account: unlocked.account, keys: unlocked.keys, types: vault.rawTypes,
            records: Array(vault.records.values)
        ))
    }

    // MARK: Small things

    func toast(_ text: String) {
        toastText = text
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { toastText = nil }
        }
    }

    /// Copies a value. A secret stays on this phone and is removed from the clipboard after a while.
    func copy(_ label: String, _ value: String, secret: Bool) {
        var options: [UIPasteboard.OptionsKey: Any] = [:]
        if secret {
            options[.localOnly] = true
            options[.expirationDate] = Date().addingTimeInterval(TimeInterval(settings.clipboardSeconds))
        }
        UIPasteboard.general.setItems([[UTType.plainText.identifier: value]], options: options)
        toast("\(label) copied")
    }
}
