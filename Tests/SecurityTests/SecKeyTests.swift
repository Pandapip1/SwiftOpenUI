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

    private struct AttributeExpectation {
        let name: String
        let keyData: String
        let isPrivate: Bool
        let isEC: Bool
        let bits: Int
        let blockByteCount: Int
        let canDecrypt: Bool
        let canEncrypt: Bool
        let canDerive: Bool
        let canSign: Bool
        let canVerify: Bool
        let canWrap: Bool
        let publicKeyData: String
    }

    private static let publicKeyLabels: [String: String] = [
        "key-a.public-pkcs1.der": "1bfdb9bbc7710dd7b3a2054222e381a746b026e2",
        "key-c.public-pkcs1.der": "f4be7d2a062b6ff79ec5f13ae7ba1e4385d0d684",
        "ec-256.public": "b7a462aa6add0c4517c34b36cb7a95faa1e92d69",
        "ec-384.public": "b0d7935fd38312afdc95b2dac77e1969c0b93746",
        "ec-521.public": "a923c5974dca92adee01593e85b526875d266a55",
    ]

    private static let attributeExpectations = [
        AttributeExpectation(name: "rsa private", keyData: "key-a.private-pkcs1.der", isPrivate: true, isEC: false, bits: 2048,
                             blockByteCount: 256, canDecrypt: true, canEncrypt: false, canDerive: false, canSign: true, canVerify: false, canWrap: false, publicKeyData: "key-a.public-pkcs1.der"),
        AttributeExpectation(name: "rsa public", keyData: "key-a.public-pkcs1.der", isPrivate: false, isEC: false, bits: 2048,
                             blockByteCount: 256, canDecrypt: true, canEncrypt: true, canDerive: false, canSign: false, canVerify: true, canWrap: true, publicKeyData: "key-a.public-pkcs1.der"),
        AttributeExpectation(name: "rsa 1024 public", keyData: "key-c.public-pkcs1.der", isPrivate: false, isEC: false, bits: 1024,
                             blockByteCount: 128, canDecrypt: true, canEncrypt: true, canDerive: false, canSign: false, canVerify: true, canWrap: true, publicKeyData: "key-c.public-pkcs1.der"),
        AttributeExpectation(name: "ec 256 private", keyData: "ec-256.private", isPrivate: true, isEC: true, bits: 256,
                             blockByteCount: 32, canDecrypt: true, canEncrypt: false, canDerive: true, canSign: true, canVerify: false, canWrap: false, publicKeyData: "ec-256.public"),
        AttributeExpectation(name: "ec 384 public", keyData: "ec-384.public", isPrivate: false, isEC: true, bits: 384,
                             blockByteCount: 48, canDecrypt: false, canEncrypt: true, canDerive: false, canSign: false, canVerify: true, canWrap: true, publicKeyData: "ec-384.public"),
        AttributeExpectation(name: "ec 521 private", keyData: "ec-521.private", isPrivate: true, isEC: true, bits: 521,
                             blockByteCount: 66, canDecrypt: true, canEncrypt: false, canDerive: true, canSign: true, canVerify: false, canWrap: false, publicKeyData: "ec-521.public"),
    ]

    func testKeysReportBlockSizeAndAttributes() throws {
        for expectation in Self.attributeExpectations {
            var error: Unmanaged<CFError>?
            let attributes: [CFString: Any] = [
                kSecAttrKeyType: expectation.isEC ? kSecAttrKeyTypeECSECPrimeRandom : kSecAttrKeyTypeRSA,
                kSecAttrKeyClass: expectation.isPrivate ? kSecAttrKeyClassPrivate : kSecAttrKeyClassPublic,
            ]
            let keyData = try fixture(expectation.keyData)
            let key = try XCTUnwrap(SecKeyCreateWithData(keyData as CFData, attributes as CFDictionary, &error), expectation.name)
            XCTAssertEqual(SecKeyGetBlockSize(key), expectation.blockByteCount, expectation.name)
            let reported = try XCTUnwrap(SecKeyCopyAttributes(key) as? [String: Any], expectation.name)
            XCTAssertEqual(reported[kSecClass as String] as? String, kSecClassKey as String, expectation.name)
            XCTAssertEqual(reported[kSecAttrKeyType as String] as? String, (expectation.isEC ? kSecAttrKeyTypeECSECPrimeRandom : kSecAttrKeyTypeRSA) as String)
            XCTAssertEqual(reported[kSecAttrKeyClass as String] as? String, (expectation.isPrivate ? kSecAttrKeyClassPrivate : kSecAttrKeyClassPublic) as String)
            XCTAssertEqual(reported[kSecAttrKeySizeInBits as String] as? Int, expectation.bits, expectation.name)
            XCTAssertEqual(reported[kSecAttrEffectiveKeySize as String] as? Int, expectation.bits, expectation.name)
            let expectedFlags: [(CFString, Bool)] = [
                (kSecAttrCanDecrypt, expectation.canDecrypt), (kSecAttrCanEncrypt, expectation.canEncrypt),
                (kSecAttrCanDerive, expectation.canDerive), (kSecAttrCanSign, expectation.canSign),
                (kSecAttrCanVerify, expectation.canVerify), (kSecAttrCanWrap, expectation.canWrap),
                (kSecAttrCanUnwrap, expectation.isPrivate), (kSecAttrIsExtractable, true), (kSecAttrIsSensitive, false),
            ]
            for (name, expected) in expectedFlags {
                XCTAssertEqual(reported[name as String] as? Bool, expected, "\(expectation.name) \(name)")
            }
            XCTAssertEqual(reported[kSecValueData as String] as? Data, keyData, expectation.name)
            let publicRepresentation = try XCTUnwrap(
                SecKeyCopyExternalRepresentation(try XCTUnwrap(SecKeyCopyPublicKey(key)), &error) as Data?)
            XCTAssertEqual(publicRepresentation, try fixture(expectation.publicKeyData), expectation.name)
            XCTAssertEqual(
                (reported[kSecAttrApplicationLabel as String] as? Data)?.map { String(format: "%02x", $0) }.joined(),
                Self.publicKeyLabels[expectation.publicKeyData], expectation.name)
        }
    }

    func testTypeIDIsStable() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(SecKeyCreateRandomKey([kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048] as CFDictionary, &error))
        XCTAssertEqual(SecKeyGetTypeID(), SecKeyGetTypeID())
        XCTAssertNotEqual(SecKeyGetTypeID(), 0)
        _ = key
    }

    private static let hybridCases: [(String, SecKeyAlgorithm)] = [
        ("rsa1", .rsaEncryptionOAEPSHA1AESGCM), ("rsa224", .rsaEncryptionOAEPSHA224AESGCM),
        ("rsa256", .rsaEncryptionOAEPSHA256AESGCM), ("rsa384", .rsaEncryptionOAEPSHA384AESGCM),
        ("rsa512", .rsaEncryptionOAEPSHA512AESGCM),
    ]

    private static let gcmTagByteCount = 16

    func testHybridRSAEncryptionDecryptsCiphertextsFromSecurityFramework() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let plaintext = try fixture("hybrid-plaintext.bin")
        for (name, algorithm) in Self.hybridCases {
            let ciphertext = try fixture("key-a.hybrid-\(name).ciphertext")
            XCTAssertEqual(ciphertext.count, Self.modulusByteCount + plaintext.count + Self.gcmTagByteCount, name)
            XCTAssertEqual(SecKeyCreateDecryptedData(key, algorithm, ciphertext as CFData, &error) as Data?, plaintext, name)
        }
    }

    func testHybridRSAEncryptionRoundTripsAnyLength() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(key))
        let plaintext = try fixture("hybrid-plaintext.bin")
        for (name, algorithm) in Self.hybridCases {
            for message in [Data(), Data([0x01]), plaintext, plaintext + plaintext + plaintext] {
                let ciphertext = try XCTUnwrap(SecKeyCreateEncryptedData(publicKey, algorithm, message as CFData, &error) as Data?, name)
                XCTAssertEqual(ciphertext.count, Self.modulusByteCount + message.count + Self.gcmTagByteCount, name)
                XCTAssertEqual(SecKeyCreateDecryptedData(key, algorithm, ciphertext as CFData, &error) as Data?, message, name)
            }
        }
    }

    func testHybridRSAEncryptionRejectsTamperedAndTruncatedCiphertexts() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let ciphertext = try fixture("key-a.hybrid-rsa256.ciphertext")
        var tamperedBody = ciphertext
        tamperedBody[Self.modulusByteCount] ^= 0x01
        var tamperedTag = ciphertext
        tamperedTag[tamperedTag.count - 1] ^= 0x01
        var tamperedKey = ciphertext
        tamperedKey[0] ^= 0x01
        let rejected = [
            tamperedBody, tamperedTag, tamperedKey, Data(ciphertext.prefix(Self.modulusByteCount)),
            Data(ciphertext.prefix(Self.modulusByteCount - 1)), Data(),
        ]
        for (index, data) in rejected.enumerated() {
            error = nil
            XCTAssertNil(SecKeyCreateDecryptedData(key, .rsaEncryptionOAEPSHA256AESGCM, data as CFData, &error), "\(index)")
            XCTAssertEqual(CFErrorGetCode(try XCTUnwrap(error).takeRetainedValue()), Int(errSecParam), "\(index)")
        }
        error = nil
        XCTAssertNil(SecKeyCreateDecryptedData(key, .rsaEncryptionOAEPSHA1AESGCM, ciphertext as CFData, &error))
    }

    func testPKCS1DigestAlgorithmsSignDigestsOfAnyLengthLikeSecurityFramework() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let publicKeyDER = try fixture("key-a.public-pkcs1.der")
        let cases: [(String, SecKeyAlgorithm)] = [
            ("p256-10", .rsaSignatureDigestPKCS1v15SHA256), ("p256-40", .rsaSignatureDigestPKCS1v15SHA256),
            ("p1-32", .rsaSignatureDigestPKCS1v15SHA1), ("p224-5", .rsaSignatureDigestPKCS1v15SHA224),
            ("p224-28", .rsaSignatureDigestPKCS1v15SHA224),
        ]
        for (name, algorithm) in cases {
            let input = try fixture("key-a.digest-pkcs1-\(name).input")
            let expected = try fixture("key-a.digest-pkcs1-\(name).sig")
            XCTAssertEqual(SecKeyCreateSignature(key, algorithm, input as CFData, &error) as Data?, expected, name)
            XCTAssertTrue(verifies(keyDER: publicKeyDER, message: input, signature: expected, algorithm: algorithm), name)
            XCTAssertFalse(verifies(keyDER: publicKeyDER, message: input + Data([0x00]), signature: expected, algorithm: algorithm), name)
        }
    }

    func testPKCS1DigestAlgorithmsRefuseDigestsThatDoNotFitThePadding() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let tooLongByteCount = 245
        XCTAssertNil(SecKeyCreateSignature(key, .rsaSignatureDigestPKCS1v15SHA256, Data(repeating: 0x01, count: tooLongByteCount) as CFData, &error))
        XCTAssertEqual(CFErrorGetCode(try XCTUnwrap(error).takeRetainedValue()), Int(errSecParam))
    }

    private func recoveredBlock(_ signature: Data, publicKey: SecKey) throws -> Data {
        var error: Unmanaged<CFError>?
        return try XCTUnwrap(SecKeyCreateEncryptedData(publicKey, .rsaEncryptionRaw, signature as CFData, &error) as Data?)
    }

    func testPSSDigestsShorterThanTheHashAreEncodedWithATruncatedDigestHash() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(key))
        let encodedTrailer: UInt8 = 0xBC
        let topBit: UInt8 = 0x80
        let cases: [(SecKeyAlgorithm, Int)] = [
            (.rsaSignatureDigestPSSSHA1, 20), (.rsaSignatureDigestPSSSHA256, 32), (.rsaSignatureDigestPSSSHA512, 64),
        ]
        for (algorithm, hashByteCount) in cases {
            for length in [1, 10, hashByteCount - 1] {
                let digest = Data(repeating: 0x42, count: length)
                let first = try XCTUnwrap(SecKeyCreateSignature(key, algorithm, digest as CFData, &error) as Data?, "\(length)")
                let second = try XCTUnwrap(SecKeyCreateSignature(key, algorithm, digest as CFData, &error) as Data?, "\(length)")
                XCTAssertEqual(first.count, Self.modulusByteCount, "\(length)")
                XCTAssertNotEqual(first, second, "the salt is random: \(length)")
                let block = try recoveredBlock(first, publicKey: publicKey)
                XCTAssertEqual(block.last, encodedTrailer, "\(length)")
                XCTAssertEqual(block.first.map { $0 & topBit }, 0, "\(length)")
                error = nil
                XCTAssertFalse(verifies(keyDER: try fixture("key-a.public-pkcs1.der"), message: digest, signature: first, algorithm: algorithm), "\(length)")
            }
        }
    }

    func testPKCS1DecryptionOfAMalformedCiphertextSucceedsWithAStableMessage() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(privateKey(try fixture("key-a.private-pkcs1.der"), error: &error))
        let largestMessageByteCount = Self.modulusByteCount - 11
        for name in ["oaep1", "oaep256", "oaep512"] {
            let ciphertext = try fixture("key-a.encryption-\(name).ciphertext")
            let first = try XCTUnwrap(SecKeyCreateDecryptedData(key, .rsaEncryptionPKCS1, ciphertext as CFData, &error) as Data?, name)
            let second = try XCTUnwrap(SecKeyCreateDecryptedData(key, .rsaEncryptionPKCS1, ciphertext as CFData, &error) as Data?, name)
            XCTAssertEqual(first, second, name)
            XCTAssertLessThanOrEqual(first.count, largestMessageByteCount, name)
            XCTAssertNotEqual(first, Self.encryptedMessage, name)
        }
        let first = try XCTUnwrap(SecKeyCreateDecryptedData(key, .rsaEncryptionPKCS1, try fixture("key-a.encryption-oaep1.ciphertext") as CFData, &error) as Data?)
        let other = try XCTUnwrap(SecKeyCreateDecryptedData(key, .rsaEncryptionPKCS1, try fixture("key-a.encryption-oaep256.ciphertext") as CFData, &error) as Data?)
        XCTAssertNotEqual(first, other)
    }
}
