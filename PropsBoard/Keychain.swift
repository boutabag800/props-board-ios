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

    // MARK: Discord session token
    // The value of the server's session cookie after a Discord sign-in, kept so the person stays signed
    // in if the system forgets the cookie. Like the saved login, it belongs to one server only.

    private static func tokenService(_ server: URL) -> String {
        service(server).replacingOccurrences(of: ".login|", with: ".token|")
    }

    static func saveToken(_ token: String, server: URL) {
        clearToken(server: server)
        guard let data = token.data(using: .utf8) else { return }
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: tokenService(server),
            kSecAttrAccount as String: "pb_auth",
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        SecItemAdd(item as CFDictionary, nil)
    }

    static func loadToken(server: URL) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: tokenService(server),
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data, let token = String(data: data, encoding: .utf8), !token.isEmpty else { return nil }
        return token
    }

    static func clearToken(server: URL) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: tokenService(server),
        ]
        SecItemDelete(query as CFDictionary)
    }
}
