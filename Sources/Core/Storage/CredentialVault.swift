import Foundation
import Security

/// Unseen 2 独立 Keychain 仓库：与旧版完全隔离，测试或卸载新版不会破坏旧版凭据
enum CredentialVault {
    private static let serviceName = "com.unseen.studio.vault"
    private static let accountsSlot = "studio_accounts_v2"
    private static let activeSlot = "studio_active_account_v2"

    static func restoreAccounts() -> [StudentAccount] {
        guard let raw = readSlot(accountsSlot),
              let decoded = try? JSONDecoder().decode([StudentAccount].self, from: raw) else {
            return []
        }
        return decoded
    }

    static func storeAccounts(_ accounts: [StudentAccount]) {
        guard let encoded = try? JSONEncoder().encode(accounts) else { return }
        writeSlot(encoded, key: accountsSlot)
    }

    static func restoreActiveAccountId() -> String {
        guard let raw = readSlot(activeSlot),
              let id = String(data: raw, encoding: .utf8) else {
            return ""
        }
        return id
    }

    static func storeActiveAccountId(_ id: String) {
        if id.isEmpty {
            removeSlot(activeSlot)
            return
        }
        if let raw = id.data(using: .utf8) {
            writeSlot(raw, key: activeSlot)
        }
    }

    static func restoreCloudToken(for accountId: String) -> String {
        guard !accountId.isEmpty,
              let raw = readSlot("studio_cloud_token_\(accountId)"),
              let token = String(data: raw, encoding: .utf8) else {
            return ""
        }
        return token
    }

    static func storeCloudToken(_ token: String, for accountId: String) {
        guard !accountId.isEmpty else { return }
        let slot = "studio_cloud_token_\(accountId)"
        if token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            removeSlot(slot)
            return
        }
        if let raw = token.data(using: .utf8) {
            writeSlot(raw, key: slot)
        }
    }

    private static func baseQuery(for key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: key
        ]
    }

    private static func readSlot(_ key: String) -> Data? {
        var query = baseQuery(for: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else {
            return nil
        }
        return item as? Data
    }

    private static func writeSlot(_ data: Data, key: String) {
        let query = baseQuery(for: key)
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        if SecItemUpdate(query as CFDictionary, update as CFDictionary) == errSecItemNotFound {
            var newRecord = query
            newRecord[kSecValueData as String] = data
            newRecord[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(newRecord as CFDictionary, nil)
        }
    }

    private static func removeSlot(_ key: String) {
        SecItemDelete(baseQuery(for: key) as CFDictionary)
    }
}
