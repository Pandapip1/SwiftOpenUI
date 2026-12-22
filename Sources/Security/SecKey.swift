import Foundation
import _CryptoExtras
import Crypto

// The RSA part of Security's SecKey API, in Apple's spelling, over swift-crypto.
// Apple's SecKeyCreateWithData accepts both PKCS#1 RSAPublicKey and X.509
// SubjectPublicKeyInfo encodings of a public key, as BoringSSL does.

public final class CFError: Error, @unchecked Sendable {
    public let domain: String
    public let code: Int

    init(domain: String, code: Int) {
        self.domain = domain
        self.code = code
    }
}

public let kCFErrorDomainOSStatus = "NSOSStatusErrorDomain"

public func CFErrorGetDomain(_ error: CFError) -> String { error.domain }
public func CFErrorGetCode(_ error: CFError) -> Int { error.code }

public let errSecVerifyFailed: OSStatus = -67808

public let kSecAttrKeyType = "type" as CFString
public let kSecAttrKeyTypeRSA = "42" as CFString
public let kSecAttrKeyTypeECSECPrimeRandom = "73" as CFString
public let kSecAttrKeyTypeEC = kSecAttrKeyTypeECSECPrimeRandom
public let kSecAttrKeyClass = "kcls" as CFString
public let kSecAttrKeyClassPublic = "0" as CFString
public let kSecAttrKeyClassPrivate = "1" as CFString
public let kSecAttrKeySizeInBits = "bsiz" as CFString

public struct SecKeyAlgorithm: Hashable, Sendable {
    public let rawValue: CFString

    public init(rawValue: CFString) {
        self.rawValue = rawValue
    }

    enum Hash: CaseIterable {
        case sha1, sha224, sha256, sha384, sha512

        var name: String {
            switch self {
            case .sha1: "SHA1"
            case .sha224: "SHA224"
            case .sha256: "SHA256"
            case .sha384: "SHA384"
            case .sha512: "SHA512"
            }
        }

        var digestByteCount: Int {
            switch self {
            case .sha1: Insecure.SHA1.Digest.byteCount
            case .sha224: SHA224Digest.byteCount
            case .sha256: SHA256.Digest.byteCount
            case .sha384: SHA384.Digest.byteCount
            case .sha512: SHA512.Digest.byteCount
            }
        }

        var algorithmIdentifier: [UInt8] {
            switch self {
            case .sha1: Self.sha1Identifier
            case .sha224: Self.sha224Identifier
            case .sha256: Self.sha256Identifier
            case .sha384: Self.sha384Identifier
            case .sha512: Self.sha512Identifier
            }
        }

        private static let sha1Identifier: [UInt8] = [0x30, 0x09, 0x06, 0x05, 0x2B, 0x0E, 0x03, 0x02, 0x1A, 0x05, 0x00]
        private static let sha224Identifier = sha2Identifier(lastArc: 0x04)
        private static let sha256Identifier = sha2Identifier(lastArc: 0x01)
        private static let sha384Identifier = sha2Identifier(lastArc: 0x02)
        private static let sha512Identifier = sha2Identifier(lastArc: 0x03)

        private static func sha2Identifier(lastArc: UInt8) -> [UInt8] {
            [0x30, 0x0D, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, lastArc, 0x05, 0x00]
        }

        private static let appleSHA224PSSNamedSaltByteCount = 24

        var namedSaltByteCount: Int {
            switch self {
            case .sha224: Self.appleSHA224PSSNamedSaltByteCount
            default: digestByteCount
            }
        }
    }

    fileprivate enum Padding {
        case pkcs1v15, pss
    }

    enum Input {
        case message, digest
    }

    fileprivate enum SignatureScheme {
        case hashed(Input, Padding, Hash)
        case pkcs1v15Digest
        case raw
    }

    fileprivate var signatureScheme: SignatureScheme? {
        Self.signatureSchemes[self]
    }

    fileprivate var encryptionScheme: EncryptionPadding? {
        Self.encryptionSchemes[self]
    }

    private static func make(_ input: Input, _ padding: Padding, _ hash: Hash) -> SecKeyAlgorithm {
        let kind = input == .message ? "message" : "digest"
        switch padding {
        case .pkcs1v15:
            return SecKeyAlgorithm(rawValue: "algid:sign:RSA:\(kind)-PKCS1v15:\(hash.name)")
        case .pss:
            return SecKeyAlgorithm(
                rawValue: "algid:sign:RSA:\(kind)-PSS:\(hash.name):\(hash.name):\(hash.namedSaltByteCount)"
            )
        }
    }

    private static let signatureSchemes: [SecKeyAlgorithm: SignatureScheme] = {
        var schemes: [SecKeyAlgorithm: SignatureScheme] = [
            rsaSignatureRaw: .raw,
            rsaSignatureDigestPKCS1v15Raw: .pkcs1v15Digest,
        ]
        for hash in Hash.allCases {
            for padding in [Padding.pkcs1v15, .pss] {
                for input in [Input.message, .digest] {
                    schemes[make(input, padding, hash)] = .hashed(input, padding, hash)
                }
            }
        }
        return schemes
    }()

    fileprivate enum EncryptionPadding: Equatable {
        case raw, pkcs1v15
        case oaep(Hash)
    }

    private static func makeEncryption(_ padding: EncryptionPadding) -> SecKeyAlgorithm {
        switch padding {
        case .raw: SecKeyAlgorithm(rawValue: "algid:encrypt:RSA:raw")
        case .pkcs1v15: SecKeyAlgorithm(rawValue: "algid:encrypt:RSA:PKCS1")
        case let .oaep(hash): SecKeyAlgorithm(rawValue: "algid:encrypt:RSA:OAEP:\(hash.name)")
        }
    }

    private static let encryptionSchemes: [SecKeyAlgorithm: EncryptionPadding] = {
        var schemes: [SecKeyAlgorithm: EncryptionPadding] = [
            rsaEncryptionRaw: .raw,
            rsaEncryptionPKCS1: .pkcs1v15,
        ]
        for hash in Hash.allCases {
            schemes[makeEncryption(.oaep(hash))] = .oaep(hash)
        }
        return schemes
    }()

    public static let rsaEncryptionRaw = makeEncryption(.raw)
    public static let rsaEncryptionPKCS1 = makeEncryption(.pkcs1v15)
    public static let rsaEncryptionOAEPSHA1 = makeEncryption(.oaep(.sha1))
    public static let rsaEncryptionOAEPSHA224 = makeEncryption(.oaep(.sha224))
    public static let rsaEncryptionOAEPSHA256 = makeEncryption(.oaep(.sha256))
    public static let rsaEncryptionOAEPSHA384 = makeEncryption(.oaep(.sha384))
    public static let rsaEncryptionOAEPSHA512 = makeEncryption(.oaep(.sha512))

    public static let rsaSignatureRaw = SecKeyAlgorithm(rawValue: "algid:sign:RSA:raw")
    public static let rsaSignatureDigestPKCS1v15Raw = SecKeyAlgorithm(rawValue: "algid:sign:RSA:digest-PKCS1v15")

    public static let rsaSignatureDigestPKCS1v15SHA1 = make(.digest, .pkcs1v15, .sha1)
    public static let rsaSignatureDigestPKCS1v15SHA224 = make(.digest, .pkcs1v15, .sha224)
    public static let rsaSignatureDigestPKCS1v15SHA256 = make(.digest, .pkcs1v15, .sha256)
    public static let rsaSignatureDigestPKCS1v15SHA384 = make(.digest, .pkcs1v15, .sha384)
    public static let rsaSignatureDigestPKCS1v15SHA512 = make(.digest, .pkcs1v15, .sha512)
    public static let rsaSignatureMessagePKCS1v15SHA1 = make(.message, .pkcs1v15, .sha1)
    public static let rsaSignatureMessagePKCS1v15SHA224 = make(.message, .pkcs1v15, .sha224)
    public static let rsaSignatureMessagePKCS1v15SHA256 = make(.message, .pkcs1v15, .sha256)
    public static let rsaSignatureMessagePKCS1v15SHA384 = make(.message, .pkcs1v15, .sha384)
    public static let rsaSignatureMessagePKCS1v15SHA512 = make(.message, .pkcs1v15, .sha512)
    public static let rsaSignatureDigestPSSSHA1 = make(.digest, .pss, .sha1)
    public static let rsaSignatureDigestPSSSHA224 = make(.digest, .pss, .sha224)
    public static let rsaSignatureDigestPSSSHA256 = make(.digest, .pss, .sha256)
    public static let rsaSignatureDigestPSSSHA384 = make(.digest, .pss, .sha384)
    public static let rsaSignatureDigestPSSSHA512 = make(.digest, .pss, .sha512)
    public static let rsaSignatureMessagePSSSHA1 = make(.message, .pss, .sha1)
    public static let rsaSignatureMessagePSSSHA224 = make(.message, .pss, .sha224)
    public static let rsaSignatureMessagePSSSHA256 = make(.message, .pss, .sha256)
    public static let rsaSignatureMessagePSSSHA384 = make(.message, .pss, .sha384)
    public static let rsaSignatureMessagePSSSHA512 = make(.message, .pss, .sha512)
}

public enum SecKeyOperationType: Int, Sendable {
    case encrypt = 0
    case decrypt = 1
    case sign = 2
    case verify = 3
    case keyExchange = 4
}

public final class SecKey: @unchecked Sendable {
    enum Material {
        case publicKey(_RSA.Signing.PublicKey)
        case privateKey(_RSA.Signing.PrivateKey)
        case ecPublicKey(ECPublicKey)
        case ecPrivateKey(ECPrivateKey)
    }

    enum Creation {
        case imported
        case generated
    }

    let material: Material
    let creation: Creation

    init(_ material: Material, creation: Creation = .imported) {
        self.material = material
        self.creation = creation
    }
}

func report(_ status: OSStatus, to error: UnsafeMutablePointer<Unmanaged<CFError>?>?) {
    error?.pointee = Unmanaged.passRetained(CFError(domain: kCFErrorDomainOSStatus, code: Int(status)))
}

private func scheme(
    _ algorithm: SecKeyAlgorithm, error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> SecKeyAlgorithm.SignatureScheme? {
    guard let scheme = algorithm.signatureScheme else {
        report(errSecUnimplemented, to: error)
        return nil
    }
    return scheme
}

private enum DER {
    static let sequenceTag: UInt8 = 0x30
    static let integerTag: UInt8 = 0x02
    private static let longFormFlag: UInt8 = 0x80
    private static let shortFormLengthMask: UInt8 = 0x7F

    struct Header {
        let tag: UInt8
        let contentRange: Range<Int>
    }

    static func header(of bytes: Data, at offset: Int) -> Header? {
        guard offset + 2 <= bytes.count else { return nil }
        let tag = bytes[bytes.startIndex + offset]
        let first = bytes[bytes.startIndex + offset + 1]
        var contentStart = offset + 2
        var length = Int(first & shortFormLengthMask)
        if first & longFormFlag != 0 {
            let lengthByteCount = length
            guard lengthByteCount > 0, lengthByteCount <= MemoryLayout<Int>.size - 1,
                  contentStart + lengthByteCount <= bytes.count else { return nil }
            length = 0
            for index in contentStart..<(contentStart + lengthByteCount) {
                length = length << UInt8.bitWidth | Int(bytes[bytes.startIndex + index])
            }
            contentStart += lengthByteCount
        }
        guard contentStart + length <= bytes.count else { return nil }
        return Header(tag: tag, contentRange: contentStart..<(contentStart + length))
    }

    /// The first element only: Security ignores whatever follows it.
    static func firstElement(of bytes: Data) -> Data? {
        guard let header = header(of: bytes, at: 0), header.tag == sequenceTag else { return nil }
        return bytes.prefix(header.contentRange.upperBound)
    }

    /// PKCS#1 RSAPrivateKey: SEQUENCE { INTEGER version, INTEGER modulus, ... },
    /// as opposed to PKCS#8, whose second element is a SEQUENCE.
    static func isPKCS1PrivateKey(_ element: Data) -> Bool {
        guard let outer = header(of: element, at: 0),
              let version = header(of: element, at: outer.contentRange.lowerBound),
              version.tag == integerTag,
              let modulus = header(of: element, at: version.contentRange.upperBound) else { return false }
        return modulus.tag == integerTag
    }
}

public func SecKeyCreateWithData(
    _ keyData: CFData, _ attributes: CFDictionary, _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> SecKey? {
    if (attributes[kSecAttrKeyType] as? String) == kSecAttrKeyTypeECSECPrimeRandom {
        return ecKey(keyData, attributes, error)
    }
    guard (attributes[kSecAttrKeyType] as? String) == kSecAttrKeyTypeRSA,
          let keyClass = attributes[kSecAttrKeyClass] as? String,
          let element = DER.firstElement(of: keyData) else {
        report(errSecParam, to: error)
        return nil
    }
    switch keyClass {
    case kSecAttrKeyClassPublic:
        guard let key = try? _RSA.Signing.PublicKey(unsafeDERRepresentation: element) else { break }
        return SecKey(.publicKey(key))
    case kSecAttrKeyClassPrivate:
        guard DER.isPKCS1PrivateKey(element),
              let key = try? _RSA.Signing.PrivateKey(unsafeDERRepresentation: element) else { break }
        return SecKey(.privateKey(key))
    default:
        break
    }
    report(errSecParam, to: error)
    return nil
}

public func SecKeyCreateRandomKey(
    _ parameters: CFDictionary, _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> SecKey? {
    if (parameters[kSecAttrKeyType] as? String) == kSecAttrKeyTypeECSECPrimeRandom {
        return ecRandomKey(parameters, error)
    }
    guard (parameters[kSecAttrKeyType] as? String) == kSecAttrKeyTypeRSA,
          let bits = parameters[kSecAttrKeySizeInBits] as? Int,
          bits > 0, bits % UInt8.bitWidth == 0,
          let key = try? _RSA.Signing.PrivateKey(unsafeKeySize: .init(bitCount: bits)) else {
        report(errSecParam, to: error)
        return nil
    }
    return SecKey(.privateKey(key))
}

public func SecKeyCopyPublicKey(_ key0: SecKey) -> SecKey? {
    switch key0.material {
    case let .publicKey(key): SecKey(.publicKey(key), creation: key0.creation)
    case let .privateKey(key): SecKey(.publicKey(key.publicKey), creation: key0.creation)
    case let .ecPublicKey(key): SecKey(.ecPublicKey(key), creation: key0.creation)
    case let .ecPrivateKey(key): SecKey(.ecPublicKey(key.publicKey), creation: key0.creation)
    }
}

public func SecKeyCopyExternalRepresentation(
    _ key: SecKey, _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> CFData? {
    switch key.material {
    case let .publicKey(key): key.pkcs1DERRepresentation
    case let .privateKey(key): key.derRepresentation
    case let .ecPublicKey(key): key.x963Representation
    case let .ecPrivateKey(key): key.x963Representation
    }
}

public func SecKeyIsAlgorithmSupported(_ key: SecKey, _ operation: SecKeyOperationType, _ algorithm: SecKeyAlgorithm) -> Bool {
    switch (operation, key.material) {
    case (.sign, .privateKey), (.verify, .publicKey), (.verify, .privateKey):
        return algorithm.signatureScheme != nil
    case (.encrypt, .publicKey), (.decrypt, .privateKey), (.decrypt, .publicKey):
        return algorithm.encryptionScheme != nil || algorithm.rsaHybridHash != nil
    case (.encrypt, .ecPublicKey), (.decrypt, .ecPrivateKey):
        return algorithm.eciesScheme != nil
    case (.sign, .ecPrivateKey), (.verify, .ecPublicKey), (.verify, .ecPrivateKey):
        return algorithm.ecdsaScheme != nil
    case (.keyExchange, .ecPrivateKey):
        return algorithm.keyExchangeScheme != nil
    default:
        return false
    }
}

private func rsaPadding(_ padding: SecKeyAlgorithm.Padding) -> _RSA.Signing.Padding {
    switch padding {
    case .pkcs1v15: .insecurePKCS1v1_5
    case .pss: .PSS
    }
}

private enum Operation {
    static let pkcs1v15BlockPrefix: [UInt8] = [0x00, 0x01]
    static let pkcs1v15BlockFill: UInt8 = 0xFF
    static let pkcs1v15BlockSeparator: UInt8 = 0x00
    static let pkcs1v15MinimumFillByteCount = 8
    static let pkcs1v15BlockOverhead = pkcs1v15BlockPrefix.count + 1 + pkcs1v15MinimumFillByteCount

    static func hashed<H: HashFunction>(
        _ hash: H.Type, _ input: SecKeyAlgorithm.Input, _ data: Data, _ padding: _RSA.Signing.Padding,
        key: _RSA.Signing.PrivateKey
    ) throws -> _RSA.Signing.RSASignature {
        switch input {
        case .message: try key.signature(for: H.hash(data: data), padding: padding)
        case .digest: try key.signature(forPrehashedDigest: data, using: H.self, padding: padding)
        }
    }

    static func isValid<H: HashFunction>(
        _ hash: H.Type, _ input: SecKeyAlgorithm.Input, _ data: Data, _ padding: _RSA.Signing.Padding,
        signature: _RSA.Signing.RSASignature, key: _RSA.Signing.PublicKey
    ) -> Bool {
        switch input {
        case .message: key.isValidSignature(signature, for: H.hash(data: data), padding: padding)
        case .digest: key.isValidSignature(signature, forPrehashedDigest: data, using: H.self, padding: padding)
        }
    }

    static func sign(
        _ scheme: SecKeyAlgorithm.SignatureScheme, _ data: Data, key: _RSA.Signing.PrivateKey
    ) throws -> _RSA.Signing.RSASignature {
        let modulusByteCount = key.keySizeInBits / UInt8.bitWidth
        switch scheme {
        case let .hashed(.digest, .pkcs1v15, hash):
            return try key.signature(forUnsafeUncheckedPKCS1v1_5Payload: digestInfo(hash, data))
        case let .hashed(.digest, .pss, hash) where !data.isEmpty && data.count < hash.digestByteCount:
            return try hash.shortDigestPSSSignature(data, key: key)
        case let .hashed(input, padding, hash):
            let padding = rsaPadding(padding)
            switch hash {
            case .sha1: return try Self.hashed(Insecure.SHA1.self, input, data, padding, key: key)
            case .sha224: return try Self.hashed(SHA224.self, input, data, padding, key: key)
            case .sha256: return try Self.hashed(SHA256.self, input, data, padding, key: key)
            case .sha384: return try Self.hashed(SHA384.self, input, data, padding, key: key)
            case .sha512: return try Self.hashed(SHA512.self, input, data, padding, key: key)
            }
        case .pkcs1v15Digest:
            return try key.signature(forUnsafeUncheckedUnpaddedBlock: pkcs1v15Block(data, modulusByteCount: modulusByteCount))
        case .raw:
            return try key.signature(forUnsafeUncheckedUnpaddedBlock: leftPadded(data, to: modulusByteCount))
        }
    }

    static func isValid(
        _ scheme: SecKeyAlgorithm.SignatureScheme, _ data: Data, signature: _RSA.Signing.RSASignature,
        key: _RSA.Signing.PublicKey
    ) -> Bool {
        let modulusByteCount = key.keySizeInBits / UInt8.bitWidth
        switch scheme {
        case let .hashed(.digest, .pkcs1v15, hash):
            return key.isValidSignature(signature, forUnsafeUncheckedPKCS1v1_5Payload: digestInfo(hash, data))
        case let .hashed(input, padding, hash):
            let padding = rsaPadding(padding)
            switch hash {
            case .sha1: return Self.isValid(Insecure.SHA1.self, input, data, padding, signature: signature, key: key)
            case .sha224: return Self.isValid(SHA224.self, input, data, padding, signature: signature, key: key)
            case .sha256: return Self.isValid(SHA256.self, input, data, padding, signature: signature, key: key)
            case .sha384: return Self.isValid(SHA384.self, input, data, padding, signature: signature, key: key)
            case .sha512: return Self.isValid(SHA512.self, input, data, padding, signature: signature, key: key)
            }
        case .pkcs1v15Digest:
            return key.isValidSignature(signature, forUnsafeUncheckedPKCS1v1_5Payload: data)
        case .raw:
            return data.first.map { $0 != 0 } ?? false
                && key.isValidSignature(signature, forUnsafeUncheckedUnpaddedBlock: leftPadded(data, to: modulusByteCount))
        }
    }

    static let sequenceTag: UInt8 = 0x30
    static let octetStringTag: UInt8 = 0x04
    static let shortFormLengthLimit = 128
    static let longFormFlag: UInt8 = 0x80

    static func derLength(_ count: Int) -> [UInt8] {
        guard count >= shortFormLengthLimit else { return [UInt8(count)] }
        var bytes: [UInt8] = []
        var rest = count
        while rest > 0 {
            bytes.insert(UInt8(truncatingIfNeeded: rest), at: 0)
            rest >>= UInt8.bitWidth
        }
        return [longFormFlag | UInt8(bytes.count)] + bytes
    }

    static func derElement(_ tag: UInt8, _ content: [UInt8]) -> [UInt8] {
        [tag] + derLength(content.count) + content
    }

    static func digestInfo(_ hash: SecKeyAlgorithm.Hash, _ digest: Data) -> [UInt8] {
        derElement(sequenceTag, hash.algorithmIdentifier + derElement(octetStringTag, Array(digest)))
    }

    static func leftPadded(_ data: Data, to byteCount: Int) -> Data {
        Data(repeating: 0, count: max(byteCount - data.count, 0)) + data
    }

    static func pkcs1v15Block(_ payload: Data, modulusByteCount: Int) throws -> Data {
        guard !payload.isEmpty, payload.count + pkcs1v15BlockOverhead <= modulusByteCount else {
            throw CryptoKitError.incorrectParameterSize
        }
        let fillByteCount = modulusByteCount - pkcs1v15BlockPrefix.count - 1 - payload.count
        return Data(pkcs1v15BlockPrefix) + Data(repeating: pkcs1v15BlockFill, count: fillByteCount)
            + Data([pkcs1v15BlockSeparator]) + payload
    }
}

public func SecKeyCreateSignature(
    _ key: SecKey, _ algorithm: SecKeyAlgorithm, _ dataToSign: CFData,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> CFData? {
    if let ecdsa = algorithm.ecdsaScheme { return ecCreateSignature(key, ecdsa, dataToSign, error) }
    guard let scheme = scheme(algorithm, error: error) else { return nil }
    guard case let .privateKey(privateKey) = key.material,
          let signature = try? Operation.sign(scheme, dataToSign, key: privateKey) else {
        report(errSecParam, to: error)
        return nil
    }
    return signature.rawRepresentation
}

public func SecKeyVerifySignature(
    _ key: SecKey, _ algorithm: SecKeyAlgorithm, _ signedData: CFData, _ signature: CFData,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> Bool {
    if let ecdsa = algorithm.ecdsaScheme { return ecVerifySignature(key, ecdsa, signedData, signature, error) }
    guard let scheme = scheme(algorithm, error: error) else { return false }
    let verified: Bool
    switch key.material {
    case .privateKey, .ecPublicKey, .ecPrivateKey:
        verified = false
    case let .publicKey(publicKey):
        verified = Operation.isValid(
            scheme, signedData, signature: _RSA.Signing.RSASignature(rawRepresentation: signature), key: publicKey
        )
    }
    if !verified { report(errSecVerifyFailed, to: error) }
    return verified
}

private func rsaEncryptionPadding(_ padding: SecKeyAlgorithm.EncryptionPadding) -> _RSA.Encryption.Padding {
    switch padding {
    case .raw: ._WEAK_AND_INSECURE_NO_PADDING
    case .pkcs1v15: ._WEAK_AND_INSECURE_PKCS_V1_5_IMPLICIT_REJECTION
    case let .oaep(hash):
        switch hash {
        case .sha1: .PKCS1_OAEP
        case .sha224: .PKCS1_OAEP_SHA224
        case .sha256: .PKCS1_OAEP_SHA256
        case .sha384: .PKCS1_OAEP_SHA384
        case .sha512: .PKCS1_OAEP_SHA512
        }
    }
}

public func SecKeyCreateEncryptedData(
    _ key: SecKey, _ algorithm: SecKeyAlgorithm, _ plaintext: CFData,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> CFData? {
    if let hash = algorithm.rsaHybridHash { return rsaHybridEncrypt(key, hash, plaintext, error) }
    if let scheme = algorithm.eciesScheme { return eciesEncrypt(key, scheme, plaintext, error) }
    guard let padding = algorithm.encryptionScheme, case let .publicKey(publicKey) = key.material,
          let encryptionKey = try? _RSA.Encryption.PublicKey(unsafeDERRepresentation: publicKey.derRepresentation),
          let ciphertext = try? encryptionKey.encrypt(
              padding == .raw ? Operation.leftPadded(plaintext, to: publicKey.keySizeInBits / UInt8.bitWidth) : plaintext,
              padding: rsaEncryptionPadding(padding)
          ) else {
        report(errSecParam, to: error)
        return nil
    }
    return ciphertext
}

public func SecKeyCreateDecryptedData(
    _ key: SecKey, _ algorithm: SecKeyAlgorithm, _ ciphertext: CFData,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> CFData? {
    if let hash = algorithm.rsaHybridHash { return rsaHybridDecrypt(key, hash, ciphertext, error) }
    if let scheme = algorithm.eciesScheme { return eciesDecrypt(key, scheme, ciphertext, error) }
    guard let padding = algorithm.encryptionScheme, case let .privateKey(privateKey) = key.material,
          let decryptionKey = try? _RSA.Encryption.PrivateKey(unsafeDERRepresentation: privateKey.derRepresentation),
          let plaintext = try? decryptionKey.decrypt(ciphertext, padding: rsaEncryptionPadding(padding)) else {
        report(errSecParam, to: error)
        return nil
    }
    return plaintext
}
