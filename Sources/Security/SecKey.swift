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

    public static let rsaSignatureMessagePKCS1v15SHA512 = SecKeyAlgorithm(
        rawValue: "algid:sign:RSA:message-PKCS1v15:SHA512"
    )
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

private func algorithmIsSupported(
    _ algorithm: SecKeyAlgorithm, error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> Bool {
    guard algorithm == .rsaSignatureMessagePKCS1v15SHA512 else {
        report(errSecUnimplemented, to: error)
        return false
    }
    return true
}

public func SecKeyCreateWithData(
    _ keyData: CFData, _ attributes: CFDictionary, _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> SecKey? {
    guard (attributes[kSecAttrKeyType] as? String) == kSecAttrKeyTypeRSA,
          let keyClass = attributes[kSecAttrKeyClass] as? String else {
        report(errSecParam, to: error)
        return nil
    }
    switch keyClass {
    case kSecAttrKeyClassPublic:
        guard let key = try? _RSA.Signing.PublicKey(unsafeDERRepresentation: keyData) else { break }
        return SecKey(.publicKey(key))
    case kSecAttrKeyClassPrivate:
        guard let key = try? _RSA.Signing.PrivateKey(unsafeDERRepresentation: keyData) else { break }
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

public func SecKeyCreateSignature(
    _ key: SecKey, _ algorithm: SecKeyAlgorithm, _ dataToSign: CFData,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> CFData? {
    guard algorithmIsSupported(algorithm, error: error) else { return nil }
    guard case let .privateKey(privateKey) = key.material,
          let signature = try? privateKey.signature(for: SHA512.hash(data: dataToSign), padding: .insecurePKCS1v1_5) else {
        report(errSecParam, to: error)
        return nil
    }
    return signature.rawRepresentation
}

public func SecKeyVerifySignature(
    _ key: SecKey, _ algorithm: SecKeyAlgorithm, _ signedData: CFData, _ signature: CFData,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> Bool {
    guard algorithmIsSupported(algorithm, error: error) else { return false }
    let verified = key.publicKey.isValidSignature(
        _RSA.Signing.RSASignature(rawRepresentation: signature),
        for: SHA512.hash(data: signedData), padding: .insecurePKCS1v1_5
    )
    if !verified { report(errSecVerifyFailed, to: error) }
    return verified
}
