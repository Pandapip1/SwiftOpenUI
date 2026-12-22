import Foundation
import Security
import XCTest

final class SecKeyGeneratePairTests: XCTestCase {
    private static let message: [UInt8] = (1...32).map { $0 }
    private static let bufferByteCount = 512

    func testGeneratePairReturnsMatchingKeys() throws {
        var publicKey: SecKey?
        var privateKey: SecKey?
        let parameters: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeySizeInBits: 256]
        XCTAssertEqual(SecKeyGeneratePair(parameters as CFDictionary, &publicKey, &privateKey), errSecSuccess)

        var signature = [UInt8](repeating: 0, count: Self.bufferByteCount)
        var length = signature.count
        XCTAssertEqual(SecKeyRawSign(try XCTUnwrap(privateKey), .PKCS1, Self.message, Self.message.count, &signature, &length), errSecSuccess)
        XCTAssertEqual(SecKeyRawVerify(try XCTUnwrap(publicKey), .PKCS1, Self.message, Self.message.count, signature, length), errSecSuccess)
    }

    func testGeneratePairRefusesUnsupportedParameters() {
        var publicKey: SecKey?
        var privateKey: SecKey?
        let unsupported: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeySizeInBits: 224]
        XCTAssertEqual(SecKeyGeneratePair(unsupported as CFDictionary, &publicKey, &privateKey), errSecParam)
        XCTAssertNil(publicKey)
        XCTAssertNil(privateKey)
    }
}
