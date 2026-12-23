import Foundation
import Security

/// Keeps credentials in the Keychain of this device.
/// They are not synced to iCloud and not restored to another phone.
struct KeychainCredentialStore: CredentialStore {
    struct KeychainError: LocalizedError {
        let status: OSStatus
        var errorDescription: String? { String(localized: "The Keychain could not be used (code \(Int(status))).") }
    }

    private let service: String
    private let accountKey = "migadu-account"

    init(service: String = "ch.mattiamueggler.aliasblock") { self.service = service }

    func account() throws -> MigaduAccount? { try read(MigaduAccount.self, key: accountKey) }
    func save(_ account: MigaduAccount) throws { try write(account, key: accountKey) }

    func mailboxLogin(for domain: SelectedDomain) throws -> MailboxLogin? {
        try read(MailboxLogin.self, key: "mailbox/\(domain.id)")
    }

    func save(_ login: MailboxLogin?, for domain: SelectedDomain) throws {
        let key = "mailbox/\(domain.id)"
        if let login { try write(login, key: key) } else { try delete(query(key)) }
    }

    func deleteAll() throws {
        try delete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service])
    }

    // MARK: - Keychain access

    private func query(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
    }

    private func read<Value: Decodable>(_ type: Value.Type, key: String) throws -> Value? {
        var query = query(key)
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError(status: status) }
        return try JSONDecoder().decode(type, from: data)
    }

    private func write(_ value: some Encodable, key: String) throws {
        let content: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(value),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(query(key) as CFDictionary, content as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query(key).merging(content) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    private func delete(_ query: [String: Any]) throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}
