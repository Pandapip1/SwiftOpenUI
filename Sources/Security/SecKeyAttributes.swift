import Crypto
import Foundation

public typealias CFTypeID = UInt

public let kSecClassKey = "keys" as CFString
public let kSecAttrApplicationLabel = "klbl" as CFString
public let kSecAttrIsPermanent = "perm" as CFString
public let kSecAttrIsSensitive = "sens" as CFString
public let kSecAttrIsExtractable = "extr" as CFString
public let kSecAttrEffectiveKeySize = "esiz" as CFString
public let kSecAttrCanEncrypt = "encr" as CFString
public let kSecAttrCanDecrypt = "decr" as CFString
public let kSecAttrCanDerive = "drve" as CFString
public let kSecAttrCanSign = "sign" as CFString
public let kSecAttrCanVerify = "vrfy" as CFString
public let kSecAttrCanWrap = "wrap" as CFString
public let kSecAttrCanUnwrap = "unwp" as CFString

private enum UndocumentedAttribute {
    static let alwaysSensitive = "asen"
    static let isModifiable = "modi"
    static let neverExtractable = "next"
    static let isPrivate = "priv"
    static let canSignRecover = "snrc"
    static let canVerifyRecover = "vyrc"
}

private struct KeyTraits {
    let type: String
    let isPrivate: Bool
    let bitCount: Int
    let blockByteCount: Int
    let externalRepresentation: Data
    let publicExternalRepresentation: Data
    let canDecrypt: Bool
    let canEncrypt: Bool
    let canDerive: Bool
    let canSign: Bool
    let canVerify: Bool
    let canWrap: Bool
}

private extension SecKey {
    var traits: KeyTraits {
        switch material {
        case let .publicKey(key):
            KeyTraits(
                type: kSecAttrKeyTypeRSA, isPrivate: false, bitCount: key.keySizeInBits,
                blockByteCount: key.keySizeInBits / UInt8.bitWidth, externalRepresentation: key.pkcs1DERRepresentation,
                publicExternalRepresentation: key.pkcs1DERRepresentation, canDecrypt: true, canEncrypt: true,
                canDerive: false, canSign: false, canVerify: true, canWrap: true
            )
        case let .privateKey(key):
            KeyTraits(
                type: kSecAttrKeyTypeRSA, isPrivate: true, bitCount: key.keySizeInBits,
                blockByteCount: key.keySizeInBits / UInt8.bitWidth, externalRepresentation: key.derRepresentation,
                publicExternalRepresentation: key.publicKey.pkcs1DERRepresentation, canDecrypt: true, canEncrypt: false,
                canDerive: false, canSign: true, canVerify: false, canWrap: false
            )
        case let .ecPublicKey(key):
            KeyTraits(
                type: kSecAttrKeyTypeECSECPrimeRandom, isPrivate: false, bitCount: key.bitCount,
                blockByteCount: (key.bitCount + UInt8.bitWidth - 1) / UInt8.bitWidth,
                externalRepresentation: key.x963Representation, publicExternalRepresentation: key.x963Representation,
                canDecrypt: false, canEncrypt: true, canDerive: false, canSign: false, canVerify: true, canWrap: true
            )
        case let .ecPrivateKey(key):
            KeyTraits(
                type: kSecAttrKeyTypeECSECPrimeRandom, isPrivate: true, bitCount: key.bitCount,
                blockByteCount: (key.bitCount + UInt8.bitWidth - 1) / UInt8.bitWidth,
                externalRepresentation: key.x963Representation, publicExternalRepresentation: key.publicKey.x963Representation,
                canDecrypt: true, canEncrypt: false, canDerive: true, canSign: true, canVerify: false, canWrap: false
            )
        }
    }
}

public func SecKeyGetTypeID() -> CFTypeID {
    CFTypeID(bitPattern: ObjectIdentifier(SecKey.self).hashValue)
}

private enum DEREncoding {
    static let shortFormLimit = 128
    static let shortHeaderByteCount = 2
    static let longHeaderByteCount = 3
    static let integerHeaderByteCount = 2
    static let signedIntegerExtraByteCount = 1
}

private func largestECDSASignatureByteCount(bitCount: Int) -> Int {
    let coordinateByteCount = (bitCount + UInt8.bitWidth - 1) / UInt8.bitWidth
    let integerByteCount = DEREncoding.integerHeaderByteCount + coordinateByteCount + DEREncoding.signedIntegerExtraByteCount
    let contentByteCount = 2 * integerByteCount
    return contentByteCount + (contentByteCount < DEREncoding.shortFormLimit
        ? DEREncoding.shortHeaderByteCount : DEREncoding.longHeaderByteCount)
}

public func SecKeyGetBlockSize(_ key: SecKey) -> Int {
    switch (key.material, key.creation) {
    case let (.ecPublicKey(ec), .generated): largestECDSASignatureByteCount(bitCount: ec.bitCount)
    case let (.ecPrivateKey(ec), .generated): largestECDSASignatureByteCount(bitCount: ec.bitCount)
    default: key.traits.blockByteCount
    }
}

public func SecKeyCopyAttributes(_ key: SecKey) -> CFDictionary? {
    let traits = key.traits
    let isPrivate = traits.isPrivate
    return [
        kSecClass: kSecClassKey,
        kSecAttrKeyType: traits.type,
        kSecAttrKeyClass: isPrivate ? kSecAttrKeyClassPrivate : kSecAttrKeyClassPublic,
        kSecAttrKeySizeInBits: traits.bitCount,
        kSecAttrEffectiveKeySize: traits.bitCount,
        kSecAttrApplicationLabel: Data(Insecure.SHA1.hash(data: traits.publicExternalRepresentation)),
        kSecValueData: traits.externalRepresentation,
        kSecAttrIsPermanent: true,
        kSecAttrIsExtractable: true,
        kSecAttrIsSensitive: false,
        kSecAttrCanDecrypt: traits.canDecrypt,
        kSecAttrCanEncrypt: traits.canEncrypt,
        kSecAttrCanDerive: traits.canDerive,
        kSecAttrCanSign: traits.canSign,
        kSecAttrCanVerify: traits.canVerify,
        kSecAttrCanWrap: traits.canWrap,
        kSecAttrCanUnwrap: isPrivate,
        UndocumentedAttribute.alwaysSensitive: false,
        UndocumentedAttribute.isModifiable: true,
        UndocumentedAttribute.neverExtractable: false,
        UndocumentedAttribute.isPrivate: true,
        UndocumentedAttribute.canSignRecover: false,
        UndocumentedAttribute.canVerifyRecover: false,
    ] as CFDictionary
}
