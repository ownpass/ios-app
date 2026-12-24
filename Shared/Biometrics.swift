import Foundation
import LocalAuthentication
import OwnPassCore
import Security

/// Optionally keeps a copy of the vault key in the keychain, readable only after a biometric check and gone when new
/// biometrics are enrolled (crypto-spec 8). It never leaves this phone.
enum Biometrics {
    private static let service = "io.github.ownpass.unlock"
    private static let owner = "biometricAccount"

    static var kind: LABiometryType {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)

        return context.biometryType
    }

    static var name: String { kind == .touchID ? "Touch ID" : "Face ID" }

    static var symbol: String { kind == .touchID ? "touchid" : "faceid" }

    static func isEnabled(for accountId: String) -> Bool {
        account == accountId
    }

    private static var account: String? {
        AppGroup.store.data(forKey: owner).map { String(decoding: $0, as: UTF8.self) }
    }

    static func disable() {
        SecItemDelete(query() as CFDictionary)
        AppGroup.store.set(nil, forKey: owner)
    }

    /// Forgets the copy when it belongs to another account than the one that just logged in.
    static func keepOnly(for accountId: String) {
        if let account, account != accountId { disable() }
    }

    static func enable(accountId: String, vaultKey: Data) async throws {
        try await authenticate("Turn on \(name) unlock", context: LAContext())
        disable()
        guard let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil
        ) else { throw OwnPassError("\(name) unlock could not be turned on.") }
        var attributes = query()
        attributes[kSecAttrAccount] = accountId
        attributes[kSecValueData] = vaultKey
        attributes[kSecAttrAccessControl] = access
        guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess else {
            throw OwnPassError("Set a passcode on this phone first.")
        }
        AppGroup.store.set(Data(accountId.utf8), forKey: owner)
    }

    /// Nil when the person chose to type the password instead.
    static func vaultKey(for accountId: String) async throws -> Data? {
        let context = LAContext()
        context.localizedFallbackTitle = ""
        do {
            try await authenticate("Unlock OwnPass", context: context)
        } catch let error as LAError where [.userCancel, .appCancel, .systemCancel, .userFallback].contains(error.code) {
            return nil
        }
        var request = query()
        request[kSecAttrAccount] = accountId
        request[kSecReturnData] = true
        request[kSecUseAuthenticationContext] = context
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess, let key = result as? Data else {
            disable()
            throw OwnPassError("\(name) unlock was reset. Enter your password.")
        }

        return key
    }

    private static func authenticate(_ reason: String, context: LAContext) async throws {
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else {
            throw OwnPassError("Set up Face ID or Touch ID on this phone first.")
        }
        _ = try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason)
    }

    private static func query() -> [CFString: Any] {
        var query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service]
        // An app group also works as a keychain access group, which lets AutoFill read the copy.
        if AppGroup.available { query[kSecAttrAccessGroup] = AppGroup.id }

        return query
    }
}
