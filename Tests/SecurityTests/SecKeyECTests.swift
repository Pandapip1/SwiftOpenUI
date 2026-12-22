import Foundation
import Security
import XCTest

final class SecKeyECTests: XCTestCase {
    private struct Curve {
        let bits: Int
        let privateByteCount: Int
        let publicByteCount: Int
        let sharedSecretByteCount: Int

        init(bits: Int) {
            self.bits = bits
            let coordinateByteCount = (bits + UInt8.bitWidth - 1) / UInt8.bitWidth
            publicByteCount = 1 + 2 * coordinateByteCount
            privateByteCount = publicByteCount + coordinateByteCount
            sharedSecretByteCount = coordinateByteCount
        }
    }

    private static let p256 = Curve(bits: 256)

    private static let curves = [Curve(bits: 192), Curve(bits: 256), Curve(bits: 384), Curve(bits: 521)]

    private struct Hashed {
        let name: String
        let digestMessage: SecKeyAlgorithm
        let digestOnly: SecKeyAlgorithm
        let x963Standard: SecKeyAlgorithm
        let x963Cofactor: SecKeyAlgorithm
    }

    private static let hashes = [
        Hashed(name: "sha1", digestMessage: .ecdsaSignatureMessageX962SHA1, digestOnly: .ecdsaSignatureDigestX962SHA1,
               x963Standard: .ecdhKeyExchangeStandardX963SHA1, x963Cofactor: .ecdhKeyExchangeCofactorX963SHA1),
        Hashed(name: "sha224", digestMessage: .ecdsaSignatureMessageX962SHA224, digestOnly: .ecdsaSignatureDigestX962SHA224,
               x963Standard: .ecdhKeyExchangeStandardX963SHA224, x963Cofactor: .ecdhKeyExchangeCofactorX963SHA224),
        Hashed(name: "sha256", digestMessage: .ecdsaSignatureMessageX962SHA256, digestOnly: .ecdsaSignatureDigestX962SHA256,
               x963Standard: .ecdhKeyExchangeStandardX963SHA256, x963Cofactor: .ecdhKeyExchangeCofactorX963SHA256),
        Hashed(name: "sha384", digestMessage: .ecdsaSignatureMessageX962SHA384, digestOnly: .ecdsaSignatureDigestX962SHA384,
               x963Standard: .ecdhKeyExchangeStandardX963SHA384, x963Cofactor: .ecdhKeyExchangeCofactorX963SHA384),
        Hashed(name: "sha512", digestMessage: .ecdsaSignatureMessageX962SHA512, digestOnly: .ecdsaSignatureDigestX962SHA512,
               x963Standard: .ecdhKeyExchangeStandardX963SHA512, x963Cofactor: .ecdhKeyExchangeCofactorX963SHA512),
    ]

    private static let derivedKeyByteCount = 48

    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures/\(name)")
        return try Data(contentsOf: url)
    }

    private func key(_ data: Data, isPrivate: Bool, error: inout Unmanaged<CFError>?) -> SecKey? {
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass: isPrivate ? kSecAttrKeyClassPrivate : kSecAttrKeyClassPublic,
        ]
        return SecKeyCreateWithData(data as CFData, attributes as CFDictionary, &error)
    }

    private func code(_ error: Unmanaged<CFError>?) throws -> Int {
        CFErrorGetCode(try XCTUnwrap(error).takeRetainedValue())
    }

    func testRandomKeysHaveX963Representations() throws {
        for curve in Self.curves {
            var error: Unmanaged<CFError>?
            let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeySizeInBits: curve.bits]
            let privateKey = try XCTUnwrap(SecKeyCreateRandomKey(attributes as CFDictionary, &error), "\(curve.bits)")
            let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(privateKey))
            let privateData = try XCTUnwrap(SecKeyCopyExternalRepresentation(privateKey, &error) as Data?)
            let publicData = try XCTUnwrap(SecKeyCopyExternalRepresentation(publicKey, &error) as Data?)
            XCTAssertEqual(privateData.count, curve.privateByteCount)
            XCTAssertEqual(publicData.count, curve.publicByteCount)
            XCTAssertEqual(privateData.first, 0x04)
            XCTAssertEqual(privateData.prefix(curve.publicByteCount), publicData)
            XCTAssertNotNil(key(privateData, isPrivate: true, error: &error))
            XCTAssertNotNil(key(publicData, isPrivate: false, error: &error))
        }
    }

    func testRandomKeysOnlyComeInTheNISTSizes() throws {
        for bits in [224, 512, 2048] {
            var error: Unmanaged<CFError>?
            let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeySizeInBits: bits]
            XCTAssertNil(SecKeyCreateRandomKey(attributes as CFDictionary, &error), "\(bits)")
            XCTAssertEqual(try code(error), Int(errSecParam), "\(bits)")
        }
    }

    func testBlockSizeDependsOnHowTheKeyWasMade() throws {
        let largestSignatureByteCounts = [192: 56, 256: 72, 384: 104, 521: 141]
        for curve in Self.curves {
            var error: Unmanaged<CFError>?
            let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeySizeInBits: curve.bits]
            let generated = try XCTUnwrap(SecKeyCreateRandomKey(attributes as CFDictionary, &error))
            let imported = try XCTUnwrap(key(try fixture("ec-\(curve.bits).private"), isPrivate: true, error: &error))
            XCTAssertEqual(SecKeyGetBlockSize(generated), largestSignatureByteCounts[curve.bits], "\(curve.bits)")
            XCTAssertEqual(SecKeyGetBlockSize(try XCTUnwrap(SecKeyCopyPublicKey(generated))), largestSignatureByteCounts[curve.bits], "\(curve.bits)")
            XCTAssertEqual(SecKeyGetBlockSize(imported), curve.sharedSecretByteCount, "\(curve.bits)")
            XCTAssertEqual(SecKeyGetBlockSize(try XCTUnwrap(SecKeyCopyPublicKey(imported))), curve.sharedSecretByteCount, "\(curve.bits)")
            let reimported = try XCTUnwrap(key(try XCTUnwrap(SecKeyCopyExternalRepresentation(generated, &error) as Data?), isPrivate: true, error: &error))
            XCTAssertEqual(SecKeyGetBlockSize(reimported), curve.sharedSecretByteCount, "\(curve.bits)")
        }
    }

    func testRSABlockSizeIsTheModulusWhateverTheOrigin() throws {
        var error: Unmanaged<CFError>?
        let generated = try XCTUnwrap(SecKeyCreateRandomKey([kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048] as CFDictionary, &error))
        XCTAssertEqual(SecKeyGetBlockSize(generated), 256)
        XCTAssertEqual(SecKeyGetBlockSize(try XCTUnwrap(SecKeyCopyPublicKey(generated))), 256)
    }

    func testRandomKeyOfSizeZeroIsP256() throws {
        var error: Unmanaged<CFError>?
        let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeySizeInBits: 0]
        let key = try XCTUnwrap(SecKeyCreateRandomKey(attributes as CFDictionary, &error))
        XCTAssertEqual((SecKeyCopyAttributes(key) as? [String: Any])?[kSecAttrKeySizeInBits as String] as? Int, Self.p256.bits)
    }

    func testKeyDataMustBeExactUncompressedX963() throws {
        for curve in Self.curves {
            let privateData = try fixture("ec-\(curve.bits).private")
            let publicData = try fixture("ec-\(curve.bits).public")
            var error: Unmanaged<CFError>?
            XCTAssertNotNil(key(privateData, isPrivate: true, error: &error))
            XCTAssertNotNil(key(publicData, isPrivate: false, error: &error))
            let coordinateByteCount = (publicData.count - 1) / 2
            var offCurve = publicData
            offCurve[offCurve.count - 1] ^= 0x01
            let compressed = Data([publicData.last! & 1 == 0 ? 0x02 : 0x03]) + publicData.dropFirst().prefix(coordinateByteCount)
            let rejected: [(String, Data, Bool)] = [
                ("public as private", publicData, true),
                ("private as public", privateData, false),
                ("trailing byte", publicData + Data([0x00]), false),
                ("truncated", Data(publicData.dropLast()), false),
                ("compressed", compressed, false),
                ("without 04", Data(publicData.dropFirst()), false),
                ("off curve", offCurve, false),
            ]
            for (name, data, isPrivate) in rejected {
                error = nil
                XCTAssertNil(key(data, isPrivate: isPrivate, error: &error), "\(curve.bits) \(name)")
                XCTAssertEqual(try code(error), Int(errSecParam), "\(curve.bits) \(name)")
            }
        }
    }

    func testVerifiesSignaturesFromOpenSSL() throws {
        let message = try fixture("message.txt")
        for curve in Self.curves {
            var error: Unmanaged<CFError>?
            let publicKey = try XCTUnwrap(key(try fixture("ec-\(curve.bits).public"), isPrivate: false, error: &error))
            for hashed in Self.hashes {
                let digest = try fixture("message.\(hashed.name).digest")
                let der = try fixture("ec-\(curve.bits).\(hashed.name).der.sig")
                let raw = try fixture("ec-\(curve.bits).\(hashed.name).raw.sig")
                let label = "\(curve.bits) \(hashed.name)"
                XCTAssertTrue(SecKeyVerifySignature(publicKey, hashed.digestMessage, message as CFData, der as CFData, &error), label)
                XCTAssertTrue(SecKeyVerifySignature(publicKey, hashed.digestOnly, digest as CFData, der as CFData, &error), label)
                XCTAssertTrue(SecKeyVerifySignature(publicKey, .ecdsaSignatureDigestX962, digest as CFData, der as CFData, &error), label)
                XCTAssertTrue(SecKeyVerifySignature(publicKey, .ecdsaSignatureRFC4754, digest as CFData, raw as CFData, &error), label)
                error = nil
                XCTAssertFalse(SecKeyVerifySignature(publicKey, hashed.digestMessage, (message + Data([0x00])) as CFData, der as CFData, &error), label)
                XCTAssertEqual(try code(error), Int(errSecVerifyFailed), label)
                error = nil
                XCTAssertFalse(SecKeyVerifySignature(publicKey, .ecdsaSignatureRFC4754, digest as CFData, der as CFData, &error), label)
                XCTAssertFalse(SecKeyVerifySignature(publicKey, hashed.digestMessage, message as CFData, raw as CFData, &error), label)
                error = nil
            }
        }
    }

    func testSignaturesVerifyForEveryAlgorithm() throws {
        let message = try fixture("message.txt")
        for curve in Self.curves {
            var error: Unmanaged<CFError>?
            let privateKey = try XCTUnwrap(key(try fixture("ec-\(curve.bits).private"), isPrivate: true, error: &error))
            let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(privateKey))
            for hashed in Self.hashes {
                let digest = try fixture("message.\(hashed.name).digest")
                let label = "\(curve.bits) \(hashed.name)"
                let fromMessage = try XCTUnwrap(SecKeyCreateSignature(privateKey, hashed.digestMessage, message as CFData, &error) as Data?, label)
                let fromDigest = try XCTUnwrap(SecKeyCreateSignature(privateKey, hashed.digestOnly, digest as CFData, &error) as Data?, label)
                XCTAssertNotEqual(fromMessage, fromDigest, "ECDSA signatures are randomised: \(label)")
                XCTAssertTrue(SecKeyVerifySignature(publicKey, hashed.digestMessage, message as CFData, fromMessage as CFData, &error), label)
                XCTAssertTrue(SecKeyVerifySignature(publicKey, hashed.digestMessage, message as CFData, fromDigest as CFData, &error), label)
                let raw = try XCTUnwrap(SecKeyCreateSignature(privateKey, .ecdsaSignatureRFC4754, digest as CFData, &error) as Data?, label)
                XCTAssertEqual(raw.count, 2 * curve.sharedSecretByteCount, label)
                XCTAssertTrue(SecKeyVerifySignature(publicKey, .ecdsaSignatureRFC4754, digest as CFData, raw as CFData, &error), label)
            }
        }
    }

    func testSignatureAlgorithmsFollowKeyClass() throws {
        var error: Unmanaged<CFError>?
        let privateKey = try XCTUnwrap(key(try fixture("ec-256.private"), isPrivate: true, error: &error))
        let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(privateKey))
        for hashed in Self.hashes {
            XCTAssertTrue(SecKeyIsAlgorithmSupported(privateKey, .sign, hashed.digestMessage), hashed.name)
            XCTAssertTrue(SecKeyIsAlgorithmSupported(publicKey, .verify, hashed.digestMessage), hashed.name)
            XCTAssertFalse(SecKeyIsAlgorithmSupported(publicKey, .sign, hashed.digestMessage), hashed.name)
            XCTAssertFalse(SecKeyIsAlgorithmSupported(privateKey, .sign, .rsaSignatureMessagePKCS1v15SHA256), hashed.name)
        }
        XCTAssertNil(SecKeyCreateSignature(publicKey, .ecdsaSignatureMessageX962SHA256, try fixture("message.txt") as CFData, &error))
        XCTAssertEqual(try code(error), Int(errSecParam))
    }

    func testKeyExchangeWithoutKDFReturnsTheSharedSecret() throws {
        for curve in Self.curves {
            var error: Unmanaged<CFError>?
            let privateKey = try XCTUnwrap(key(try fixture("ec-\(curve.bits).private"), isPrivate: true, error: &error))
            let peer = try XCTUnwrap(key(try fixture("ec-\(curve.bits).peer-public"), isPrivate: false, error: &error))
            let expected = try fixture("ec-\(curve.bits).ecdh")
            XCTAssertEqual(expected.count, curve.sharedSecretByteCount)
            for algorithm in [SecKeyAlgorithm.ecdhKeyExchangeStandard, .ecdhKeyExchangeCofactor] {
                for parameters: [String: Any] in [[:], [SecKeyKeyExchangeParameter.requestedSize.rawValue as String: 7]] {
                    XCTAssertEqual(
                        SecKeyCopyKeyExchangeResult(privateKey, algorithm, peer, parameters as CFDictionary, &error) as Data?,
                        expected, "\(curve.bits)"
                    )
                }
            }
        }
    }

    func testKeyExchangeWithX963KDFDerivesTheRequestedBytes() throws {
        let info = try fixture("ec-sharedinfo.bin")
        let parameters: [String: Any] = [
            SecKeyKeyExchangeParameter.requestedSize.rawValue as String: Self.derivedKeyByteCount,
            SecKeyKeyExchangeParameter.sharedInfo.rawValue as String: info,
        ]
        for curve in Self.curves {
            var error: Unmanaged<CFError>?
            let privateKey = try XCTUnwrap(key(try fixture("ec-\(curve.bits).private"), isPrivate: true, error: &error))
            let peer = try XCTUnwrap(key(try fixture("ec-\(curve.bits).peer-public"), isPrivate: false, error: &error))
            for hashed in Self.hashes {
                let expected = try fixture("ec-\(curve.bits).x963-\(hashed.name).kdf")
                for algorithm in [hashed.x963Standard, hashed.x963Cofactor] {
                    XCTAssertEqual(
                        SecKeyCopyKeyExchangeResult(privateKey, algorithm, peer, parameters as CFDictionary, &error) as Data?,
                        expected, "\(curve.bits) \(hashed.name)"
                    )
                }
            }
        }
    }

    func testX963KDFNeedsAPositiveRequestedSize() throws {
        var error: Unmanaged<CFError>?
        let privateKey = try XCTUnwrap(key(try fixture("ec-256.private"), isPrivate: true, error: &error))
        let peer = try XCTUnwrap(key(try fixture("ec-256.peer-public"), isPrivate: false, error: &error))
        let requestedSize = SecKeyKeyExchangeParameter.requestedSize.rawValue as String
        let sharedInfo = SecKeyKeyExchangeParameter.sharedInfo.rawValue as String
        let rejected: [[String: Any]] = [[:], [requestedSize: 0], [sharedInfo: Data([0x01])]]
        for parameters in rejected {
            error = nil
            XCTAssertNil(SecKeyCopyKeyExchangeResult(privateKey, .ecdhKeyExchangeStandardX963SHA256, peer, parameters as CFDictionary, &error))
            XCTAssertEqual(try code(error), Int(errSecParam))
        }
    }

    func testKeyExchangeNeedsMatchingCurvesAndAPrivateKey() throws {
        var error: Unmanaged<CFError>?
        let privateKey = try XCTUnwrap(key(try fixture("ec-256.private"), isPrivate: true, error: &error))
        let otherCurve = try XCTUnwrap(key(try fixture("ec-384.peer-public"), isPrivate: false, error: &error))
        let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(privateKey))
        XCTAssertNil(SecKeyCopyKeyExchangeResult(privateKey, .ecdhKeyExchangeStandard, otherCurve, [:] as CFDictionary, &error))
        XCTAssertEqual(try code(error), Int(errSecDecode))
        error = nil
        XCTAssertNil(SecKeyCopyKeyExchangeResult(publicKey, .ecdhKeyExchangeStandard, publicKey, [:] as CFDictionary, &error))
        XCTAssertEqual(try code(error), Int(errSecParam))
        XCTAssertTrue(SecKeyIsAlgorithmSupported(privateKey, .keyExchange, .ecdhKeyExchangeStandard))
        XCTAssertFalse(SecKeyIsAlgorithmSupported(publicKey, .keyExchange, .ecdhKeyExchangeStandard))
    }

    func testRFC4754VariantsHashMessagesOrTakeDigests() throws {
        let message = try fixture("message.txt")
        let variants: [(String, SecKeyAlgorithm, SecKeyAlgorithm)] = [
            ("sha1", .ecdsaSignatureMessageRFC4754SHA1, .ecdsaSignatureDigestRFC4754SHA1),
            ("sha224", .ecdsaSignatureMessageRFC4754SHA224, .ecdsaSignatureDigestRFC4754SHA224),
            ("sha256", .ecdsaSignatureMessageRFC4754SHA256, .ecdsaSignatureDigestRFC4754SHA256),
            ("sha384", .ecdsaSignatureMessageRFC4754SHA384, .ecdsaSignatureDigestRFC4754SHA384),
            ("sha512", .ecdsaSignatureMessageRFC4754SHA512, .ecdsaSignatureDigestRFC4754SHA512),
        ]
        for curve in Self.curves {
            var error: Unmanaged<CFError>?
            let privateKey = try XCTUnwrap(key(try fixture("ec-\(curve.bits).private"), isPrivate: true, error: &error))
            let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(privateKey))
            for (name, ofMessage, ofDigest) in variants {
                let raw = try fixture("ec-\(curve.bits).\(name).raw.sig")
                let digest = try fixture("message.\(name).digest")
                let label = "\(curve.bits) \(name)"
                XCTAssertTrue(SecKeyVerifySignature(publicKey, ofMessage, message as CFData, raw as CFData, &error), label)
                XCTAssertTrue(SecKeyVerifySignature(publicKey, ofDigest, digest as CFData, raw as CFData, &error), label)
                XCTAssertTrue(SecKeyVerifySignature(publicKey, .ecdsaSignatureDigestRFC4754, digest as CFData, raw as CFData, &error), label)
                let signed = try XCTUnwrap(SecKeyCreateSignature(privateKey, ofMessage, message as CFData, &error) as Data?, label)
                XCTAssertEqual(signed.count, 2 * curve.sharedSecretByteCount, label)
                XCTAssertTrue(SecKeyVerifySignature(publicKey, ofDigest, digest as CFData, signed as CFData, &error), label)
                XCTAssertTrue(SecKeyIsAlgorithmSupported(privateKey, .sign, ofMessage), label)
            }
        }
    }

    private struct ECIESCase {
        let name: String
        let algorithm: SecKeyAlgorithm
        let isLegacy: Bool
    }

    private static let eciesCases = [
        ECIESCase(name: "sstd1", algorithm: .eciesEncryptionStandardX963SHA1AESGCM, isLegacy: true),
        ECIESCase(name: "sstd256", algorithm: .eciesEncryptionStandardX963SHA256AESGCM, isLegacy: true),
        ECIESCase(name: "sstd512", algorithm: .eciesEncryptionStandardX963SHA512AESGCM, isLegacy: true),
        ECIESCase(name: "scof256", algorithm: .eciesEncryptionCofactorX963SHA256AESGCM, isLegacy: true),
        ECIESCase(name: "svar224", algorithm: .eciesEncryptionStandardVariableIVX963SHA224AESGCM, isLegacy: false),
        ECIESCase(name: "svar256", algorithm: .eciesEncryptionStandardVariableIVX963SHA256AESGCM, isLegacy: false),
        ECIESCase(name: "svar384", algorithm: .eciesEncryptionStandardVariableIVX963SHA384AESGCM, isLegacy: false),
        ECIESCase(name: "svar512", algorithm: .eciesEncryptionStandardVariableIVX963SHA512AESGCM, isLegacy: false),
        ECIESCase(name: "cvar256", algorithm: .eciesEncryptionCofactorVariableIVX963SHA256AESGCM, isLegacy: false),
    ]

    private static let gcmTagByteCount = 16

    func testECIESDecryptsCiphertextsFromSecurityFramework() throws {
        let plaintext = try fixture("hybrid-plaintext.bin")
        for curve in Self.curves {
            var error: Unmanaged<CFError>?
            let privateKey = try XCTUnwrap(key(try fixture("ec-\(curve.bits).private"), isPrivate: true, error: &error))
            for ecies in Self.eciesCases {
                let ciphertext = try fixture("ec-\(curve.bits).ecies-\(ecies.name).ciphertext")
                let label = "\(curve.bits) \(ecies.name)"
                XCTAssertEqual(ciphertext.count, curve.publicByteCount + plaintext.count + Self.gcmTagByteCount, label)
                XCTAssertEqual(SecKeyCreateDecryptedData(privateKey, ecies.algorithm, ciphertext as CFData, &error) as Data?, plaintext, label)
            }
        }
    }

    func testECIESRoundTripsAnyLengthWithFreshEphemeralKeys() throws {
        let plaintext = try fixture("hybrid-plaintext.bin")
        for curve in Self.curves {
            var error: Unmanaged<CFError>?
            let privateKey = try XCTUnwrap(key(try fixture("ec-\(curve.bits).private"), isPrivate: true, error: &error))
            let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(privateKey))
            for ecies in Self.eciesCases {
                let label = "\(curve.bits) \(ecies.name)"
                var seen: Set<Data> = []
                for message in [Data(), Data([0x01]), plaintext] {
                    let ciphertext = try XCTUnwrap(SecKeyCreateEncryptedData(publicKey, ecies.algorithm, message as CFData, &error) as Data?, label)
                    XCTAssertEqual(ciphertext.count, curve.publicByteCount + message.count + Self.gcmTagByteCount, label)
                    seen.insert(ciphertext.prefix(curve.publicByteCount))
                    XCTAssertEqual(SecKeyCreateDecryptedData(privateKey, ecies.algorithm, ciphertext as CFData, &error) as Data?, message, label)
                }
                XCTAssertEqual(seen.count, 3, "ephemeral keys differ: \(label)")
            }
        }
    }

    func testECIESRejectsTamperedWrongKeyAndTruncatedCiphertexts() throws {
        var error: Unmanaged<CFError>?
        let privateKey = try XCTUnwrap(key(try fixture("ec-256.private"), isPrivate: true, error: &error))
        let otherCurve = try XCTUnwrap(key(try fixture("ec-384.private"), isPrivate: true, error: &error))
        let ciphertext = try fixture("ec-256.ecies-svar256.ciphertext")
        var tamperedBody = ciphertext
        tamperedBody[Self.p256.publicByteCount] ^= 0x01
        var tamperedTag = ciphertext
        tamperedTag[tamperedTag.count - 1] ^= 0x01
        var tamperedKey = ciphertext
        tamperedKey[1] ^= 0x01
        let rejected = [tamperedBody, tamperedTag, tamperedKey, Data(ciphertext.prefix(Self.p256.publicByteCount)), Data()]
        for (index, data) in rejected.enumerated() {
            error = nil
            XCTAssertNil(SecKeyCreateDecryptedData(privateKey, .eciesEncryptionStandardVariableIVX963SHA256AESGCM, data as CFData, &error), "\(index)")
            XCTAssertEqual(CFErrorGetCode(try XCTUnwrap(error).takeRetainedValue()), Int(errSecParam), "\(index)")
        }
        error = nil
        XCTAssertNil(SecKeyCreateDecryptedData(privateKey, .eciesEncryptionStandardX963SHA256AESGCM, ciphertext as CFData, &error))
        XCTAssertNil(SecKeyCreateDecryptedData(otherCurve, .eciesEncryptionStandardVariableIVX963SHA256AESGCM, ciphertext as CFData, &error))
        XCTAssertTrue(SecKeyIsAlgorithmSupported(try XCTUnwrap(SecKeyCopyPublicKey(privateKey)), .encrypt, .eciesEncryptionStandardX963SHA256AESGCM))
        XCTAssertTrue(SecKeyIsAlgorithmSupported(privateKey, .decrypt, .eciesEncryptionStandardX963SHA256AESGCM))
    }
}
