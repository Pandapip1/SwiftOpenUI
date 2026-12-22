import Foundation
import Security
import XCTest

final class SecKeyLegacyTests: XCTestCase {
    private static let bufferByteCount = 512
    private static let modulusByteCount = 256
    private static let digestByteCount = 32

    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures/\(name)")
        return try Data(contentsOf: url)
    }

    private func rsaKeys() throws -> (SecKey, SecKey) {
        var error: Unmanaged<CFError>?
        let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPrivate]
        let privateKey = try XCTUnwrap(SecKeyCreateWithData(try fixture("key-a.private-pkcs1.der") as CFData, attributes as CFDictionary, &error))
        return (privateKey, try XCTUnwrap(SecKeyCopyPublicKey(privateKey)))
    }

    private func ecKeys() throws -> (SecKey, SecKey) {
        var error: Unmanaged<CFError>?
        let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeyClass: kSecAttrKeyClassPrivate]
        let privateKey = try XCTUnwrap(SecKeyCreateWithData(try fixture("ec-256.private") as CFData, attributes as CFDictionary, &error))
        return (privateKey, try XCTUnwrap(SecKeyCopyPublicKey(privateKey)))
    }

    private func sign(_ key: SecKey, _ padding: SecPadding, _ data: [UInt8], capacity: Int = SecKeyLegacyTests.bufferByteCount) -> (OSStatus, [UInt8]) {
        var buffer = [UInt8](repeating: 0, count: capacity)
        var length = capacity
        let status = SecKeyRawSign(key, padding, data, data.count, &buffer, &length)
        return (status, Array(buffer.prefix(length)))
    }

    private func encrypt(_ key: SecKey, _ padding: SecPadding, _ data: [UInt8], capacity: Int = SecKeyLegacyTests.bufferByteCount) -> (OSStatus, [UInt8]) {
        var buffer = [UInt8](repeating: 0, count: capacity)
        var length = capacity
        let status = SecKeyEncrypt(key, padding, data, data.count, &buffer, &length)
        return (status, Array(buffer.prefix(length)))
    }

    private func decrypt(_ key: SecKey, _ padding: SecPadding, _ data: [UInt8], capacity: Int = SecKeyLegacyTests.bufferByteCount) -> (OSStatus, [UInt8]) {
        var buffer = [UInt8](repeating: 0, count: capacity)
        var length = capacity
        let status = SecKeyDecrypt(key, padding, data, data.count, &buffer, &length)
        return (status, Array(buffer.prefix(length)))
    }

    private static let message: [UInt8] = (1...UInt8(digestByteCount)).map { $0 }

    func testRSARawSignaturesMatchTheCurrentAPI() throws {
        let (privateKey, publicKey) = try rsaKeys()
        var error: Unmanaged<CFError>?
        let cases: [(String, SecPadding, SecKeyAlgorithm)] = [
            ("none", [], .rsaSignatureRaw), ("pkcs1", .PKCS1, .rsaSignatureDigestPKCS1v15Raw),
            ("sha256", .PKCS1SHA256, .rsaSignatureDigestPKCS1v15SHA256), ("sha512", .PKCS1SHA512, .rsaSignatureDigestPKCS1v15SHA512),
        ]
        for (name, padding, algorithm) in cases {
            let (status, signature) = sign(privateKey, padding, Self.message)
            XCTAssertEqual(status, errSecSuccess, name)
            XCTAssertEqual(Data(signature), SecKeyCreateSignature(privateKey, algorithm, Data(Self.message) as CFData, &error) as Data?, name)
            XCTAssertEqual(SecKeyRawVerify(publicKey, padding, Self.message, Self.message.count, signature, signature.count), errSecSuccess, name)
            var tampered = signature
            tampered[0] ^= 0x01
            XCTAssertEqual(SecKeyRawVerify(publicKey, padding, Self.message, Self.message.count, tampered, tampered.count), errSSLCrypto, name)
            XCTAssertEqual(SecKeyRawVerify(publicKey, padding, Self.message, Self.message.count, signature, signature.count - 1), errSSLCrypto, name)
        }
    }

    func testRawSignatureBuffersAndLimits() throws {
        let (privateKey, publicKey) = try rsaKeys()
        var length = Self.modulusByteCount - 1
        var buffer = [UInt8](repeating: 0, count: Self.modulusByteCount)
        XCTAssertEqual(SecKeyRawSign(privateKey, .PKCS1, Self.message, Self.message.count, &buffer, &length), errSecParam)
        XCTAssertEqual(length, Self.modulusByteCount - 1)
        XCTAssertEqual(sign(privateKey, .PKCS1, Self.message, capacity: Self.modulusByteCount).0, errSecSuccess)
        let largestPKCS1Payload = Self.modulusByteCount - 11
        XCTAssertEqual(sign(privateKey, .PKCS1, [UInt8](repeating: 1, count: largestPKCS1Payload)).0, errSecSuccess)
        XCTAssertEqual(sign(privateKey, .PKCS1, [UInt8](repeating: 1, count: largestPKCS1Payload + 1)).0, errSecParam)
        XCTAssertEqual(sign(publicKey, .PKCS1, Self.message).0, errSecParam)
        for unsupported in [SecPadding.OAEP, .sigRaw] {
            XCTAssertEqual(sign(privateKey, unsupported, Self.message).0, errSecParam)
        }
        let leadingZero: [UInt8] = [0, 1, 2]
        let (status, signature) = sign(privateKey, [], leadingZero)
        XCTAssertEqual(status, errSecSuccess)
        XCTAssertEqual(SecKeyRawVerify(publicKey, [], leadingZero, leadingZero.count, signature, signature.count), errSSLCrypto)
    }

    func testECRawSignaturesFollowTheKeyType() throws {
        let (privateKey, publicKey) = try ecKeys()
        for padding in [SecPadding([]), .PKCS1, .PKCS1SHA1, .PKCS1SHA256, .sigRaw] {
            let (status, signature) = sign(privateKey, padding, Self.message)
            XCTAssertEqual(status, errSecSuccess, "\(padding.rawValue)")
            XCTAssertEqual(signature.count == 64, padding == .sigRaw, "\(padding.rawValue)")
            XCTAssertEqual(SecKeyRawVerify(publicKey, padding, Self.message, Self.message.count, signature, signature.count), errSecSuccess, "\(padding.rawValue)")
        }
        XCTAssertEqual(encrypt(publicKey, .PKCS1, Self.message).0, errSecParam)
    }

    func testRawEncryptionRoundTripsWithEveryPadding() throws {
        let (privateKey, publicKey) = try rsaKeys()
        for padding in [SecPadding([]), .PKCS1, .OAEP] {
            let (encryptStatus, ciphertext) = encrypt(publicKey, padding, Self.message)
            XCTAssertEqual(encryptStatus, errSecSuccess, "\(padding.rawValue)")
            XCTAssertEqual(ciphertext.count, Self.modulusByteCount, "\(padding.rawValue)")
            let (decryptStatus, plaintext) = decrypt(privateKey, padding, ciphertext)
            XCTAssertEqual(decryptStatus, errSecSuccess, "\(padding.rawValue)")
            XCTAssertEqual(plaintext, Self.message, "\(padding.rawValue)")
        }
    }

    func testRawEncryptionBuffersLimitsAndKeyClasses() throws {
        let (privateKey, publicKey) = try rsaKeys()
        XCTAssertEqual(encrypt(publicKey, .PKCS1, Self.message, capacity: Self.modulusByteCount - 1).0, errSecParam)
        let (_, ciphertext) = encrypt(publicKey, .OAEP, Self.message)
        XCTAssertEqual(decrypt(privateKey, .OAEP, ciphertext, capacity: Self.message.count - 1).0, errSecParam)
        XCTAssertEqual(decrypt(publicKey, .OAEP, ciphertext).0, errSecParam)
        XCTAssertEqual(encrypt(privateKey, .OAEP, Self.message).0, errSecParam)
        let largestOAEPPayload = Self.modulusByteCount - 2 * 20 - 2
        XCTAssertEqual(encrypt(publicKey, .OAEP, [UInt8](repeating: 1, count: largestOAEPPayload)).0, errSecSuccess)
        XCTAssertEqual(encrypt(publicKey, .OAEP, [UInt8](repeating: 1, count: largestOAEPPayload + 1)).0, errSecParam)
        XCTAssertEqual(encrypt(publicKey, [], [UInt8](repeating: 1, count: Self.modulusByteCount + 1)).0, errSecParam)
        XCTAssertEqual(encrypt(publicKey, .PKCS1SHA256, Self.message).0, errSecParam)
    }

    func testGeneratePairReturnsMatchingKeys() throws {
        var publicKey: SecKey?
        var privateKey: SecKey?
        let parameters: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeySizeInBits: 256]
        XCTAssertEqual(SecKeyGeneratePair(parameters as CFDictionary, &publicKey, &privateKey), errSecSuccess)
        let signature = sign(try XCTUnwrap(privateKey), .PKCS1, Self.message)
        XCTAssertEqual(signature.0, errSecSuccess)
        XCTAssertEqual(SecKeyRawVerify(try XCTUnwrap(publicKey), .PKCS1, Self.message, Self.message.count, signature.1, signature.1.count), errSecSuccess)
        let unsupported: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeySizeInBits: 224]
        XCTAssertEqual(SecKeyGeneratePair(unsupported as CFDictionary, &publicKey, &privateKey), errSecParam)
    }
}
