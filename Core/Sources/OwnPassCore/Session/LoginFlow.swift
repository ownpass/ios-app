import Foundation

/// What the login needs next.
public enum LoginStep {
    /// The server does not accept this phone.
    case device
    /// A code was mailed to activate the device.
    case code(deviceId: String)
    case mfa
    case done(Unlocked)
}

/// The login of crypto-spec 5.3 as a small state machine: password, then device, then second factor. The key
/// encryption key stays in this object until the server has released the wrapped keys.
@MainActor
final class LoginFlow {
    private let api: APIClient
    private let devices: DeviceStore
    private let email: String
    private var kek: Data?

    init(api: APIClient, devices: DeviceStore, email: String) {
        self.api = api
        self.devices = devices
        self.email = email
    }

    func begin(password: String) async throws -> LoginStep {
        let answer = try await api.json("GET", "/v1/auth/prelogin", auth: .none, query: [("email", email)])
        // Deriving validates the settings first.
        let keys = try await deriveRootInBackground(password, try Kdf(try answer.child("kdf")))
        kek = keys.kek

        var body: [String: JSON] = [
            "email": .string(email), "authKey": .string(keys.authKey.base64URL), "client": .string(clientID),
        ]
        if let known = devices.device(server: api.server, email: email) { body["deviceToken"] = .string(known.token) }

        return try next(try await api.json("POST", "/v1/auth/login", body: .object(body), auth: .none))
    }

    /// A new device: the server mails a code and gives the token that proves it is this device.
    func registerDevice(name: String) async throws -> LoginStep {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let made = try await api.json("POST", "/v1/devices", body: .object(["name": .string(trimmed)]), auth: .pending)
        let device = KnownDevice(id: try made.child("device").string("id"), token: try made.string("deviceToken"))
        devices.saveDevice(server: api.server, email: email, device: device)

        return .code(deviceId: device.id)
    }

    func resendCode(deviceId: String) async throws {
        try await api.send("POST", "/v1/devices/\(deviceId)/code", auth: .pending)
    }

    func activate(deviceId: String, code: String) async throws -> LoginStep {
        try next(try await api.json(
            "POST", "/v1/devices/\(deviceId)/activate", body: codeBody(code), auth: .pending
        ))
    }

    func verifyMfa(code: String) async throws -> LoginStep {
        try next(try await api.json("POST", "/v1/auth/mfa", body: codeBody(code), auth: .pending))
    }

    private func codeBody(_ code: String) -> JSON {
        .object(["code": .string(code.trimmingCharacters(in: .whitespacesAndNewlines))])
    }

    private func next(_ result: JSON) throws -> LoginStep {
        switch try result.string("status") {
        case "device_required":
            api.setPending(try result.string("pendingToken"))

            return .device

        case "mfa_required":
            api.setPending(try result.string("pendingToken"))

            return .mfa

        case "authenticated":
            guard let wrapping = kek else { throw OwnPassError("Log in again.") }
            let unlocked = try openKeys(
                kek: wrapping,
                keys: try AccountKeys(try result.child("keys")),
                account: try Account(try result.child("account"))
            )
            api.setSession(try Tokens(try result.child("session")))
            kek = nil

            return .done(unlocked)

        default:
            throw OwnPassError("This server asks for a step this app does not know. Update the app.")
        }
    }
}
