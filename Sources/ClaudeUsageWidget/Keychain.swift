import Foundation
import Security

/// Stores each account's claude.ai session cookie in the login Keychain.
enum Keychain {
    private static let service = "com.suwansankaja.claude-usage-widget"
    /// Where the single-account versions kept their one session.
    static let legacyItem = "claude.ai-session"

    static func item(for accountID: String) -> String { "claude.ai-session.\(accountID)" }

    private static func query(_ item: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: item,
        ]
    }

    static func save(_ value: String, item: String) {
        delete(item: item)
        var query = query(item)
        query[kSecValueData as String] = Data(value.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(query as CFDictionary, nil)
    }

    static func load(item: String) -> String? {
        var query = query(item)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(item: String) {
        SecItemDelete(query(item) as CFDictionary)
    }
}
