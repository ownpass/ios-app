import Clibsodium
import Crypto
import Foundation

/// The key derivation settings the server keeps for an account (crypto-spec 5.1).
public struct Kdf: Codable, Equatable, Sendable {
    public var version: Int
    public var algorithm: String
    public var memoryKiB: Int
    public var iterations: Int
    public var parallelism: Int
    public var salt: String

    public init(version: Int, algorithm: String, memoryKiB: Int, iterations: Int, parallelism: Int, salt: String) {
        self.version = version
        self.algorithm = algorithm
        self.memoryKiB = memoryKiB
        self.iterations = iterations
        self.parallelism = parallelism
        self.salt = salt
    }

    /// Reads the settings strictly: a missing or odd value is an error.
    public init(_ json: JSON) throws {
        self.init(
            version: try json.int("version"),
            algorithm: try json.string("algorithm"),
            memoryKiB: try json.int("memoryKiB"),
            iterations: try json.int("iterations"),
            parallelism: try json.int("parallelism"),
            salt: try json.string("salt")
        )
    }

    /// A server cannot make a client derive with weaker or absurd settings.
    public func requireAllowed() throws {
        guard version == 1, algorithm == "argon2id",
              (19456...262144).contains(memoryKiB), (2...10).contains(iterations), parallelism == 1,
              salt.count == 32, salt.allSatisfy({ "0123456789abcdef".contains($0) })
        else { throw OwnPassError("The server sent key derivation settings that are not allowed.") }
    }
}

public func randomBytes(_ count: Int) -> Data {
    var generator = SystemRandomNumberGenerator()

    return Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
}

/// Argon2id of the NFKC-normalized password, 32 bytes. libsodium always uses a parallelism of 1.
public func argon2id(_ password: String, _ kdf: Kdf) throws -> Data {
    try kdf.requireAllowed()
    guard sodium_init() >= 0 else { throw OwnPassError("The cryptography library did not start.") }
    let salt = [UInt8](try Data(hex: kdf.salt))
    var normalized = [CChar](password.precomposedStringWithCompatibilityMapping.utf8.map { CChar(bitPattern: $0) })
    let length = normalized.count
    // An empty array has no address to give to C.
    normalized.append(0)
    var out = [UInt8](repeating: 0, count: 32)
    let result = crypto_pwhash(
        &out, 32, normalized, UInt64(length), salt,
        UInt64(kdf.iterations), numericCast(kdf.memoryKiB * 1024), crypto_pwhash_alg_argon2id13()
    )
    normalized.withUnsafeMutableBytes { _ = $0.initializeMemory(as: UInt8.self, repeating: 0) }
    guard result == 0 else { throw OwnPassError("This device does not have enough free memory to check the password.") }

    return Data(out)
}

/// HKDF-SHA256 with an empty salt, 32 bytes out.
public func hkdf(_ input: Data, _ info: String) -> Data {
    let key = HKDF<SHA256>.deriveKey(
        inputKeyMaterial: SymmetricKey(data: input), info: Data(info.utf8), outputByteCount: 32
    )

    return key.withUnsafeBytes { Data($0) }
}

public func sha256(_ data: Data) -> Data {
    Data(SHA256.hash(data: data))
}

/// Enc of crypto-spec 6.2. The nonce is only given by the tests.
public func encrypt(_ key: Data, _ plain: Data, aad: String, nonce: Data = randomBytes(12)) throws -> String {
    let box = try AES.GCM.seal(
        plain, using: SymmetricKey(data: key), nonce: AES.GCM.Nonce(data: nonce), authenticating: Data(aad.utf8)
    )

    return "1.\(nonce.base64URL).\((box.ciphertext + box.tag).base64URL)"
}

/// Dec of crypto-spec 6.2. Throws on an unknown suite or when the tag does not verify.
public func decrypt(_ key: Data, _ encrypted: String, aad: String) throws -> Data {
    let parts = encrypted.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    guard parts.count == 3, parts[0] == "1" else { throw OwnPassError("Unsupported encrypted value") }
    let nonce = try Data(base64URL: parts[1])
    let body = try Data(base64URL: parts[2])
    guard nonce.count == 12, body.count >= 16 else { throw OwnPassError("Unsupported encrypted value") }
    let box = try AES.GCM.SealedBox(
        nonce: AES.GCM.Nonce(data: nonce), ciphertext: body.dropLast(16), tag: body.suffix(16)
    )

    return try AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: Data(aad.utf8))
}

public func x25519PublicKey(_ secretKey: Data) throws -> Data {
    try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: secretKey).publicKey.rawRepresentation
}

/// Throws for a low-order public key, whose shared secret would be all zero (crypto-spec 7.8.2).
public func x25519(_ secretKey: Data, _ publicKey: Data) throws -> Data {
    let secret = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: secretKey)
        .sharedSecretFromKeyAgreement(with: Curve25519.KeyAgreement.PublicKey(rawRepresentation: publicKey))
        .withUnsafeBytes { Data($0) }
    guard secret.contains(where: { $0 != 0 }) else { throw OwnPassError("This public key is not usable.") }

    return secret
}
