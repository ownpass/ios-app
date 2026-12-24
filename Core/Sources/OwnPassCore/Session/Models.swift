import Foundation

public struct Account: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let email: String
    public let role: String
    public let mfaEnabled: Bool
    public let publicKey: String

    public init(id: String, name: String, email: String, role: String, mfaEnabled: Bool, publicKey: String) {
        self.id = id
        self.name = name
        self.email = email
        self.role = role
        self.mfaEnabled = mfaEnabled
        self.publicKey = publicKey
    }

    init(_ json: JSON) throws {
        self.init(
            id: try json.string("id"), name: try json.string("name"), email: try json.string("email"),
            role: try json.string("role"), mfaEnabled: try json.bool("mfaEnabled"),
            publicKey: try json.string("publicKey")
        )
    }
}

/// The wrapped key material of an account (docs/openapi.yaml, AccountKeys).
public struct AccountKeys: Codable, Equatable, Sendable {
    public let accountId: String
    public let kdf: Kdf
    public let protectedVaultKey: String
    public let encryptedPrivateKey: String

    public init(accountId: String, kdf: Kdf, protectedVaultKey: String, encryptedPrivateKey: String) {
        self.accountId = accountId
        self.kdf = kdf
        self.protectedVaultKey = protectedVaultKey
        self.encryptedPrivateKey = encryptedPrivateKey
    }

    init(_ json: JSON) throws {
        self.init(
            accountId: try json.string("accountId"), kdf: try Kdf(try json.child("kdf")),
            protectedVaultKey: try json.string("protectedVaultKey"),
            encryptedPrivateKey: try json.string("encryptedPrivateKey")
        )
    }
}

/// What an unlocked session holds. It only ever lives in memory.
public struct Unlocked: Sendable {
    public let account: Account
    public let keys: AccountKeys
    public let vaultKey: Data
    public let secretKey: Data

    public init(account: Account, keys: AccountKeys, vaultKey: Data, secretKey: Data) {
        self.account = account
        self.keys = keys
        self.vaultKey = vaultKey
        self.secretKey = secretKey
    }
}

public struct WrongPasswordError: LocalizedError {
    public var errorDescription: String? { "That password is not right." }
}

/// Unwraps the vault key and the private key with the key encryption key.
public func openKeys(kek: Data, keys: AccountKeys, account: Account) throws -> Unlocked {
    guard keys.accountId == account.id else { throw OwnPassError("The server sent the keys of another account.") }
    let vaultKey: Data
    do {
        vaultKey = try decrypt(kek, keys.protectedVaultKey, aad: AAD.vaultKey(keys.accountId))
    } catch {
        throw WrongPasswordError()
    }

    return try openWithVaultKey(vaultKey, keys: keys, account: account)
}

/// The second half of `openKeys`, for a vault key that biometrics gave back. The public key the server shows must
/// belong to the private key just unwrapped, or the server is lying about who this account is.
public func openWithVaultKey(_ vaultKey: Data, keys: AccountKeys, account: Account) throws -> Unlocked {
    guard keys.accountId == account.id else { throw OwnPassError("The server sent the keys of another account.") }
    let secretKey = try decrypt(vaultKey, keys.encryptedPrivateKey, aad: AAD.privateKey(keys.accountId))
    guard try x25519PublicKey(secretKey).base64URL == account.publicKey else {
        throw OwnPassError("The server sent a public key that does not match your private key.")
    }

    return Unlocked(account: account, keys: keys, vaultKey: vaultKey, secretKey: secretKey)
}
