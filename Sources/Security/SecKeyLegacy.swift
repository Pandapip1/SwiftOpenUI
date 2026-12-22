import Foundation

public let errSSLCrypto: OSStatus = -9809

public struct SecPadding: OptionSet, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let PKCS1 = SecPadding(rawValue: 1)
    public static let OAEP = SecPadding(rawValue: 2)
    public static let sigRaw = SecPadding(rawValue: 0x4000)
    public static let PKCS1MD2 = SecPadding(rawValue: 0x8000)
    public static let PKCS1MD5 = SecPadding(rawValue: 0x8001)
    public static let PKCS1SHA1 = SecPadding(rawValue: 0x8002)
    public static let PKCS1SHA224 = SecPadding(rawValue: 0x8003)
    public static let PKCS1SHA256 = SecPadding(rawValue: 0x8004)
    public static let PKCS1SHA384 = SecPadding(rawValue: 0x8005)
    public static let PKCS1SHA512 = SecPadding(rawValue: 0x8006)
}

private func signatureAlgorithm(_ padding: SecPadding, for key: SecKey) -> SecKeyAlgorithm? {
    switch key.material {
    case .publicKey, .privateKey:
        switch padding {
        case []: .rsaSignatureRaw
        case .PKCS1: .rsaSignatureDigestPKCS1v15Raw
        case .PKCS1SHA1: .rsaSignatureDigestPKCS1v15SHA1
        case .PKCS1SHA224: .rsaSignatureDigestPKCS1v15SHA224
        case .PKCS1SHA256: .rsaSignatureDigestPKCS1v15SHA256
        case .PKCS1SHA384: .rsaSignatureDigestPKCS1v15SHA384
        case .PKCS1SHA512: .rsaSignatureDigestPKCS1v15SHA512
        default: nil
        }
    case .ecPublicKey, .ecPrivateKey:
        switch padding {
        case .sigRaw: .ecdsaSignatureRFC4754
        case [], .PKCS1, .PKCS1SHA1, .PKCS1SHA224, .PKCS1SHA256, .PKCS1SHA384, .PKCS1SHA512: .ecdsaSignatureDigestX962
        default: nil
        }
    }
}

private func encryptionAlgorithm(_ padding: SecPadding) -> SecKeyAlgorithm? {
    switch padding {
    case []: .rsaEncryptionRaw
    case .PKCS1: .rsaEncryptionPKCS1
    case .OAEP: .rsaEncryptionOAEPSHA1
    default: nil
    }
}

private func copy(_ result: Data, to buffer: UnsafeMutablePointer<UInt8>, length: UnsafeMutablePointer<Int>) -> OSStatus {
    guard result.count <= length.pointee else { return errSecParam }
    result.copyBytes(to: buffer, count: result.count)
    length.pointee = result.count
    return errSecSuccess
}

public func SecKeyRawSign(
    _ key: SecKey, _ padding: SecPadding, _ dataToSign: UnsafePointer<UInt8>, _ dataToSignLen: Int,
    _ sig: UnsafeMutablePointer<UInt8>, _ sigLen: UnsafeMutablePointer<Int>
) -> OSStatus {
    guard let algorithm = signatureAlgorithm(padding, for: key),
          let signature = SecKeyCreateSignature(key, algorithm, Data(bytes: dataToSign, count: dataToSignLen), nil) else {
        return errSecParam
    }
    return copy(signature, to: sig, length: sigLen)
}

public func SecKeyRawVerify(
    _ key: SecKey, _ padding: SecPadding, _ signedData: UnsafePointer<UInt8>, _ signedDataLen: Int,
    _ sig: UnsafePointer<UInt8>, _ sigLen: Int
) -> OSStatus {
    guard let algorithm = signatureAlgorithm(padding, for: key) else { return errSecParam }
    let verified = SecKeyVerifySignature(
        key, algorithm, Data(bytes: signedData, count: signedDataLen), Data(bytes: sig, count: sigLen), nil
    )
    return verified ? errSecSuccess : errSSLCrypto
}

public func SecKeyEncrypt(
    _ key: SecKey, _ padding: SecPadding, _ plainText: UnsafePointer<UInt8>, _ plainTextLen: Int,
    _ cipherText: UnsafeMutablePointer<UInt8>, _ cipherTextLen: UnsafeMutablePointer<Int>
) -> OSStatus {
    guard let algorithm = encryptionAlgorithm(padding),
          let ciphertext = SecKeyCreateEncryptedData(key, algorithm, Data(bytes: plainText, count: plainTextLen), nil) else {
        return errSecParam
    }
    return copy(ciphertext, to: cipherText, length: cipherTextLen)
}

public func SecKeyDecrypt(
    _ key: SecKey, _ padding: SecPadding, _ cipherText: UnsafePointer<UInt8>, _ cipherTextLen: Int,
    _ plainText: UnsafeMutablePointer<UInt8>, _ plainTextLen: UnsafeMutablePointer<Int>
) -> OSStatus {
    guard let algorithm = encryptionAlgorithm(padding),
          let plaintext = SecKeyCreateDecryptedData(key, algorithm, Data(bytes: cipherText, count: cipherTextLen), nil) else {
        return errSecParam
    }
    let unpadded = padding == [] ? Data(plaintext.drop { $0 == 0 }) : plaintext
    return copy(unpadded, to: plainText, length: plainTextLen)
}

public func SecKeyGeneratePair(
    _ parameters: CFDictionary, _ publicKey: UnsafeMutablePointer<SecKey?>?, _ privateKey: UnsafeMutablePointer<SecKey?>?
) -> OSStatus {
    guard let generated = SecKeyCreateRandomKey(parameters, nil), let derived = SecKeyCopyPublicKey(generated) else {
        return errSecParam
    }
    publicKey?.pointee = derived
    privateKey?.pointee = generated
    return errSecSuccess
}
