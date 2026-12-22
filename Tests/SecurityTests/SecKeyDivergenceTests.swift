import Foundation
import Security
import XCTest

final class SecKeyDivergenceTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures/\(name)")
        return try Data(contentsOf: url)
    }

    func testPSSDigestLongerThanTheHashIsRefusedWhereSecurityFrameworkSigns() throws {
        var error: Unmanaged<CFError>?
        let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPrivate]
        let key = try XCTUnwrap(SecKeyCreateWithData(try fixture("key-a.private-pkcs1.der") as CFData, attributes as CFDictionary, &error))
        let hashByteCount = 32
        for length in [hashByteCount + 1, hashByteCount + 8] {
            error = nil
            XCTAssertNil(SecKeyCreateSignature(key, .rsaSignatureDigestPSSSHA256, Data(repeating: 0x01, count: length) as CFData, &error), "\\(length)")
            XCTAssertEqual(CFErrorGetCode(try XCTUnwrap(error).takeRetainedValue()), Int(errSecParam), "\\(length)")
        }
    }
}
