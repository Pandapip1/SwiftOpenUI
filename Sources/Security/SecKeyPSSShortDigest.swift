import Crypto
import _CryptoExtras
import Foundation

private enum PSSEncoding {
    static let zeroPrefixByteCount = 8
    static let separator: UInt8 = 0x01
    static let trailer: UInt8 = 0xBC
    static let counterByteCount = 4
}

private func mask<H: HashFunction>(_ hash: H.Type, seed: Data, byteCount: Int) -> Data {
    var output = Data()
    var counter: UInt32 = 0
    while output.count < byteCount {
        var hasher = H()
        hasher.update(data: seed)
        hasher.update(data: withUnsafeBytes(of: counter.bigEndian) { Data($0) })
        output += Data(hasher.finalize())
        counter += 1
    }
    return output.prefix(byteCount)
}

private func encodedMessage<H: HashFunction>(
    _ hash: H.Type, digest: Data, modulusBitCount: Int
) throws -> Data {
    let saltByteCount = H.Digest.byteCount
    let encodedBitCount = modulusBitCount - 1
    let encodedByteCount = (encodedBitCount + UInt8.bitWidth - 1) / UInt8.bitWidth
    let paddingByteCount = encodedByteCount - saltByteCount - digest.count - 2
    guard paddingByteCount >= 0 else { throw CryptoKitError.incorrectParameterSize }

    let salt = Data(SymmetricKey(size: SymmetricKeySize(bitCount: saltByteCount * UInt8.bitWidth)).withUnsafeBytes { Data($0) })
    var hasher = H()
    hasher.update(data: Data(count: PSSEncoding.zeroPrefixByteCount))
    hasher.update(data: digest)
    hasher.update(data: salt)
    let digestOfMessage = Data(hasher.finalize()).prefix(digest.count)

    let dataBlock = Data(count: paddingByteCount) + Data([PSSEncoding.separator]) + salt
    var masked = Data(zip(dataBlock, mask(hash, seed: digestOfMessage, byteCount: dataBlock.count)).map { $0 ^ $1 })
    let unusedBitCount = encodedByteCount * UInt8.bitWidth - encodedBitCount
    masked[masked.startIndex] &= UInt8.max >> unusedBitCount
    return masked + digestOfMessage + Data([PSSEncoding.trailer])
}

extension SecKeyAlgorithm.Hash {
    func shortDigestPSSSignature(
        _ digest: Data, key: _RSA.Signing.PrivateKey
    ) throws -> _RSA.Signing.RSASignature {
        let modulusBitCount = key.keySizeInBits
        let message: Data
        switch self {
        case .sha1: message = try encodedMessage(Insecure.SHA1.self, digest: digest, modulusBitCount: modulusBitCount)
        case .sha224: message = try encodedMessage(SHA224.self, digest: digest, modulusBitCount: modulusBitCount)
        case .sha256: message = try encodedMessage(SHA256.self, digest: digest, modulusBitCount: modulusBitCount)
        case .sha384: message = try encodedMessage(SHA384.self, digest: digest, modulusBitCount: modulusBitCount)
        case .sha512: message = try encodedMessage(SHA512.self, digest: digest, modulusBitCount: modulusBitCount)
        }
        let modulusByteCount = modulusBitCount / UInt8.bitWidth
        return try key.signature(
            forUnsafeUncheckedUnpaddedBlock: Data(count: modulusByteCount - message.count) + message
        )
    }
}
