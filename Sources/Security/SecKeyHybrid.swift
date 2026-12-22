import Crypto
import _CryptoExtras
import Foundation

extension SecKeyAlgorithm {
    struct ECIESScheme {
        let hash: SecKeyAlgorithm.Hash
        let variableIV: Bool
    }

    var rsaHybridHash: Hash? { Self.rsaHybridSchemes[self] }

    var eciesScheme: ECIESScheme? { Self.eciesSchemes[self] }

    private static func makeRSAHybrid(_ hash: Hash) -> SecKeyAlgorithm {
        SecKeyAlgorithm(rawValue: "algid:encrypt:RSA:OAEP:\(hash.name):AESGCM")
    }

    private static func makeECIES(cofactor: Bool, _ hash: Hash, variableIV: Bool) -> SecKeyAlgorithm {
        SecKeyAlgorithm(
            rawValue: "algid:encrypt:ECIES:ECDH" + (cofactor ? "C" : "") + ":KDFX963:\(hash.name):AESGCM"
                + (variableIV ? "-KDFIV" : "")
        )
    }

    private static let rsaHybridSchemes: [SecKeyAlgorithm: Hash] = Dictionary(
        uniqueKeysWithValues: Hash.allCases.map { (makeRSAHybrid($0), $0) }
    )

    private static let eciesSchemes: [SecKeyAlgorithm: ECIESScheme] = {
        var schemes: [SecKeyAlgorithm: ECIESScheme] = [:]
        for hash in Hash.allCases {
            for cofactor in [false, true] {
                schemes[makeECIES(cofactor: cofactor, hash, variableIV: false)] = ECIESScheme(hash: hash, variableIV: false)
                if hash != .sha1 {
                    schemes[makeECIES(cofactor: cofactor, hash, variableIV: true)] = ECIESScheme(hash: hash, variableIV: true)
                }
            }
        }
        return schemes
    }()

    public static let rsaEncryptionOAEPSHA1AESGCM = makeRSAHybrid(.sha1)
    public static let rsaEncryptionOAEPSHA224AESGCM = makeRSAHybrid(.sha224)
    public static let rsaEncryptionOAEPSHA256AESGCM = makeRSAHybrid(.sha256)
    public static let rsaEncryptionOAEPSHA384AESGCM = makeRSAHybrid(.sha384)
    public static let rsaEncryptionOAEPSHA512AESGCM = makeRSAHybrid(.sha512)

    public static let eciesEncryptionStandardX963SHA1AESGCM = makeECIES(cofactor: false, .sha1, variableIV: false)
    public static let eciesEncryptionStandardX963SHA224AESGCM = makeECIES(cofactor: false, .sha224, variableIV: false)
    public static let eciesEncryptionStandardX963SHA256AESGCM = makeECIES(cofactor: false, .sha256, variableIV: false)
    public static let eciesEncryptionStandardX963SHA384AESGCM = makeECIES(cofactor: false, .sha384, variableIV: false)
    public static let eciesEncryptionStandardX963SHA512AESGCM = makeECIES(cofactor: false, .sha512, variableIV: false)
    public static let eciesEncryptionCofactorX963SHA1AESGCM = makeECIES(cofactor: true, .sha1, variableIV: false)
    public static let eciesEncryptionCofactorX963SHA224AESGCM = makeECIES(cofactor: true, .sha224, variableIV: false)
    public static let eciesEncryptionCofactorX963SHA256AESGCM = makeECIES(cofactor: true, .sha256, variableIV: false)
    public static let eciesEncryptionCofactorX963SHA384AESGCM = makeECIES(cofactor: true, .sha384, variableIV: false)
    public static let eciesEncryptionCofactorX963SHA512AESGCM = makeECIES(cofactor: true, .sha512, variableIV: false)
    public static let eciesEncryptionStandardVariableIVX963SHA224AESGCM = makeECIES(cofactor: false, .sha224, variableIV: true)
    public static let eciesEncryptionStandardVariableIVX963SHA256AESGCM = makeECIES(cofactor: false, .sha256, variableIV: true)
    public static let eciesEncryptionStandardVariableIVX963SHA384AESGCM = makeECIES(cofactor: false, .sha384, variableIV: true)
    public static let eciesEncryptionStandardVariableIVX963SHA512AESGCM = makeECIES(cofactor: false, .sha512, variableIV: true)
    public static let eciesEncryptionCofactorVariableIVX963SHA224AESGCM = makeECIES(cofactor: true, .sha224, variableIV: true)
    public static let eciesEncryptionCofactorVariableIVX963SHA256AESGCM = makeECIES(cofactor: true, .sha256, variableIV: true)
    public static let eciesEncryptionCofactorVariableIVX963SHA384AESGCM = makeECIES(cofactor: true, .sha384, variableIV: true)
    public static let eciesEncryptionCofactorVariableIVX963SHA512AESGCM = makeECIES(cofactor: true, .sha512, variableIV: true)
}

private enum AESGCMLayout {
    static let tagByteCount = 16
    static let nonceByteCount = 16
    static let smallKeyByteCount = 16
    static let largeKeyByteCount = 32
    static let largestSmallECCurveBitCount = 256
    static let smallestLargeRSAKeyBitCount = 4096
    static let zeroNonce = Data(count: nonceByteCount)

    static func seal(_ plaintext: Data, key: SymmetricKey, nonce: Data, authenticating data: Data) throws -> Data {
        let sealed = try AES.GCM.seal(plaintext, using: key, nonce: AES.GCM.Nonce(data: nonce), authenticating: data)
        return sealed.ciphertext + sealed.tag
    }

    static func open(_ body: Data, key: SymmetricKey, nonce: Data, authenticating data: Data) throws -> Data {
        guard body.count >= tagByteCount else { throw CryptoKitError.incorrectParameterSize }
        let split = body.endIndex - tagByteCount
        let box = try AES.GCM.SealedBox(
            nonce: AES.GCM.Nonce(data: nonce), ciphertext: body[..<split], tag: body[split...]
        )
        return try AES.GCM.open(box, using: key, authenticating: data)
    }
}

private func oaepPadding(_ hash: SecKeyAlgorithm.Hash) -> _RSA.Encryption.Padding {
    switch hash {
    case .sha1: .PKCS1_OAEP
    case .sha224: .PKCS1_OAEP_SHA224
    case .sha256: .PKCS1_OAEP_SHA256
    case .sha384: .PKCS1_OAEP_SHA384
    case .sha512: .PKCS1_OAEP_SHA512
    }
}

func rsaHybridEncrypt(
    _ key: SecKey, _ hash: SecKeyAlgorithm.Hash, _ plaintext: Data,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> CFData? {
    guard case let .publicKey(publicKey) = key.material,
          let encryptionKey = try? _RSA.Encryption.PublicKey(unsafeDERRepresentation: publicKey.derRepresentation) else {
        report(errSecParam, to: error)
        return nil
    }
    let keyByteCount = publicKey.keySizeInBits >= AESGCMLayout.smallestLargeRSAKeyBitCount
        ? AESGCMLayout.largeKeyByteCount : AESGCMLayout.smallKeyByteCount
    let sessionKey = SymmetricKey(size: SymmetricKeySize(bitCount: keyByteCount * UInt8.bitWidth))
    guard let wrapped = try? encryptionKey.encrypt(sessionKey.withUnsafeBytes { Data($0) }, padding: oaepPadding(hash)),
          let body = try? AESGCMLayout.seal(
              plaintext, key: sessionKey, nonce: AESGCMLayout.zeroNonce, authenticating: publicKey.pkcs1DERRepresentation
          ) else {
        report(errSecParam, to: error)
        return nil
    }
    return wrapped + body
}

func rsaHybridDecrypt(
    _ key: SecKey, _ hash: SecKeyAlgorithm.Hash, _ ciphertext: Data,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> CFData? {
    guard case let .privateKey(privateKey) = key.material,
          let decryptionKey = try? _RSA.Encryption.PrivateKey(unsafeDERRepresentation: privateKey.derRepresentation) else {
        report(errSecParam, to: error)
        return nil
    }
    let modulusByteCount = privateKey.keySizeInBits / UInt8.bitWidth
    guard ciphertext.count >= modulusByteCount,
          let sessionKeyBytes = try? decryptionKey.decrypt(ciphertext.prefix(modulusByteCount), padding: oaepPadding(hash)),
          let plaintext = try? AESGCMLayout.open(
              Data(ciphertext.dropFirst(modulusByteCount)), key: SymmetricKey(data: sessionKeyBytes),
              nonce: AESGCMLayout.zeroNonce, authenticating: privateKey.publicKey.pkcs1DERRepresentation
          ) else {
        report(errSecParam, to: error)
        return nil
    }
    return plaintext
}

private func derivedKeyMaterial(
    _ secret: SharedSecret, _ hash: SecKeyAlgorithm.Hash, sharedInfo: Data, byteCount: Int
) -> Data {
    let derived: SymmetricKey
    switch hash {
    case .sha1: derived = secret.x963DerivedSymmetricKey(using: Insecure.SHA1.self, sharedInfo: sharedInfo, outputByteCount: byteCount)
    case .sha224: derived = secret.x963DerivedSymmetricKey(using: SHA224.self, sharedInfo: sharedInfo, outputByteCount: byteCount)
    case .sha256: derived = secret.x963DerivedSymmetricKey(using: SHA256.self, sharedInfo: sharedInfo, outputByteCount: byteCount)
    case .sha384: derived = secret.x963DerivedSymmetricKey(using: SHA384.self, sharedInfo: sharedInfo, outputByteCount: byteCount)
    case .sha512: derived = secret.x963DerivedSymmetricKey(using: SHA512.self, sharedInfo: sharedInfo, outputByteCount: byteCount)
    }
    return derived.withUnsafeBytes { Data($0) }
}

private func eciesKeyAndNonce(
    _ secret: SharedSecret, _ scheme: SecKeyAlgorithm.ECIESScheme, bitCount: Int, ephemeralPublicKey: Data
) -> (SymmetricKey, Data) {
    let keyByteCount = bitCount <= AESGCMLayout.largestSmallECCurveBitCount
        ? AESGCMLayout.smallKeyByteCount : AESGCMLayout.largeKeyByteCount
    let material = derivedKeyMaterial(
        secret, scheme.hash, sharedInfo: ephemeralPublicKey,
        byteCount: keyByteCount + (scheme.variableIV ? AESGCMLayout.nonceByteCount : 0)
    )
    let nonce = scheme.variableIV ? Data(material.dropFirst(keyByteCount)) : AESGCMLayout.zeroNonce
    return (SymmetricKey(data: material.prefix(keyByteCount)), nonce)
}

func eciesEncrypt(
    _ key: SecKey, _ scheme: SecKeyAlgorithm.ECIESScheme, _ plaintext: Data,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> CFData? {
    guard case let .ecPublicKey(publicKey) = key.material,
          let agreementKey = publicKey.keyAgreementKey,
          let ephemeral = ECPrivateKey(bitCount: publicKey.bitCount),
          let secret = try? ephemeral.sharedSecret(with: agreementKey) else {
        report(errSecParam, to: error)
        return nil
    }
    let ephemeralPublicKey = ephemeral.publicKey.x963Representation
    let (aesKey, nonce) = eciesKeyAndNonce(secret, scheme, bitCount: publicKey.bitCount, ephemeralPublicKey: ephemeralPublicKey)
    guard let body = try? AESGCMLayout.seal(plaintext, key: aesKey, nonce: nonce, authenticating: Data()) else {
        report(errSecParam, to: error)
        return nil
    }
    return ephemeralPublicKey + body
}

func eciesDecrypt(
    _ key: SecKey, _ scheme: SecKeyAlgorithm.ECIESScheme, _ ciphertext: Data,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> CFData? {
    guard case let .ecPrivateKey(privateKey) = key.material else {
        report(errSecParam, to: error)
        return nil
    }
    let publicKeyByteCount = privateKey.publicKey.x963Representation.count
    guard ciphertext.count >= publicKeyByteCount,
          let ephemeralPublicKey = ECPublicKey(x963Representation: Data(ciphertext.prefix(publicKeyByteCount))),
          ephemeralPublicKey.bitCount == privateKey.bitCount,
          let agreementKey = ephemeralPublicKey.keyAgreementKey,
          let secret = try? privateKey.sharedSecret(with: agreementKey) else {
        report(errSecParam, to: error)
        return nil
    }
    let (aesKey, nonce) = eciesKeyAndNonce(
        secret, scheme, bitCount: privateKey.bitCount, ephemeralPublicKey: ephemeralPublicKey.x963Representation
    )
    guard let plaintext = try? AESGCMLayout.open(
        Data(ciphertext.dropFirst(publicKeyByteCount)), key: aesKey, nonce: nonce, authenticating: Data()
    ) else {
        report(errSecParam, to: error)
        return nil
    }
    return plaintext
}
