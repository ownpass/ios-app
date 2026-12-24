import Foundation

public enum SessionState {
    case loggedOut, locked, unlocked
}

/// Seconds on a clock that also runs while the phone sleeps, and that setting the time does not change.
public func monotonicSeconds() -> TimeInterval {
    var time = timespec()
    #if os(Linux)
    clock_gettime(CLOCK_BOOTTIME, &time)
    #else
    clock_gettime(CLOCK_MONOTONIC, &time)
    #endif

    return TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1_000_000_000
}

/// The one session of the app: log in, lock, unlock and log out. Tokens and keys live in memory only, so a killed
/// process means logging in again.
@MainActor
public final class SessionManager {
    private let transport: HTTPTransport
    private let devices: DeviceStore
    private let clock: () -> TimeInterval

    /// Goes up on every lock and logout, so that a slow login or unlock cannot undo one.
    private var epoch = 0
    private var api: APIClient?
    private var account: Account?
    private var flow: LoginFlow?
    private var leftAt: TimeInterval?

    /// How long the app may be away before it locks. crypto-spec 8.1: one minute, and people can shorten it.
    public var lockAfter: TimeInterval = 60
    public private(set) var unlocked: Unlocked?

    /// Called when the server ended the session, so that copies kept for it can be dropped.
    public var onSessionLost: () -> Void = {}

    public init(transport: HTTPTransport, devices: DeviceStore, clock: @escaping () -> TimeInterval = monotonicSeconds) {
        self.transport = transport
        self.devices = devices
        self.clock = clock
    }

    public var state: SessionState {
        unlocked != nil ? .unlocked : account != nil ? .locked : .loggedOut
    }

    /// The client of the signed in server, for the vault.
    public var client: APIClient? { account == nil ? nil : api }

    /// The account of the session, also while it is locked.
    public var accountId: String? { account?.id }

    public var lastLogin: LastLogin? { devices.lastLogin() }

    public func login(server: String, email: String, password: String) async throws -> LoginStep {
        let client = APIClient(transport: transport, server: try normalizeServerURL(server))
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let started = LoginFlow(api: client, devices: devices, email: address)
        clear()
        api = client
        flow = started
        client.onSessionLost = { [weak self, weak client] in
            guard let self, self.api === client else { return }
            self.clear()
            self.onSessionLost()
        }
        devices.saveLastLogin(LastLogin(server: client.server, email: address))

        return try await step(epoch) { try await started.begin(password: password) }
    }

    public func registerDevice(name: String) async throws -> LoginStep {
        let current = try currentFlow()

        return try await step(epoch) { try await current.registerDevice(name: name) }
    }

    public func resendCode(deviceId: String) async throws {
        try await currentFlow().resendCode(deviceId: deviceId)
    }

    public func activate(deviceId: String, code: String) async throws -> LoginStep {
        let current = try currentFlow()

        return try await step(epoch) { try await current.activate(deviceId: deviceId, code: code) }
    }

    public func verifyMfa(code: String) async throws -> LoginStep {
        let current = try currentFlow()

        return try await step(epoch) { try await current.verifyMfa(code: code) }
    }

    /// Checks the password on the phone, against the wrapped keys: a wrong one simply fails to decrypt them.
    public func unlock(password: String) async throws {
        try await reopen { keys, owner in
            let root = try await deriveRootInBackground(password, keys.kdf)

            return try openKeys(kek: root.kek, keys: keys, account: owner)
        }
    }

    /// Unlocks with the copy of the vault key that biometrics protect. It fails once the vault key was replaced.
    public func unlock(vaultKey: Data) async throws {
        try await reopen { keys, owner in try openWithVaultKey(vaultKey, keys: keys, account: owner) }
    }

    /// Reading the keys also proves that the session still exists.
    private func reopen(_ open: (AccountKeys, Account) async throws -> Unlocked) async throws {
        guard let client = api, let owner = account else { throw OwnPassError("Log in again.") }
        let at = epoch
        let opened = try await open(try AccountKeys(try await client.json("GET", "/v1/account/keys")), owner)
        if epoch == at { unlocked = opened }
    }

    public func lock() {
        epoch += 1
        unlocked = nil
    }

    /// Forgets the session here even when the server cannot be told.
    public func logout() async {
        let client = self.client
        clear()
        // The access token expires by itself when this fails.
        _ = try? await client?.send("POST", "/v1/auth/logout")
        client?.setSession(nil)
    }

    /// Call when the app leaves the screen.
    public func onLeave() {
        leftAt = clock()
    }

    /// Call when the app returns: locks it when it was away too long.
    public func onReturn() {
        let left = leftAt
        leftAt = nil
        if let left, clock() - left >= lockAfter { lock() }
    }

    private func currentFlow() throws -> LoginFlow {
        guard let flow else { throw OwnPassError("Log in again.") }

        return flow
    }

    private func step(_ at: Int, _ run: () async throws -> LoginStep) async throws -> LoginStep {
        let result = try await run()
        if case .done(let opened) = result {
            guard epoch == at else { throw OwnPassError("Log in again.") }
            unlocked = opened
            account = opened.account
            flow = nil
            leftAt = nil
        }

        return result
    }

    private func clear() {
        epoch += 1
        unlocked = nil
        account = nil
        flow = nil
        api = nil
        leftAt = nil
    }
}
