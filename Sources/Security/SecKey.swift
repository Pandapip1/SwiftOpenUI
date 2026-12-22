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
public let kSecAttrKeyClass = "kcls" as CFString
public let kSecAttrKeyClassPublic = "0" as CFString
public let kSecAttrKeyClassPrivate = "1" as CFString
public let kSecAttrKeySizeInBits = "bsiz" as CFString

public struct SecKeyAlgorithm: Hashable, Sendable {
    public let rawValue: CFString

    public init(rawValue: CFString) {
        self.rawValue = rawValue
    }

    fileprivate enum Hash: CaseIterable {
        case sha1, sha256, sha384, sha512

        var name: String {
            switch self {
            case .sha1: "SHA1"
            case .sha256: "SHA256"
            case .sha384: "SHA384"
            case .sha512: "SHA512"
            }
        }

        var digestByteCount: Int {
            switch self {
            case .sha1: Insecure.SHA1.byteCount
            case .sha256: SHA256.byteCount
            case .sha384: SHA384.byteCount
            case .sha512: SHA512.byteCount
            }
        }
    }

    fileprivate enum Padding {
        case pkcs1v15, pss
    }

    fileprivate struct Scheme {
        let padding: Padding
        let hash: Hash
    }

    fileprivate var scheme: Scheme? {
        Self.schemes[self]
    }

    private static func make(_ padding: Padding, _ hash: Hash) -> SecKeyAlgorithm {
        switch padding {
        case .pkcs1v15:
            SecKeyAlgorithm(rawValue: "algid:sign:RSA:message-PKCS1v15:\(hash.name)")
        case .pss:
            SecKeyAlgorithm(rawValue: "algid:sign:RSA:message-PSS:\(hash.name):\(hash.name):\(hash.digestByteCount)")
        }
    }

    private static let schemes: [SecKeyAlgorithm: Scheme] = {
        var schemes: [SecKeyAlgorithm: Scheme] = [:]
        for hash in Hash.allCases {
            schemes[make(.pkcs1v15, hash)] = Scheme(padding: .pkcs1v15, hash: hash)
            schemes[make(.pss, hash)] = Scheme(padding: .pss, hash: hash)
        }
        return schemes
    }()

    public static let rsaSignatureMessagePKCS1v15SHA1 = make(.pkcs1v15, .sha1)
    public static let rsaSignatureMessagePKCS1v15SHA256 = make(.pkcs1v15, .sha256)
    public static let rsaSignatureMessagePKCS1v15SHA384 = make(.pkcs1v15, .sha384)
    public static let rsaSignatureMessagePKCS1v15SHA512 = make(.pkcs1v15, .sha512)
    public static let rsaSignatureMessagePSSSHA1 = make(.pss, .sha1)
    public static let rsaSignatureMessagePSSSHA256 = make(.pss, .sha256)
    public static let rsaSignatureMessagePSSSHA384 = make(.pss, .sha384)
    public static let rsaSignatureMessagePSSSHA512 = make(.pss, .sha512)
}

public enum SecKeyOperationType: Int, Sendable {
    case encrypt = 0
    case decrypt = 1
    case sign = 2
    case verify = 3
    case keyExchange = 4
}

public final class SecKey: @unchecked Sendable {
    fileprivate enum Material {
        case publicKey(_RSA.Signing.PublicKey)
        case privateKey(_RSA.Signing.PrivateKey)
    }

    fileprivate let material: Material

    fileprivate init(_ material: Material) {
        self.material = material
    }

    fileprivate var publicKey: _RSA.Signing.PublicKey {
        switch material {
        case let .publicKey(key): key
        case let .privateKey(key): key.publicKey
        }
    }
}

private func report(_ status: OSStatus, to error: UnsafeMutablePointer<Unmanaged<CFError>?>?) {
    error?.pointee = Unmanaged.passRetained(CFError(domain: kCFErrorDomainOSStatus, code: Int(status)))
}

private func scheme(
    _ algorithm: SecKeyAlgorithm, error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> SecKeyAlgorithm.Scheme? {
    guard let scheme = algorithm.scheme else {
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
    guard (parameters[kSecAttrKeyType] as? String) == kSecAttrKeyTypeRSA,
          let bits = parameters[kSecAttrKeySizeInBits] as? Int,
          bits > 0, bits % UInt8.bitWidth == 0,
          let key = try? _RSA.Signing.PrivateKey(unsafeKeySize: .init(bitCount: bits)) else {
        report(errSecParam, to: error)
        return nil
    }
    return SecKey(.privateKey(key))
}

public func SecKeyCopyPublicKey(_ key: SecKey) -> SecKey? {
    SecKey(.publicKey(key.publicKey))
}

public func SecKeyCopyExternalRepresentation(
    _ key: SecKey, _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> CFData? {
    switch key.material {
    case let .publicKey(key): key.pkcs1DERRepresentation
    case let .privateKey(key): key.derRepresentation
    }
}

public func SecKeyIsAlgorithmSupported(_ key: SecKey, _ operation: SecKeyOperationType, _ algorithm: SecKeyAlgorithm) -> Bool {
    guard algorithm.scheme != nil else { return false }
    switch (operation, key.material) {
    case (.sign, .privateKey), (.verify, .publicKey), (.verify, .privateKey): return true
    default: return false
    }
}

private func rsaPadding(_ padding: SecKeyAlgorithm.Padding) -> _RSA.Signing.Padding {
    switch padding {
    case .pkcs1v15: .insecurePKCS1v1_5
    case .pss: .PSS
    }
}

public func SecKeyCreateSignature(
    _ key: SecKey, _ algorithm: SecKeyAlgorithm, _ dataToSign: CFData,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> CFData? {
    guard let scheme = scheme(algorithm, error: error) else { return nil }
    guard case let .privateKey(privateKey) = key.material else {
        report(errSecParam, to: error)
        return nil
    }
    let padding = rsaPadding(scheme.padding)
    let signature: _RSA.Signing.RSASignature?
    switch scheme.hash {
    case .sha1: signature = try? privateKey.signature(for: Insecure.SHA1.hash(data: dataToSign), padding: padding)
    case .sha256: signature = try? privateKey.signature(for: SHA256.hash(data: dataToSign), padding: padding)
    case .sha384: signature = try? privateKey.signature(for: SHA384.hash(data: dataToSign), padding: padding)
    case .sha512: signature = try? privateKey.signature(for: SHA512.hash(data: dataToSign), padding: padding)
    }
    guard let signature else {
        report(errSecParam, to: error)
        return nil
    }
    return signature.rawRepresentation
}

public func SecKeyVerifySignature(
    _ key: SecKey, _ algorithm: SecKeyAlgorithm, _ signedData: CFData, _ signature: CFData,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> Bool {
    guard let scheme = scheme(algorithm, error: error) else { return false }
    let signature = _RSA.Signing.RSASignature(rawRepresentation: signature)
    let padding = rsaPadding(scheme.padding)
    let verified: Bool
    switch key.material {
    case .privateKey:
        verified = false
    case let .publicKey(publicKey):
        switch scheme.hash {
        case .sha1: verified = publicKey.isValidSignature(signature, for: Insecure.SHA1.hash(data: signedData), padding: padding)
        case .sha256: verified = publicKey.isValidSignature(signature, for: SHA256.hash(data: signedData), padding: padding)
        case .sha384: verified = publicKey.isValidSignature(signature, for: SHA384.hash(data: signedData), padding: padding)
        case .sha512: verified = publicKey.isValidSignature(signature, for: SHA512.hash(data: signedData), padding: padding)
        }
    }
    if !verified { report(errSecVerifyFailed, to: error) }
    return verified
}
