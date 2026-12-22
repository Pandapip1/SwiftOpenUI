import Crypto
import _CryptoExtras
import Foundation

extension SecKeyAlgorithm {
    var rsaHybridHash: Hash? { Self.rsaHybridSchemes[self] }

    private static func makeRSAHybrid(_ hash: Hash) -> SecKeyAlgorithm {
        SecKeyAlgorithm(rawValue: "algid:encrypt:RSA:OAEP:\(hash.name):AESGCM")
    }

    private static let rsaHybridSchemes: [SecKeyAlgorithm: Hash] = Dictionary(
        uniqueKeysWithValues: Hash.allCases.map { (makeRSAHybrid($0), $0) }
    )

    public static let rsaEncryptionOAEPSHA1AESGCM = makeRSAHybrid(.sha1)
    public static let rsaEncryptionOAEPSHA224AESGCM = makeRSAHybrid(.sha224)
    public static let rsaEncryptionOAEPSHA256AESGCM = makeRSAHybrid(.sha256)
    public static let rsaEncryptionOAEPSHA384AESGCM = makeRSAHybrid(.sha384)
    public static let rsaEncryptionOAEPSHA512AESGCM = makeRSAHybrid(.sha512)
}

private enum AESGCMLayout {
    static let tagByteCount = 16
    static let nonceByteCount = 16
    static let smallKeyByteCount = 16
    static let largeKeyByteCount = 32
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
