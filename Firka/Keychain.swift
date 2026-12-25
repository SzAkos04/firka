import Foundation
import Security

/// Where the logins live (the KRÉTA token, the Neptun session, the parked ones): one item per account name, readable after the
/// phone's first unlock (the background refresh runs while it's locked) and never leaving this device.
enum Keychain {
    private static func read(account: String) -> (status: OSStatus, data: Data?) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account,
                                kSecReturnData as String: true]
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        return (status, out as? Data)
    }

    static func load<T: Decodable>(_ type: T.Type, account: String) -> T? {
        if TestFault.keychainLocked { return nil }
        let (status, data) = read(account: account)
        guard status == errSecSuccess, let data else {
            if status != errSecItemNotFound { log.error("keychain load (\(account, privacy: .public)) failed: \(status, privacy: .public)") }
            return nil
        }
        do { return try JSONDecoder().decode(T.self, from: data) } catch {
            log.error("keychain load (\(account, privacy: .public)): \(logSummary(error), privacy: .public)")
            return nil
        }
    }

    /// true: the item is there but can't be read yet (errSecInteractionNotAllowed: the app was launched before the
    /// phone's first unlock after a restart). Not the same as missing.
    static func isLocked(account: String) -> Bool {
        if TestFault.keychainLocked { return read(account: account).status != errSecItemNotFound }
        return read(account: account).status == errSecInteractionNotAllowed
    }

    /// Surely not there; an item that can't be read, for whatever reason, isn't missing.
    static func isMissing(account: String) -> Bool { read(account: account).status == errSecItemNotFound }

    /// Replaces the item in place (update, else add): deleting first would leave a moment without one,
    /// which the app and its background task, reading at the same time, would take as logged out.
    /// false: the Keychain didn't take it; callers keep the previous session.
    static func save<T: Encodable>(_ value: T, account: String) -> Bool {
        if TestFault.keychainWrites || TestFault.failingWrites.contains(account) { return false }
        guard let data = try? JSONEncoder().encode(value) else {
            log.error("keychain save (\(account, privacy: .public)): encoding failed")
            return false
        }
        let find: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account]
        let item: [String: Any] = [kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                                   kSecValueData as String: data]
        var status = SecItemUpdate(find as CFDictionary, item as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(find.merging(item) { $1 } as CFDictionary, nil) }
        if status != errSecSuccess { log.error("keychain save (\(account, privacy: .public)) failed: \(status, privacy: .public)") }
        return status == errSecSuccess
    }

    /// false: the item is still there (e.g. errSecInteractionNotAllowed while locked).
    @discardableResult static func delete(account: String) -> Bool {
        if TestFault.keychainDeletes || TestFault.failingDeletes.contains(account) { return false }
        let status = SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account] as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound { log.error("keychain delete (\(account, privacy: .public)) failed: \(status, privacy: .public)") }
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
