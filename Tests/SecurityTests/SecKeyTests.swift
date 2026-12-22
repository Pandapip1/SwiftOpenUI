import Foundation
import Security
import XCTest

final class SecKeyTests: XCTestCase {
    private static let sha512Algorithm = SecKeyAlgorithm.rsaSignatureMessagePKCS1v15SHA512

    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures/\(name)")
        return try Data(contentsOf: url)
    }

    private func publicKey(_ der: Data, error: inout Unmanaged<CFError>?) -> SecKey? {
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPublic,
        ]
        return SecKeyCreateWithData(der as CFData, attributes as CFDictionary, &error)
    }

    private func privateKey(_ der: Data, error: inout Unmanaged<CFError>?) -> SecKey? {
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPrivate,
        ]
        return SecKeyCreateWithData(der as CFData, attributes as CFDictionary, &error)
    }

    private func verifies(keyDER: Data, message: Data, signature: Data,
                          algorithm: SecKeyAlgorithm = SecKeyTests.sha512Algorithm) -> Bool {
        var error: Unmanaged<CFError>?
        guard let key = publicKey(keyDER, error: &error) else { return false }
        return SecKeyVerifySignature(key, algorithm, message as CFData, signature as CFData, &error)
    }

    private struct HashedAlgorithms {
        let name: String
        let pkcs1v15: SecKeyAlgorithm
        let pss: SecKeyAlgorithm
        let digestByteCount: Int
        let digestPKCS1v15: SecKeyAlgorithm
        let digestPSS: SecKeyAlgorithm
    }

    private static let hashedAlgorithms = [
        HashedAlgorithms(name: "sha224", pkcs1v15: .rsaSignatureMessagePKCS1v15SHA224, pss: .rsaSignatureMessagePSSSHA224, digestByteCount: 28, digestPKCS1v15: .rsaSignatureDigestPKCS1v15SHA224, digestPSS: .rsaSignatureDigestPSSSHA224),
        HashedAlgorithms(name: "sha1", pkcs1v15: .rsaSignatureMessagePKCS1v15SHA1, pss: .rsaSignatureMessagePSSSHA1, digestByteCount: 20, digestPKCS1v15: .rsaSignatureDigestPKCS1v15SHA1, digestPSS: .rsaSignatureDigestPSSSHA1),
        HashedAlgorithms(name: "sha256", pkcs1v15: .rsaSignatureMessagePKCS1v15SHA256, pss: .rsaSignatureMessagePSSSHA256, digestByteCount: 32, digestPKCS1v15: .rsaSignatureDigestPKCS1v15SHA256, digestPSS: .rsaSignatureDigestPSSSHA256),
        HashedAlgorithms(name: "sha384", pkcs1v15: .rsaSignatureMessagePKCS1v15SHA384, pss: .rsaSignatureMessagePSSSHA384, digestByteCount: 48, digestPKCS1v15: .rsaSignatureDigestPKCS1v15SHA384, digestPSS: .rsaSignatureDigestPSSSHA384),
        HashedAlgorithms(name: "sha512", pkcs1v15: .rsaSignatureMessagePKCS1v15SHA512, pss: .rsaSignatureMessagePSSSHA512, digestByteCount: 64, digestPKCS1v15: .rsaSignatureDigestPKCS1v15SHA512, digestPSS: .rsaSignatureDigestPSSSHA512),
    ]

    func testAcceptsOpenSSLSignatures() throws {
        let message = try fixture("message.txt")
        for key in ["a", "b", "c"] {
            XCTAssertTrue(
                verifies(keyDER: try fixture("key-\(key).public-pkcs1.der"), message: message,
                         signature: try fixture("key-\(key).signature.bin")),
                "key \(key)"
            )
        }
    }

    func testAcceptsPublishedPluginSignature() throws {
        XCTAssertTrue(verifies(keyDER: try fixture("patreon-public-pkcs1.der"),
                               message: try fixture("patreon-script.js"),
                               signature: try fixture("patreon-signature.bin")))
    }

    func testRejectsChangedPublishedPluginScript() throws {
        let script = try fixture("patreon-script.js")
        XCTAssertFalse(verifies(keyDER: try fixture("patreon-public-pkcs1.der"),
                                message: script + Data(" ".utf8),
                                signature: try fixture("patreon-signature.bin")))
        XCTAssertFalse(verifies(keyDER: try fixture("patreon-public-pkcs1.der"),
                                message: Data(script.dropLast()),
                                signature: try fixture("patreon-signature.bin")))
    }

    func testRejectsChangedMessage() throws {
        let message = try fixture("message.txt")
        let key = try fixture("key-a.public-pkcs1.der")
        let signature = try fixture("key-a.signature.bin")
        XCTAssertFalse(verifies(keyDER: key, message: message + Data([0x00]), signature: signature))
        XCTAssertFalse(verifies(keyDER: key, message: Data(), signature: signature))
        XCTAssertFalse(verifies(keyDER: key, message: Data(message.dropFirst()), signature: signature))
    }

    func testRejectsChangedSignature() throws {
        let message = try fixture("message.txt")
        let key = try fixture("key-a.public-pkcs1.der")
        let signature = try fixture("key-a.signature.bin")
        for index in [signature.startIndex, signature.endIndex - 1] {
            var changed = signature
            changed[index] ^= 0x01
            XCTAssertFalse(verifies(keyDER: key, message: message, signature: changed), "byte \(index)")
        }
    }

    func testRejectsSignatureOfTheWrongLength() throws {
        let message = try fixture("message.txt")
        let key = try fixture("key-a.public-pkcs1.der")
        let signature = try fixture("key-a.signature.bin")
        XCTAssertFalse(verifies(keyDER: key, message: message, signature: Data()))
        XCTAssertFalse(verifies(keyDER: key, message: message, signature: Data(signature.dropLast())))
        XCTAssertFalse(verifies(keyDER: key, message: message, signature: signature + Data([0x00])))
        XCTAssertFalse(verifies(keyDER: key, message: message, signature: Data(signature.dropFirst())))
    }

    func testRejectsAnotherKeysSignature() throws {
        let message = try fixture("message.txt")
        XCTAssertFalse(verifies(keyDER: try fixture("key-b.public-pkcs1.der"), message: message,
                                signature: try fixture("key-a.signature.bin")))
        XCTAssertFalse(verifies(keyDER: try fixture("key-a.public-pkcs1.der"), message: message,
                                signature: try fixture("key-b.signature.bin")))
        XCTAssertFalse(verifies(keyDER: try fixture("key-c.public-pkcs1.der"), message: message,
                                signature: try fixture("key-a.signature.bin")))
    }

    func testVerifyReportsVerifyFailedForARejectedSignature() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(publicKey(try fixture("key-a.public-pkcs1.der"), error: &error))
        for signature in [try fixture("key-b.signature.bin"), Data()] {
            error = nil
            XCTAssertFalse(SecKeyVerifySignature(key, Self.sha512Algorithm, try fixture("message.txt") as CFData,
                                                 signature as CFData, &error))
            let reported = try XCTUnwrap(error).takeRetainedValue()
            XCTAssertEqual(CFErrorGetDomain(reported) as String, kCFErrorDomainOSStatus as String)
            XCTAssertEqual(CFErrorGetCode(reported), Int(errSecVerifyFailed))
        }
    }

    func testAcceptsPublicKeysInSubjectPublicKeyInfoForm() throws {
        let message = try fixture("message.txt")
        for key in ["a", "c"] {
            XCTAssertTrue(
                verifies(keyDER: try fixture("key-\(key).public-spki.der"), message: message,
                         signature: try fixture("key-\(key).signature.bin")),
                "key \(key)"
            )
        }
    }

    func testCreateReportsParamForUnsupportedAttributes() throws {
        let der = try fixture("key-a.public-pkcs1.der")
        let unsupported: [[CFString: Any]] = [
            [:],
            [kSecAttrKeyType: kSecAttrKeyTypeRSA],
            [kSecAttrKeyClass: kSecAttrKeyClassPublic],
            [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPrivate],
        ]
        for attributes in unsupported {
            var error: Unmanaged<CFError>?
            XCTAssertNil(SecKeyCreateWithData(der as CFData, attributes as CFDictionary, &error), "\(attributes)")
            let reported = try XCTUnwrap(error, "\(attributes)").takeRetainedValue()
            XCTAssertEqual(CFErrorGetDomain(reported) as String, kCFErrorDomainOSStatus as String)
            XCTAssertEqual(CFErrorGetCode(reported), Int(errSecParam))
        }
    }

    func testCreateReportsAnErrorForMalformedKeyData() throws {
        let valid = try fixture("key-a.public-pkcs1.der")
        let malformed: [(String, Data)] = [
            ("empty", Data()),
            ("truncated", Data(valid.dropLast(8))),
            ("header only", Data(valid.prefix(4))),
            ("not DER", Data(repeating: 0xA5, count: valid.count)),
            ("wrong outer tag", Data([0x31]) + valid.dropFirst()),
            ("private key as public key", try fixture("key-a.private-pkcs1.der")),
        ]
        for (name, data) in malformed {
            var error: Unmanaged<CFError>?
            XCTAssertNil(publicKey(data, error: &error), name)
            let reported = try XCTUnwrap(error, name).takeRetainedValue()
            XCTAssertEqual(CFErrorGetCode(reported), Int(errSecParam), name)
        }
    }

    func testPublicKeyMaterialRoundTrips() throws {
        var error: Unmanaged<CFError>?
        let der = try fixture("key-a.public-pkcs1.der")
        let key = try XCTUnwrap(publicKey(der, error: &error))
        XCTAssertEqual(SecKeyCopyExternalRepresentation(key, &error) as Data?, der)
    }

    func testPrivateKeySignsDeterministically() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let signature = SecKeyCreateSignature(key, Self.sha512Algorithm, try fixture("message.txt") as CFData, &error)
        XCTAssertEqual(signature as Data?, try fixture("key-a.signature.bin"))
    }

    func testPrivateKeyExposesItsPublicKey() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        XCTAssertEqual(SecKeyCopyExternalRepresentation(key, &error) as Data?, try fixture("key-a.private-pkcs1.der"))
        let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(key))
        XCTAssertEqual(SecKeyCopyExternalRepresentation(publicKey, &error) as Data?, try fixture("key-a.public-pkcs1.der"))
    }

    func testGeneratedKeysSignAndVerify() throws {
        let keySizeInBits = 2048
        let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: keySizeInBits]
        var error: Unmanaged<CFError>?
        let privateKey = try XCTUnwrap(SecKeyCreateRandomKey(attributes as CFDictionary, &error))
        let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(privateKey))
        let message = try fixture("message.txt")
        let signature = try XCTUnwrap(SecKeyCreateSignature(privateKey, Self.sha512Algorithm, message as CFData, &error) as Data?)
        XCTAssertEqual(signature.count, keySizeInBits / 8)
        XCTAssertTrue(SecKeyVerifySignature(publicKey, Self.sha512Algorithm, message as CFData, signature as CFData, &error))
        XCTAssertFalse(SecKeyVerifySignature(publicKey, Self.sha512Algorithm, (message + Data([0x00])) as CFData, signature as CFData, &error))
        error?.release()
    }

    func testEveryHashVerifiesOpenSSLSignaturesForItsOwnAlgorithmOnly() throws {
        let message = try fixture("message.txt")
        let key = try fixture("key-a.public-pkcs1.der")
        for hashed in Self.hashedAlgorithms {
            let pkcs1v15 = try fixture("key-a.pkcs1-\(hashed.name).sig")
            let pss = try fixture("key-a.pss-\(hashed.name).sig")
            XCTAssertTrue(verifies(keyDER: key, message: message, signature: pkcs1v15, algorithm: hashed.pkcs1v15), hashed.name)
            XCTAssertTrue(verifies(keyDER: key, message: message, signature: pss, algorithm: hashed.pss), hashed.name)
            XCTAssertFalse(verifies(keyDER: key, message: message, signature: pkcs1v15, algorithm: hashed.pss), hashed.name)
            XCTAssertFalse(verifies(keyDER: key, message: message, signature: pss, algorithm: hashed.pkcs1v15), hashed.name)
            for other in Self.hashedAlgorithms where other.name != hashed.name {
                XCTAssertFalse(verifies(keyDER: key, message: message, signature: pkcs1v15, algorithm: other.pkcs1v15), "\(hashed.name) as \(other.name)")
                XCTAssertFalse(verifies(keyDER: key, message: message, signature: pss, algorithm: other.pss), "\(hashed.name) as \(other.name)")
            }
            XCTAssertFalse(verifies(keyDER: key, message: message + Data([0x00]), signature: pss, algorithm: hashed.pss), hashed.name)
        }
    }

    func testPSSRequiresASaltAsLongAsTheDigest() throws {
        let message = try fixture("message.txt")
        let key = try fixture("key-a.public-pkcs1.der")
        for name in ["key-a.pss-sha256-salt0.sig", "key-a.pss-sha256-saltmax.sig"] {
            XCTAssertFalse(verifies(keyDER: key, message: message, signature: try fixture(name),
                                    algorithm: .rsaSignatureMessagePSSSHA256), name)
        }
    }

    func testEveryHashSignsLikeOpenSSL() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let message = try fixture("message.txt")
        for hashed in Self.hashedAlgorithms {
            let deterministic = SecKeyCreateSignature(key, hashed.pkcs1v15, message as CFData, &error)
            XCTAssertEqual(deterministic as Data?, try fixture("key-a.pkcs1-\(hashed.name).sig"), hashed.name)

            let first = try XCTUnwrap(SecKeyCreateSignature(key, hashed.pss, message as CFData, &error) as Data?)
            let second = try XCTUnwrap(SecKeyCreateSignature(key, hashed.pss, message as CFData, &error) as Data?)
            XCTAssertNotEqual(first, second, "PSS salts are random: \(hashed.name)")
            for signature in [first, second] {
                XCTAssertTrue(verifies(keyDER: try fixture("key-a.public-pkcs1.der"), message: message,
                                       signature: signature, algorithm: hashed.pss), hashed.name)
            }
        }
    }

    func testAlgorithmSupportFollowsKeyClass() throws {
        var error: Unmanaged<CFError>?
        let privateKey = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(privateKey))
        for hashed in Self.hashedAlgorithms {
            for algorithm in [hashed.pkcs1v15, hashed.pss] {
                XCTAssertTrue(SecKeyIsAlgorithmSupported(privateKey, .sign, algorithm), hashed.name)
                XCTAssertTrue(SecKeyIsAlgorithmSupported(publicKey, .verify, algorithm), hashed.name)
                XCTAssertFalse(SecKeyIsAlgorithmSupported(publicKey, .sign, algorithm), hashed.name)
            }
        }
    }

    func testSigningWithAPublicKeyReportsParam() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(publicKey(try fixture("key-a.public-pkcs1.der"), error: &error))
        XCTAssertNil(SecKeyCreateSignature(key, Self.sha512Algorithm, try fixture("message.txt") as CFData, &error))
        XCTAssertEqual(CFErrorGetCode(try XCTUnwrap(error).takeRetainedValue()), Int(errSecParam))
    }

    func testVerifyingWithAPrivateKeyFails() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        error = nil
        XCTAssertFalse(SecKeyVerifySignature(key, Self.sha512Algorithm, try fixture("message.txt") as CFData,
                                             try fixture("key-a.signature.bin") as CFData, &error))
        XCTAssertEqual(CFErrorGetCode(try XCTUnwrap(error).takeRetainedValue()), Int(errSecVerifyFailed))
    }

    func testPublicKeyDataMayBeFollowedByAnyBytes() throws {
        let message = try fixture("message.txt")
        let signature = try fixture("key-a.signature.bin")
        let trailers: [Data] = [
            Data([0x00]), Data([0xFF]), Data(repeating: 0x07, count: 100), Data(repeating: 0x07, count: 4096),
            try fixture("key-a.public-pkcs1.der"), Data([0x05, 0x00]),
        ]
        for form in ["pkcs1", "spki"] {
            let der = try fixture("key-a.public-\(form).der")
            for trailer in trailers {
                XCTAssertTrue(verifies(keyDER: der + trailer, message: message, signature: signature),
                              "\(form) + \(trailer.count) bytes")
            }
        }
    }

    func testPrivateKeyDataMayBeFollowedByAnyBytes() throws {
        var error: Unmanaged<CFError>?
        let der = try fixture("key-a.private-pkcs1.der")
        for trailer in [Data([0x00]), Data(repeating: 0x07, count: 100)] {
            let key = try XCTUnwrap(privateKey(der + trailer, error: &error), "\(trailer.count) bytes")
            XCTAssertEqual(SecKeyCreateSignature(key, Self.sha512Algorithm, try fixture("message.txt") as CFData, &error) as Data?,
                           try fixture("key-a.signature.bin"))
        }
    }

    func testKeyDataMustStartWithTheKey() throws {
        var error: Unmanaged<CFError>?
        XCTAssertNil(publicKey(Data([0x00]) + (try fixture("key-a.public-pkcs1.der")), error: &error))
        XCTAssertNil(privateKey(Data([0x00]) + (try fixture("key-a.private-pkcs1.der")), error: &error))
    }

    func testPrivateKeysAreOnlyReadAsPKCS1() throws {
        var error: Unmanaged<CFError>?
        for name in ["key-a.private-pkcs8.der", "key-a.public-spki.der", "key-a.public-pkcs1.der"] {
            XCTAssertNil(privateKey(try fixture(name), error: &error), name)
            XCTAssertEqual(CFErrorGetCode(try XCTUnwrap(error).takeRetainedValue()), Int(errSecParam), name)
            error = nil
        }
    }

    func testDigestAlgorithmsVerifyOpenSSLSignaturesOverTheDigest() throws {
        let key = try fixture("key-a.public-pkcs1.der")
        for hashed in Self.hashedAlgorithms {
            let digest = try fixture("message.\(hashed.name).digest")
            XCTAssertEqual(digest.count, hashed.digestByteCount, hashed.name)
            XCTAssertTrue(
                verifies(keyDER: key, message: digest, signature: try fixture("key-a.pkcs1-\(hashed.name).sig"),
                         algorithm: hashed.digestPKCS1v15), hashed.name)
            XCTAssertTrue(
                verifies(keyDER: key, message: digest, signature: try fixture("key-a.pss-\(hashed.name).sig"),
                         algorithm: hashed.digestPSS), hashed.name)
            XCTAssertFalse(
                verifies(keyDER: key, message: digest, signature: try fixture("key-a.pss-\(hashed.name).sig"),
                         algorithm: hashed.digestPKCS1v15), hashed.name)
            XCTAssertFalse(
                verifies(keyDER: key, message: try fixture("message.txt"), signature: try fixture("key-a.pkcs1-\(hashed.name).sig"),
                         algorithm: hashed.digestPKCS1v15), hashed.name)
        }
    }

    func testDigestAlgorithmsSignLikeOpenSSL() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let publicKeyDER = try fixture("key-a.public-pkcs1.der")
        for hashed in Self.hashedAlgorithms {
            let digest = try fixture("message.\(hashed.name).digest")
            XCTAssertEqual(SecKeyCreateSignature(key, hashed.digestPKCS1v15, digest as CFData, &error) as Data?,
                           try fixture("key-a.pkcs1-\(hashed.name).sig"), hashed.name)
            let pss = try XCTUnwrap(SecKeyCreateSignature(key, hashed.digestPSS, digest as CFData, &error) as Data?)
            XCTAssertTrue(verifies(keyDER: publicKeyDER, message: digest, signature: pss, algorithm: hashed.digestPSS), hashed.name)
        }
    }

    func testRawSignaturesAreTheBareRSAOperationOnZeroPaddedData() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let input = try fixture("raw-input.bin")
        XCTAssertEqual(SecKeyCreateSignature(key, .rsaSignatureRaw, input as CFData, &error) as Data?,
                       try fixture("key-a.raw.sig"))
        XCTAssertTrue(verifies(keyDER: try fixture("key-a.public-pkcs1.der"), message: input,
                               signature: try fixture("key-a.raw.sig"), algorithm: .rsaSignatureRaw))
        XCTAssertFalse(verifies(keyDER: try fixture("key-a.public-pkcs1.der"), message: input + Data([0x00]),
                                signature: try fixture("key-a.raw.sig"), algorithm: .rsaSignatureRaw))
    }

    func testRawVerificationIgnoresLeadingZeroBytesOfTheRecoveredBlockOnly() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let publicKeyDER = try fixture("key-a.public-pkcs1.der")
        let signature = try XCTUnwrap(SecKeyCreateSignature(key, .rsaSignatureRaw, Data([0x05, 0x06]) as CFData, &error) as Data?)
        XCTAssertTrue(verifies(keyDER: publicKeyDER, message: Data([0x05, 0x06]), signature: signature, algorithm: .rsaSignatureRaw))
        XCTAssertFalse(verifies(keyDER: publicKeyDER, message: Data([0x00, 0x05, 0x06]), signature: signature, algorithm: .rsaSignatureRaw))
        XCTAssertFalse(verifies(keyDER: publicKeyDER, message: Data(count: 254) + Data([0x05, 0x06]), signature: signature, algorithm: .rsaSignatureRaw))
    }

    func testRawSignaturesRefuseDataLongerThanTheModulus() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let modulusByteCount = 256
        XCTAssertNotNil(SecKeyCreateSignature(key, .rsaSignatureRaw, Data(repeating: 0x07, count: modulusByteCount) as CFData, &error))
        error = nil
        XCTAssertNil(SecKeyCreateSignature(key, .rsaSignatureRaw, Data(repeating: 0x07, count: modulusByteCount + 1) as CFData, &error))
        XCTAssertEqual(CFErrorGetCode(try XCTUnwrap(error).takeRetainedValue()), Int(errSecParam))
    }

    func testPKCS1DigestPaddingSignsAnyPayloadThatFits() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let input = try fixture("raw-input.bin")
        XCTAssertEqual(SecKeyCreateSignature(key, .rsaSignatureDigestPKCS1v15Raw, input as CFData, &error) as Data?,
                       try fixture("key-a.pkcs1-digest-raw.sig"))
        XCTAssertTrue(verifies(keyDER: try fixture("key-a.public-pkcs1.der"), message: input,
                               signature: try fixture("key-a.pkcs1-digest-raw.sig"), algorithm: .rsaSignatureDigestPKCS1v15Raw))
        let largestPayloadByteCount = 245
        XCTAssertNotNil(SecKeyCreateSignature(key, .rsaSignatureDigestPKCS1v15Raw, Data(repeating: 0x07, count: largestPayloadByteCount) as CFData, &error))
        error = nil
        XCTAssertNil(SecKeyCreateSignature(key, .rsaSignatureDigestPKCS1v15Raw, Data(repeating: 0x07, count: largestPayloadByteCount + 1) as CFData, &error))
        XCTAssertEqual(CFErrorGetCode(try XCTUnwrap(error).takeRetainedValue()), Int(errSecParam))
    }

    func testPSSNamesCarryAppleSaltLengths() {
        XCTAssertEqual(SecKeyAlgorithm.rsaSignatureMessagePSSSHA224.rawValue as String, "algid:sign:RSA:message-PSS:SHA224:SHA224:24")
        XCTAssertEqual(SecKeyAlgorithm.rsaSignatureDigestPSSSHA512.rawValue as String, "algid:sign:RSA:digest-PSS:SHA512:SHA512:64")
        XCTAssertEqual(SecKeyAlgorithm.rsaSignatureRaw.rawValue as String, "algid:sign:RSA:raw")
        XCTAssertEqual(SecKeyAlgorithm.rsaSignatureDigestPKCS1v15Raw.rawValue as String, "algid:sign:RSA:digest-PKCS1v15")
    }

    private struct EncryptionCase {
        let name: String
        let algorithm: SecKeyAlgorithm
        let largestPlaintextByteCount: Int
    }

    private static let modulusByteCount = 256

    private static let encryptionCases = [
        EncryptionCase(name: "raw", algorithm: .rsaEncryptionRaw, largestPlaintextByteCount: modulusByteCount),
        EncryptionCase(name: "pkcs1", algorithm: .rsaEncryptionPKCS1, largestPlaintextByteCount: modulusByteCount - 11),
        EncryptionCase(name: "oaep1", algorithm: .rsaEncryptionOAEPSHA1, largestPlaintextByteCount: modulusByteCount - 2 * 20 - 2),
        EncryptionCase(name: "oaep224", algorithm: .rsaEncryptionOAEPSHA224, largestPlaintextByteCount: modulusByteCount - 2 * 28 - 2),
        EncryptionCase(name: "oaep256", algorithm: .rsaEncryptionOAEPSHA256, largestPlaintextByteCount: modulusByteCount - 2 * 32 - 2),
        EncryptionCase(name: "oaep384", algorithm: .rsaEncryptionOAEPSHA384, largestPlaintextByteCount: modulusByteCount - 2 * 48 - 2),
        EncryptionCase(name: "oaep512", algorithm: .rsaEncryptionOAEPSHA512, largestPlaintextByteCount: modulusByteCount - 2 * 64 - 2),
    ]

    private static let encryptedMessage = Data("hello apple".utf8)

    func testEncryptionDecryptsCiphertextsFromSecurityFramework() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        for encryption in Self.encryptionCases {
            let ciphertext = try fixture("key-a.encryption-\(encryption.name).ciphertext")
            let expected = encryption.name == "raw"
                ? Data(count: Self.modulusByteCount - Self.encryptedMessage.count) + Self.encryptedMessage
                : Self.encryptedMessage
            XCTAssertEqual(SecKeyCreateDecryptedData(key, encryption.algorithm, ciphertext as CFData, &error) as Data?,
                           expected, encryption.name)
        }
    }

    func testEncryptionRoundTripsAndOAEPIsRandomised() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(key))
        for encryption in Self.encryptionCases {
            let first = try XCTUnwrap(SecKeyCreateEncryptedData(publicKey, encryption.algorithm, Self.encryptedMessage as CFData, &error) as Data?)
            let second = try XCTUnwrap(SecKeyCreateEncryptedData(publicKey, encryption.algorithm, Self.encryptedMessage as CFData, &error) as Data?)
            XCTAssertEqual(first.count, Self.modulusByteCount, encryption.name)
            XCTAssertEqual(first == second, encryption.name == "raw", encryption.name)
            let decrypted = try XCTUnwrap(SecKeyCreateDecryptedData(key, encryption.algorithm, first as CFData, &error) as Data?)
            XCTAssertEqual(decrypted.suffix(Self.encryptedMessage.count), Self.encryptedMessage, encryption.name)
        }
    }

    func testEncryptionAcceptsExactlyTheLargestPlaintext() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(key))
        for encryption in Self.encryptionCases {
            let fitting = Data(repeating: 0x03, count: encryption.largestPlaintextByteCount)
            XCTAssertNotNil(SecKeyCreateEncryptedData(publicKey, encryption.algorithm, fitting as CFData, &error), encryption.name)
            error = nil
            XCTAssertNil(SecKeyCreateEncryptedData(publicKey, encryption.algorithm, (fitting + Data([0x03])) as CFData, &error), encryption.name)
            XCTAssertEqual(CFErrorGetCode(try XCTUnwrap(error).takeRetainedValue()), Int(errSecParam), encryption.name)
            error = nil
        }
    }

    func testDecryptionRejectsWrongAlgorithmsAndMalformedCiphertexts() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let oaep256 = try fixture("key-a.encryption-oaep256.ciphertext")
        for rejected in [oaep256, Data(oaep256.dropLast()), Data(repeating: 0x01, count: Self.modulusByteCount)] {
            error = nil
            XCTAssertNil(SecKeyCreateDecryptedData(key, .rsaEncryptionOAEPSHA1, rejected as CFData, &error))
            XCTAssertEqual(CFErrorGetCode(try XCTUnwrap(error).takeRetainedValue()), Int(errSecParam))
        }
    }

    func testEncryptionKeysFollowKeyClass() throws {
        var error: Unmanaged<CFError>?
        let privateKey = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(privateKey))
        let ciphertext = try fixture("key-a.encryption-oaep256.ciphertext")
        XCTAssertNil(SecKeyCreateDecryptedData(publicKey, .rsaEncryptionOAEPSHA256, ciphertext as CFData, &error))
        XCTAssertNil(SecKeyCreateEncryptedData(privateKey, .rsaEncryptionOAEPSHA256, Self.encryptedMessage as CFData, &error))
        for encryption in Self.encryptionCases {
            XCTAssertTrue(SecKeyIsAlgorithmSupported(publicKey, .encrypt, encryption.algorithm), encryption.name)
            XCTAssertTrue(SecKeyIsAlgorithmSupported(privateKey, .decrypt, encryption.algorithm), encryption.name)
            XCTAssertFalse(SecKeyIsAlgorithmSupported(privateKey, .encrypt, encryption.algorithm), encryption.name)
            XCTAssertFalse(SecKeyIsAlgorithmSupported(publicKey, .sign, encryption.algorithm), encryption.name)
        }
        XCTAssertNil(SecKeyCreateEncryptedData(publicKey, .rsaSignatureRaw, Self.encryptedMessage as CFData, &error))
    }
}
