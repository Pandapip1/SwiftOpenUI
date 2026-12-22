import CredentialStorage
import Foundation
import Security
import XCTest

/// Runs against a real Secret Service on the session bus; with none running
/// every test fails, since nothing was exercised.
final class SecretServiceTests: XCTestCase {
    private func uniqueService() -> String {
        "org.swiftopenui.secret-service-tests.\(UUID().uuidString.lowercased())"
    }

    private func save(_ vault: PlatformCredentialVault, accounts: [String]) throws {
        for account in accounts {
            try vault.save(SecureBytes(copyingUTF8: "secret-of-\(account)"), account: account)
            addTeardownBlock { try? vault.delete(account: account) }
        }
    }

    func testAccountsListsThisServicesItemsSorted() throws {
        let vault = PlatformCredentialVault(service: uniqueService())
        let other = PlatformCredentialVault(service: uniqueService())
        try save(vault, accounts: ["b", "c", "a"])
        try save(other, accounts: ["elsewhere"])

        XCTAssertEqual(try vault.accounts(), ["a", "b", "c"])
        XCTAssertEqual(try other.accounts(), ["elsewhere"])
    }

    func testAccountsOmitsProbeMarkerItems() throws {
        let service = uniqueService()
        let vault = PlatformCredentialVault(service: service)
        try save(vault, accounts: ["kept", "\(service).credential-storage-availability-probe.1"])

        XCTAssertEqual(try vault.accounts(), ["kept"])
    }

    func testAccountsIsEmptyForAServiceWithNoItems() throws {
        XCTAssertEqual(try PlatformCredentialVault(service: uniqueService()).accounts(), [])
    }

    func testAccountsFollowsSavesAndDeletes() throws {
        let vault = PlatformCredentialVault(service: uniqueService())
        try save(vault, accounts: ["a", "b"])
        try vault.delete(account: "a")

        XCTAssertEqual(try vault.accounts(), ["b"])
    }

    func testAccountsKeepsAccessGroupsApart() throws {
        let service = uniqueService()
        let first = PlatformCredentialVault(service: service, accessGroup: "group-one")
        let second = PlatformCredentialVault(service: service, accessGroup: "group-two")
        try save(first, accounts: ["x"])
        try save(second, accounts: ["y"])

        XCTAssertEqual(try first.accounts(), ["x"])
        XCTAssertEqual(try second.accounts(), ["y"])
    }

    func testAttributeQueryReturnsRowsWithoutTheSecret() throws {
        let service = uniqueService()
        try save(PlatformCredentialVault(service: service, accessGroup: "group"), accounts: ["a"])
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecReturnAttributes: true,
            kSecMatchLimit: kSecMatchLimitAll,
        ]
        var result: CFTypeRef?
        XCTAssertEqual(SecItemCopyMatching(query as CFDictionary, &result), errSecSuccess)
        let rows = try XCTUnwrap(result as? [[String: Any]])
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?[kSecAttrAccount] as? String, "a")
        XCTAssertEqual(rows.first?[kSecAttrService] as? String, service)
        XCTAssertEqual(rows.first?[kSecAttrAccessGroup] as? String, "group")
        XCTAssertNil(rows.first?[kSecValueData])
    }

    func testAttributeQueryForOneItemReturnsADictionary() throws {
        let service = uniqueService()
        try save(PlatformCredentialVault(service: service), accounts: ["a"])
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: "a",
            kSecReturnAttributes: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        XCTAssertEqual(SecItemCopyMatching(query as CFDictionary, &result), errSecSuccess)
        XCTAssertEqual((result as? [String: Any])?[kSecAttrAccount] as? String, "a")
    }

    func testAttributeQueryWithoutMatchesIsNotFound() {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: uniqueService(),
            kSecReturnAttributes: true,
            kSecMatchLimit: kSecMatchLimitAll,
        ]
        var result: CFTypeRef?
        XCTAssertEqual(SecItemCopyMatching(query as CFDictionary, &result), errSecItemNotFound)
        XCTAssertNil(result)
    }

    func testSecretsStillRoundTrip() throws {
        let vault = PlatformCredentialVault(service: uniqueService())
        try save(vault, accounts: ["a"])
        XCTAssertEqual(try vault.load(account: "a")?.unsafeUnprotectedString(), "secret-of-a")
    }
}
