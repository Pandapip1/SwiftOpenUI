import Crypto
import _CryptoExtras
import Foundation

enum ECPublicKey {
    case p192(_P192.PublicKey)
    case p256(P256.Signing.PublicKey)
    case p384(P384.Signing.PublicKey)
    case p521(P521.Signing.PublicKey)

    init?(x963Representation data: Data) {
        if let key = try? _P192.PublicKey(x963Representation: data) {
            self = .p192(key)
        } else if let key = try? P256.Signing.PublicKey(x963Representation: data) {
            self = .p256(key)
        } else if let key = try? P384.Signing.PublicKey(x963Representation: data) {
            self = .p384(key)
        } else if let key = try? P521.Signing.PublicKey(x963Representation: data) {
            self = .p521(key)
        } else {
            return nil
        }
    }

    var x963Representation: Data {
        switch self {
        case let .p192(key): key.x963Representation
        case let .p256(key): key.x963Representation
        case let .p384(key): key.x963Representation
        case let .p521(key): key.x963Representation
        }
    }

    func isValid<D: Digest>(_ signature: Data, format: ECSignatureFormat, for digest: D) -> Bool {
        switch self {
        case let .p192(key):
            let parsed: _P192.ECDSASignature?
            switch format {
            case .der: parsed = try? _P192.ECDSASignature(derRepresentation: signature)
            case .raw: parsed = try? _P192.ECDSASignature(rawRepresentation: signature)
            }
            return parsed.map { key.isValidSignature($0, for: digest) } ?? false
        case let .p256(key):
            let parsed: P256.Signing.ECDSASignature?
            switch format {
            case .der: parsed = try? P256.Signing.ECDSASignature(derRepresentation: signature)
            case .raw: parsed = try? P256.Signing.ECDSASignature(rawRepresentation: signature)
            }
            return parsed.map { key.isValidSignature($0, for: digest) } ?? false
        case let .p384(key):
            let parsed: P384.Signing.ECDSASignature?
            switch format {
            case .der: parsed = try? P384.Signing.ECDSASignature(derRepresentation: signature)
            case .raw: parsed = try? P384.Signing.ECDSASignature(rawRepresentation: signature)
            }
            return parsed.map { key.isValidSignature($0, for: digest) } ?? false
        case let .p521(key):
            let parsed: P521.Signing.ECDSASignature?
            switch format {
            case .der: parsed = try? P521.Signing.ECDSASignature(derRepresentation: signature)
            case .raw: parsed = try? P521.Signing.ECDSASignature(rawRepresentation: signature)
            }
            return parsed.map { key.isValidSignature($0, for: digest) } ?? false
        }
    }

    var bitCount: Int {
        switch self {
        case .p192: ECCurveSize.p192
        case .p256: ECCurveSize.p256
        case .p384: ECCurveSize.p384
        case .p521: ECCurveSize.p521
        }
    }

    var keyAgreementKey: ECKeyAgreementPublicKey? {
        switch self {
        case let .p192(key): .p192(key)
        case let .p256(key): (try? P256.KeyAgreement.PublicKey(x963Representation: key.x963Representation)).map(ECKeyAgreementPublicKey.p256)
        case let .p384(key): (try? P384.KeyAgreement.PublicKey(x963Representation: key.x963Representation)).map(ECKeyAgreementPublicKey.p384)
        case let .p521(key): (try? P521.KeyAgreement.PublicKey(x963Representation: key.x963Representation)).map(ECKeyAgreementPublicKey.p521)
        }
    }
}

enum ECKeyAgreementPublicKey {
    case p192(_P192.PublicKey)
    case p256(P256.KeyAgreement.PublicKey)
    case p384(P384.KeyAgreement.PublicKey)
    case p521(P521.KeyAgreement.PublicKey)
}

enum ECPrivateKey {
    case p192(_P192.PrivateKey)
    case p256(P256.Signing.PrivateKey)
    case p384(P384.Signing.PrivateKey)
    case p521(P521.Signing.PrivateKey)

    init?(x963Representation data: Data) {
        if let key = try? _P192.PrivateKey(x963Representation: data) {
            self = .p192(key)
        } else if let key = try? P256.Signing.PrivateKey(x963Representation: data) {
            self = .p256(key)
        } else if let key = try? P384.Signing.PrivateKey(x963Representation: data) {
            self = .p384(key)
        } else if let key = try? P521.Signing.PrivateKey(x963Representation: data) {
            self = .p521(key)
        } else {
            return nil
        }
    }

    init?(bitCount: Int) {
        switch bitCount {
        case ECCurveSize.p192: self = .p192(_P192.PrivateKey())
        case ECCurveSize.p256: self = .p256(P256.Signing.PrivateKey())
        case ECCurveSize.p384: self = .p384(P384.Signing.PrivateKey())
        case ECCurveSize.p521: self = .p521(P521.Signing.PrivateKey())
        default: return nil
        }
    }

    var x963Representation: Data {
        switch self {
        case let .p192(key): key.x963Representation
        case let .p256(key): key.x963Representation
        case let .p384(key): key.x963Representation
        case let .p521(key): key.x963Representation
        }
    }

    var bitCount: Int { publicKey.bitCount }

    var publicKey: ECPublicKey {
        switch self {
        case let .p192(key): .p192(key.publicKey)
        case let .p256(key): .p256(key.publicKey)
        case let .p384(key): .p384(key.publicKey)
        case let .p521(key): .p521(key.publicKey)
        }
    }

    func signature<D: Digest>(for digest: D, format: ECSignatureFormat) throws -> Data {
        switch self {
        case let .p192(key):
            let signature = try key.signature(for: digest)
            return format == .der ? signature.derRepresentation : signature.rawRepresentation
        case let .p256(key):
            let signature = try key.signature(for: digest)
            return format == .der ? signature.derRepresentation : signature.rawRepresentation
        case let .p384(key):
            let signature = try key.signature(for: digest)
            return format == .der ? signature.derRepresentation : signature.rawRepresentation
        case let .p521(key):
            let signature = try key.signature(for: digest)
            return format == .der ? signature.derRepresentation : signature.rawRepresentation
        }
    }

    func sharedSecret(with peer: ECKeyAgreementPublicKey) throws -> Data {
        switch (self, peer) {
        case let (.p192(key), .p192(peer)):
            return try key.sharedSecret(with: peer)
        case let (.p256(key), .p256(peer)):
            return try P256.KeyAgreement.PrivateKey(x963Representation: key.x963Representation)
                .sharedSecretFromKeyAgreement(with: peer).withUnsafeBytes { Data($0) }
        case let (.p384(key), .p384(peer)):
            return try P384.KeyAgreement.PrivateKey(x963Representation: key.x963Representation)
                .sharedSecretFromKeyAgreement(with: peer).withUnsafeBytes { Data($0) }
        case let (.p521(key), .p521(peer)):
            return try P521.KeyAgreement.PrivateKey(x963Representation: key.x963Representation)
                .sharedSecretFromKeyAgreement(with: peer).withUnsafeBytes { Data($0) }
        default:
            throw CryptoKitError.incorrectParameterSize
        }
    }
}

enum ECCurveSize {
    static let unspecified = 0
    static let defaultSize = 256
    static let p192 = 192
    static let p256 = 256
    static let p384 = 384
    static let p521 = 521
}

enum ECSignatureFormat {
    case der, raw
}

struct PrehashedDigest: Digest {
    let bytes: [UInt8]

    static var byteCount: Int { 0 }

    init(_ data: Data) {
        bytes = Array(data)
    }

    func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
        try bytes.withUnsafeBytes(body)
    }

    var description: String { "prehashed digest of \(bytes.count) bytes" }
}

public struct SecKeyKeyExchangeParameter: Hashable, Sendable {
    public let rawValue: CFString

    public init(rawValue: CFString) {
        self.rawValue = rawValue
    }

    public static let requestedSize = SecKeyKeyExchangeParameter(rawValue: "requestedSize")
    public static let sharedInfo = SecKeyKeyExchangeParameter(rawValue: "sharedInfo")
}

extension SecKeyAlgorithm {
    enum ECDSAScheme {
        case rfc4754(SecKeyAlgorithm.Input, SecKeyAlgorithm.Hash?)
        case x962(SecKeyAlgorithm.Input, SecKeyAlgorithm.Hash?)
    }

    enum KeyExchangeScheme {
        case standard
        case x963(SecKeyAlgorithm.Hash)
    }

    var ecdsaScheme: ECDSAScheme? { Self.ecdsaSchemes[self] }

    var keyExchangeScheme: KeyExchangeScheme? { Self.keyExchangeSchemes[self] }

    private static func makeECDSA(
        _ format: String, _ input: SecKeyAlgorithm.Input, _ hash: SecKeyAlgorithm.Hash?
    ) -> SecKeyAlgorithm {
        let kind = input == .message ? "message" : "digest"
        return SecKeyAlgorithm(rawValue: "algid:sign:ECDSA:\(kind)-\(format)" + (hash.map { ":\($0.name)" } ?? ""))
    }

    private static func makeKeyExchange(cofactor: Bool, _ hash: SecKeyAlgorithm.Hash?) -> SecKeyAlgorithm {
        SecKeyAlgorithm(
            rawValue: "algid:keyexchange:ECDH" + (cofactor ? "C" : "") + (hash.map { ":KDFX963:\($0.name)" } ?? "")
        )
    }

    private static let ecdsaSchemes: [SecKeyAlgorithm: ECDSAScheme] = {
        var schemes: [SecKeyAlgorithm: ECDSAScheme] = [
            ecdsaSignatureRFC4754: .rfc4754(.digest, nil),
            ecdsaSignatureDigestRFC4754: .rfc4754(.digest, nil),
            ecdsaSignatureDigestX962: .x962(.digest, nil),
        ]
        for hash in SecKeyAlgorithm.Hash.allCases {
            schemes[makeECDSA("X962", .digest, hash)] = .x962(.digest, hash)
            schemes[makeECDSA("X962", .message, hash)] = .x962(.message, hash)
            schemes[makeECDSA("RFC4754", .digest, hash)] = .rfc4754(.digest, hash)
            schemes[makeECDSA("RFC4754", .message, hash)] = .rfc4754(.message, hash)
        }
        return schemes
    }()

    private static let keyExchangeSchemes: [SecKeyAlgorithm: KeyExchangeScheme] = {
        var schemes: [SecKeyAlgorithm: KeyExchangeScheme] = [
            ecdhKeyExchangeStandard: .standard,
            ecdhKeyExchangeCofactor: .standard,
        ]
        for hash in SecKeyAlgorithm.Hash.allCases {
            schemes[makeKeyExchange(cofactor: false, hash)] = .x963(hash)
            schemes[makeKeyExchange(cofactor: true, hash)] = .x963(hash)
        }
        return schemes
    }()

    public static let ecdsaSignatureRFC4754 = SecKeyAlgorithm(rawValue: "algid:sign:ECDSA:RFC4754")
    public static let ecdsaSignatureDigestX962 = makeECDSA("X962", .digest, nil)
    public static let ecdsaSignatureDigestX962SHA1 = makeECDSA("X962", .digest, .sha1)
    public static let ecdsaSignatureDigestX962SHA224 = makeECDSA("X962", .digest, .sha224)
    public static let ecdsaSignatureDigestX962SHA256 = makeECDSA("X962", .digest, .sha256)
    public static let ecdsaSignatureDigestX962SHA384 = makeECDSA("X962", .digest, .sha384)
    public static let ecdsaSignatureDigestX962SHA512 = makeECDSA("X962", .digest, .sha512)
    public static let ecdsaSignatureMessageX962SHA1 = makeECDSA("X962", .message, .sha1)
    public static let ecdsaSignatureMessageX962SHA224 = makeECDSA("X962", .message, .sha224)
    public static let ecdsaSignatureMessageX962SHA256 = makeECDSA("X962", .message, .sha256)
    public static let ecdsaSignatureMessageX962SHA384 = makeECDSA("X962", .message, .sha384)
    public static let ecdsaSignatureMessageX962SHA512 = makeECDSA("X962", .message, .sha512)

    public static let ecdsaSignatureDigestRFC4754 = makeECDSA("RFC4754", .digest, nil)
    public static let ecdsaSignatureDigestRFC4754SHA1 = makeECDSA("RFC4754", .digest, .sha1)
    public static let ecdsaSignatureDigestRFC4754SHA224 = makeECDSA("RFC4754", .digest, .sha224)
    public static let ecdsaSignatureDigestRFC4754SHA256 = makeECDSA("RFC4754", .digest, .sha256)
    public static let ecdsaSignatureDigestRFC4754SHA384 = makeECDSA("RFC4754", .digest, .sha384)
    public static let ecdsaSignatureDigestRFC4754SHA512 = makeECDSA("RFC4754", .digest, .sha512)
    public static let ecdsaSignatureMessageRFC4754SHA1 = makeECDSA("RFC4754", .message, .sha1)
    public static let ecdsaSignatureMessageRFC4754SHA224 = makeECDSA("RFC4754", .message, .sha224)
    public static let ecdsaSignatureMessageRFC4754SHA256 = makeECDSA("RFC4754", .message, .sha256)
    public static let ecdsaSignatureMessageRFC4754SHA384 = makeECDSA("RFC4754", .message, .sha384)
    public static let ecdsaSignatureMessageRFC4754SHA512 = makeECDSA("RFC4754", .message, .sha512)

    public static let ecdhKeyExchangeStandard = SecKeyAlgorithm(rawValue: "algid:keyexchange:ECDH")
    public static let ecdhKeyExchangeCofactor = SecKeyAlgorithm(rawValue: "algid:keyexchange:ECDHC")
    public static let ecdhKeyExchangeStandardX963SHA1 = makeKeyExchange(cofactor: false, .sha1)
    public static let ecdhKeyExchangeStandardX963SHA224 = makeKeyExchange(cofactor: false, .sha224)
    public static let ecdhKeyExchangeStandardX963SHA256 = makeKeyExchange(cofactor: false, .sha256)
    public static let ecdhKeyExchangeStandardX963SHA384 = makeKeyExchange(cofactor: false, .sha384)
    public static let ecdhKeyExchangeStandardX963SHA512 = makeKeyExchange(cofactor: false, .sha512)
    public static let ecdhKeyExchangeCofactorX963SHA1 = makeKeyExchange(cofactor: true, .sha1)
    public static let ecdhKeyExchangeCofactorX963SHA224 = makeKeyExchange(cofactor: true, .sha224)
    public static let ecdhKeyExchangeCofactorX963SHA256 = makeKeyExchange(cofactor: true, .sha256)
    public static let ecdhKeyExchangeCofactorX963SHA384 = makeKeyExchange(cofactor: true, .sha384)
    public static let ecdhKeyExchangeCofactorX963SHA512 = makeKeyExchange(cofactor: true, .sha512)
}

func ecKey(
    _ keyData: CFData, _ attributes: CFDictionary, _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> SecKey? {
    let key: SecKey?
    switch attributes[kSecAttrKeyClass] as? String {
    case kSecAttrKeyClassPublic: key = ECPublicKey(x963Representation: keyData).map { SecKey(.ecPublicKey($0)) }
    case kSecAttrKeyClassPrivate: key = ECPrivateKey(x963Representation: keyData).map { SecKey(.ecPrivateKey($0)) }
    default: key = nil
    }
    if key == nil { report(errSecParam, to: error) }
    return key
}

func ecRandomKey(
    _ parameters: CFDictionary, _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> SecKey? {
    guard let requested = parameters[kSecAttrKeySizeInBits] as? Int,
          let key = ECPrivateKey(bitCount: requested == ECCurveSize.unspecified ? ECCurveSize.defaultSize : requested) else {
        report(errSecParam, to: error)
        return nil
    }
    return SecKey(.ecPrivateKey(key), creation: .generated)
}

private func digest(
    _ scheme: SecKeyAlgorithm.ECDSAScheme, _ data: Data
) -> PrehashedDigest {
    let input: SecKeyAlgorithm.Input
    let hash: SecKeyAlgorithm.Hash?
    switch scheme {
    case let .rfc4754(scheme, scheme2), let .x962(scheme, scheme2):
        input = scheme
        hash = scheme2
    }
    guard input == .message, let hash else { return PrehashedDigest(data) }
    switch hash {
    case .sha1: return PrehashedDigest(Data(Insecure.SHA1.hash(data: data)))
    case .sha224: return PrehashedDigest(Data(SHA224.hash(data: data)))
    case .sha256: return PrehashedDigest(Data(SHA256.hash(data: data)))
    case .sha384: return PrehashedDigest(Data(SHA384.hash(data: data)))
    case .sha512: return PrehashedDigest(Data(SHA512.hash(data: data)))
    }
}

private func format(_ scheme: SecKeyAlgorithm.ECDSAScheme) -> ECSignatureFormat {
    switch scheme {
    case .rfc4754: .raw
    case .x962: .der
    }
}

func ecCreateSignature(
    _ key: SecKey, _ scheme: SecKeyAlgorithm.ECDSAScheme, _ data: CFData,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> CFData? {
    guard case let .ecPrivateKey(privateKey) = key.material,
          let signature = try? privateKey.signature(for: digest(scheme, data), format: format(scheme)) else {
        report(errSecParam, to: error)
        return nil
    }
    return signature
}

func ecVerifySignature(
    _ key: SecKey, _ scheme: SecKeyAlgorithm.ECDSAScheme, _ data: CFData, _ signature: CFData,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> Bool {
    let verified: Bool
    switch key.material {
    case let .ecPublicKey(publicKey):
        verified = publicKey.isValid(signature, format: format(scheme), for: digest(scheme, data))
    case .ecPrivateKey, .publicKey, .privateKey:
        verified = false
    }
    if !verified { report(errSecVerifyFailed, to: error) }
    return verified
}

public func SecKeyCopyKeyExchangeResult(
    _ privateKey: SecKey, _ algorithm: SecKeyAlgorithm, _ publicKey: SecKey, _ parameters: CFDictionary,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> CFData? {
    guard let scheme = algorithm.keyExchangeScheme,
          case let .ecPrivateKey(own) = privateKey.material,
          let peerKey = publicKey.ecPublicKey,
          let peer = peerKey.keyAgreementKey else {
        report(errSecParam, to: error)
        return nil
    }
    guard own.bitCount == peerKey.bitCount, let secret = try? own.sharedSecret(with: peer) else {
        report(errSecDecode, to: error)
        return nil
    }
    switch scheme {
    case .standard:
        return secret
    case let .x963(hash):
        let requestedSize = parameters[SecKeyKeyExchangeParameter.requestedSize.rawValue] as? Int
        let sharedInfo = parameters[SecKeyKeyExchangeParameter.sharedInfo.rawValue] as? Data ?? Data()
        guard let requestedSize, requestedSize > 0 else {
            report(errSecParam, to: error)
            return nil
        }
        return x963DerivedKeyMaterial(secret, hash, sharedInfo: sharedInfo, byteCount: requestedSize)
    }
}

private extension SecKey {
    var ecPublicKey: ECPublicKey? {
        switch material {
        case let .ecPublicKey(key): key
        case let .ecPrivateKey(key): key.publicKey
        case .publicKey, .privateKey: nil
        }
    }
}

private enum X963KDF {
    static let counterByteCount = 4
}

private func x963Blocks<H: HashFunction>(_ hash: H.Type, _ secret: Data, _ sharedInfo: Data, _ byteCount: Int) -> Data {
    var output = Data()
    var counter: UInt32 = 1
    while output.count < byteCount {
        var hasher = H()
        hasher.update(data: secret)
        hasher.update(data: withUnsafeBytes(of: counter.bigEndian) { Data($0) })
        hasher.update(data: sharedInfo)
        output += Data(hasher.finalize())
        counter += 1
    }
    return output.prefix(byteCount)
}

func x963DerivedKeyMaterial(
    _ secret: Data, _ hash: SecKeyAlgorithm.Hash, sharedInfo: Data, byteCount: Int
) -> Data {
    switch hash {
    case .sha1: x963Blocks(Insecure.SHA1.self, secret, sharedInfo, byteCount)
    case .sha224: x963Blocks(SHA224.self, secret, sharedInfo, byteCount)
    case .sha256: x963Blocks(SHA256.self, secret, sharedInfo, byteCount)
    case .sha384: x963Blocks(SHA384.self, secret, sharedInfo, byteCount)
    case .sha512: x963Blocks(SHA512.self, secret, sharedInfo, byteCount)
    }
}
