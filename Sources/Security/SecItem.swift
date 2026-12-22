import CSecret
import CSodium
import Foundation
import SecureMemory

// The Core Foundation types Security's API is written in, as the Swift types
// they bridge to on Apple platforms. Swift's Foundation on Linux does not
// bridge Swift and Core Foundation types (`"x" as CFString` doesn't compile),
// so callers shared with Apple platforms (`query as CFDictionary`,
// `item as? Data`) compile here against these instead.
public typealias CFString = String
public typealias CFData = Data
public typealias CFDictionary = [CFString: Any]
public typealias CFTypeRef = AnyObject

public typealias OSStatus = Int32

public let errSecSuccess: OSStatus = 0
public let errSecUnimplemented: OSStatus = -4
public let errSecParam: OSStatus = -50
public let errSecDuplicateItem: OSStatus = -25299
public let errSecItemNotFound: OSStatus = -25300
public let errSecDecode: OSStatus = -26275

public let kSecClass = "class" as CFString
public let kSecClassGenericPassword = "genp" as CFString
public let kSecAttrService = "svce" as CFString
public let kSecAttrAccount = "acct" as CFString
public let kSecAttrAccessGroup = "agrp" as CFString
public let kSecAttrLabel = "labl" as CFString
public let kSecValueData = "v_Data" as CFString
public let kSecReturnData = "r_Data" as CFString
public let kSecReturnAttributes = "r_Attributes" as CFString
public let kSecMatchLimit = "m_Limit" as CFString
public let kSecMatchLimitOne = "m_LimitOne" as CFString
public let kSecMatchLimitAll = "m_LimitAll" as CFString
public let kSecAttrAccessible = "pdmn" as CFString
public let kSecAttrAccessibleAfterFirstUnlock = "ak" as CFString
public let kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly = "akpu" as CFString
public let kSecAttrAccessibleWhenUnlocked = "ck" as CFString
public let kSecAttrAccessibleWhenUnlockedThisDeviceOnly = "cku" as CFString
public let kSecUseDataProtectionKeychain = "u_DPK" as CFString

private struct Query {
    let service: String
    let account: String
    let accessGroup: String
    let label: String
    let secret: SecureBytes?

    init?(_ values: CFDictionary) {
        guard (values[kSecClass] as? String) == kSecClassGenericPassword,
              let service = values[kSecAttrService] as? String,
              let account = values[kSecAttrAccount] as? String else { return nil }
        self.service = service
        self.account = account
        accessGroup = values[kSecAttrAccessGroup] as? String ?? ""
        label = values[kSecAttrLabel] as? String ?? service
        secret = values[kSecValueData] as? SecureBytes
    }
}

private struct AttributeFilter {
    let service: String
    let account: String?
    let accessGroup: String?

    init?(_ values: CFDictionary) {
        guard (values[kSecClass] as? String) == kSecClassGenericPassword,
              let service = values[kSecAttrService] as? String else { return nil }
        self.service = service
        account = values[kSecAttrAccount] as? String
        accessGroup = values[kSecAttrAccessGroup] as? String
    }
}

// Unlike Apple's Security framework, this stand-in exchanges secret values as
// `SecureBytes`, never `Data`: `kSecValueData` must hold a `SecureBytes`, and
// `SecItemCopyMatching` returns one. Secret Service stores a base64 string,
// which is encoded and decoded here between libsecret's own non-pageable
// memory and libsodium allocations, without a Swift `String` or `Data` copy.

@discardableResult
public func SecItemAdd(_ attributes: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
    guard let query = Query(attributes), let secret = query.secret else { return errSecParam }
    if lookup(query) != nil { return errSecDuplicateItem }
    return store(query, secret: secret)
}

@discardableResult
public func SecItemUpdate(_ query: CFDictionary, _ attributesToUpdate: CFDictionary) -> OSStatus {
    guard let item = Query(query) else { return errSecParam }
    guard lookup(item) != nil else { return errSecItemNotFound }
    guard let secret = attributesToUpdate[kSecValueData] as? SecureBytes else { return errSecParam }
    return store(item, secret: secret)
}

@discardableResult
public func SecItemCopyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
    let returnsAttributes = query[kSecReturnAttributes] as? Bool == true
    let returnsData = query[kSecReturnData] as? Bool == true
    let returnsAll = (query[kSecMatchLimit] as? String) == kSecMatchLimitAll
    if returnsAttributes || (returnsData && returnsAll) {
        return copyList(query, returnsAttributes: returnsAttributes, returnsData: returnsData,
                        returnsAll: returnsAll, result)
    }
    guard let item = Query(query) else { return errSecParam }
    guard let secret = lookup(item) else { return errSecItemNotFound }
    result?.pointee = secret
    return errSecSuccess
}

/// Secret Service search returns each item's attributes and label without
/// decrypting its secret, and a locked collection is listed without being
/// unlocked, so no prompt appears. Secrets are loaded, unlocking the
/// collection as Secret Service requires, only when the query asks for data.
/// Result shapes are Apple's: one item is a dictionary or a secret,
/// `kSecMatchLimitAll` an array of them; attributes with data put the secret
/// under `kSecValueData`.
private func copyList(
    _ query: CFDictionary, returnsAttributes: Bool, returnsData: Bool, returnsAll: Bool,
    _ result: UnsafeMutablePointer<CFTypeRef?>?
) -> OSStatus {
    guard let filter = AttributeFilter(query) else { return errSecParam }
    var error: UnsafeMutablePointer<GError>?
    let items = swift_openui_secret_list(
        filter.service, filter.account, filter.accessGroup, returnsData ? 1 : 0, &error
    )
    if let error {
        g_error_free(error)
        return errSecUnimplemented
    }
    defer { swift_openui_secret_list_free(items) }
    var elements: [Any] = []
    var node = items
    while let current = node {
        let item = current.pointee.data.assumingMemoryBound(to: SecretItem.self)
        var secret: SecureBytes?
        if returnsData {
            guard let loaded = loadedSecret(of: item) else { return errSecDecode }
            secret = loaded
        }
        switch (returnsAttributes, secret) {
        case let (true, secret):
            var row = attributes(of: item)
            row[kSecValueData] = secret
            elements.append(row)
        case let (false, secret?):
            elements.append(secret)
        case (false, nil):
            break
        }
        node = current.pointee.next
    }
    guard let first = elements.first else { return errSecItemNotFound }
    if returnsAll {
        result?.pointee = NSArray(array: elements)
    } else if let row = first as? [String: Any] {
        result?.pointee = NSDictionary(dictionary: row)
    } else {
        result?.pointee = first as? SecureBytes
    }
    return errSecSuccess
}

private func loadedSecret(of item: UnsafeMutablePointer<SecretItem>) -> SecureBytes? {
    guard let value = swift_openui_secret_item_secret(item) else { return nil }
    // secret_value_unref wipes the value before freeing it.
    defer { secret_value_unref(value) }
    var length = 0
    guard let text = secret_value_get(value, &length) else { return nil }
    return decodeBase64(text, length: length)
}

private func attributes(of item: UnsafeMutablePointer<SecretItem>) -> [String: Any] {
    func text(_ pointer: UnsafeMutablePointer<CChar>?) -> String? {
        guard let pointer else { return nil }
        defer { g_free(pointer) }
        return String(cString: pointer)
    }
    var row: [String: Any] = [kSecClass: kSecClassGenericPassword]
    row[kSecAttrService] = text(swift_openui_secret_item_attribute(item, "service"))
    row[kSecAttrAccount] = text(swift_openui_secret_item_attribute(item, "account"))
    if let group = text(swift_openui_secret_item_attribute(item, "access-group")), !group.isEmpty {
        row[kSecAttrAccessGroup] = group
    }
    row[kSecAttrLabel] = text(swift_openui_secret_item_label(item))
    return row
}

@discardableResult
public func SecItemDelete(_ query: CFDictionary) -> OSStatus {
    guard let item = Query(query) else { return errSecParam }
    guard lookup(item) != nil else { return errSecItemNotFound }
    var error: UnsafeMutablePointer<GError>?
    let cleared = swift_openui_secret_clear(item.service, item.account, item.accessGroup, &error)
    if let error { g_error_free(error) }
    return cleared != 0 ? errSecSuccess : errSecItemNotFound
}

private struct Base64DecodingFailed: Error {}
private struct Base64EncodingFailed: Error {}

/// Reads the stored password and decodes its base64 straight from libsecret's
/// buffer into a libsodium allocation.
private func lookup(_ query: Query) -> SecureBytes? {
    var error: UnsafeMutablePointer<GError>?
    guard let password = swift_openui_secret_lookup(query.service, query.account, query.accessGroup, &error) else {
        if let error { g_error_free(error) }
        return nil
    }
    // secret_password_free wipes the password before freeing it.
    defer { secret_password_free(password) }
    return decodeBase64(password, length: strlen(password))
}

/// Decodes base64 straight from libsecret's buffer into a libsodium allocation.
private func decodeBase64(_ password: UnsafePointer<CChar>, length encodedLength: Int) -> SecureBytes? {
    guard encodedLength % 4 == 0 else { return nil }
    let equals = CChar(UInt8(ascii: "="))
    var padding = 0
    if encodedLength > 0, password[encodedLength - 1] == equals { padding += 1 }
    if encodedLength > 1, password[encodedLength - 2] == equals { padding += 1 }
    let decodedLength = encodedLength / 4 * 3 - padding
    return try? SecureBytes(count: decodedLength) { destination in
        // libsodium declares its pointers nonnull; SecureBytes buffers always
        // have a base address, even when empty.
        guard let output = destination.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
            throw Base64DecodingFailed()
        }
        var written = 0
        let status = sodium_base642bin(
            output, destination.count,
            password, encodedLength, nil, &written, nil, sodium_base64_VARIANT_ORIGINAL
        )
        guard status == 0, written == decodedLength else { throw Base64DecodingFailed() }
    }
}

/// Encodes the secret as base64 into a libsodium allocation and hands that
/// buffer to libsecret, which copies it into its own non-pageable memory.
private func store(_ query: Query, secret: SecureBytes) -> OSStatus {
    // Includes the terminating NUL.
    let encodedLength = sodium_base64_encoded_len(secret.count, sodium_base64_VARIANT_ORIGINAL)
    guard let encoded = try? SecureBytes(count: encodedLength, initializingWith: { destination in
        try secret.withUnsafeBytes { source in
            // libsodium declares its pointers nonnull; SecureBytes buffers
            // always have a base address, even when empty.
            guard let output = destination.baseAddress?.assumingMemoryBound(to: CChar.self),
                  let input = source.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                throw Base64EncodingFailed()
            }
            _ = sodium_bin2base64(output, destination.count, input, source.count, sodium_base64_VARIANT_ORIGINAL)
        }
    }) else { return errSecParam }
    var error: UnsafeMutablePointer<GError>?
    let stored = encoded.withUnsafeBytes { password in
        swift_openui_secret_store(
            query.service, query.account, query.accessGroup, query.label,
            password.baseAddress?.assumingMemoryBound(to: CChar.self), &error
        )
    }
    if let error { g_error_free(error) }
    return stored != 0 ? errSecSuccess : errSecUnimplemented
}
