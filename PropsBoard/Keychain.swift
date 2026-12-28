import Foundation
import Security

/// Saved login for "Save login on this device". Kept in the iOS Keychain, never in UserDefaults,
/// and only readable on this device.
///
/// Each saved login belongs to one server. If the server URL is changed, the login saved for the
/// old server is not offered to the new one, so a password is never sent anywhere it wasn't typed for.
enum Keychain {
    private static func service(_ server: URL) -> String {
        var origin = "\(server.scheme ?? "https")://\(server.host ?? "")"
        if let port = server.port { origin += ":\(port)" }
        return "Mr.Tea.PropsBoard.login|" + origin.lowercased()
    }

    static func save(user: String, password: String, server: URL) {
        clear(server: server)
        guard let data = password.data(using: .utf8) else { return }
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service(server),
            kSecAttrAccount as String: user,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        SecItemAdd(item as CFDictionary, nil)
    }

    static func load(server: URL) -> (user: String, password: String)? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service(server),
            kSecReturnAttributes as String: true,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let item = out as? [String: Any],
              let user = item[kSecAttrAccount as String] as? String,
              let data = item[kSecValueData as String] as? Data,
              let password = String(data: data, encoding: .utf8) else { return nil }
        return (user, password)
    }

    static func clear(server: URL) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service(server),
        ]
        SecItemDelete(query as CFDictionary)
    }
}
