import Foundation
import Security

/// The secrets of the rooms with end-to-end encrypted chat, kept in the Keychain: they stay on this phone, are not in its
/// backups to other devices, and can be read once the phone has been unlocked after it started (the room is joined by
/// the app while the phone is locked, playing).
///
/// Looked-up secrets (and misses) are cached in memory under a lock for the session so repeated chat opens and `publish()`
/// checks do not hit Keychain IPC on the main thread; [save] updates the cache immediately.
final class KeychainSecrets: RoomSecretStore, @unchecked Sendable {
    private enum Entry {
        case present(Data)
        case absent
    }

    private let service = "app.sapoche.room-secrets"
    private let lock = NSLock()
    private var cache: [String: Entry] = [:]

    private func query(_ room: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: room.uppercased()]
    }

    func secret(for room: String) -> Data? {
        let key = room.uppercased()
        lock.lock()
        if let entry = cache[key] {
            lock.unlock()
            switch entry {
            case .present(let data): return data
            case .absent: return nil
            }
        }
        lock.unlock()
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query(key).merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 } as CFDictionary, &found)
        if status == errSecSuccess, let data = found as? Data {
            lock.lock()
            cache[key] = .present(data)
            lock.unlock()
            return data
        }
        if status == errSecItemNotFound {
            lock.lock()
            cache[key] = .absent
            lock.unlock()
        }
        return nil
    }

    func save(_ secret: Data, for room: String) {
        let key = room.uppercased()
        SecItemDelete(query(key) as CFDictionary)
        let item = query(key).merging([
            kSecValueData as String: secret,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 }
        SecItemAdd(item as CFDictionary, nil)
        lock.lock()
        cache[key] = .present(secret)
        lock.unlock()
    }
}
