import Foundation

/// Login state for the whole app.
@MainActor
final class Session: ObservableObject {
    static let shared = Session()

    enum Phase { case checking, loggedOut, loggedIn }

    @Published private(set) var phase: Phase = .checking
    @Published private(set) var user = ""
    @Published private(set) var isAdmin = false
    /// Set when the server couldn't be reached at launch, so the login screen can say why.
    @Published var notice: String?

    private var silentTask: Task<Bool, Never>?
    private let userKey = "props.user"

    var savedUser: String { UserDefaults.standard.string(forKey: userKey) ?? "" }

    /// At launch: reuse the cookie if the server still accepts it, else fall back to the saved login.
    func bootstrap() async {
        phase = .checking
        notice = nil
        do {
            apply(try await API.shared.me())
        } catch APIError.unauthorized {
            phase = .loggedOut
        } catch {
            notice = error.localizedDescription
            phase = .loggedOut
        }
    }

    private func apply(_ me: Me) {
        user = me.user
        isAdmin = me.admin
        phase = .loggedIn
    }

    /// Returns nil on success, or the message to show under the form.
    func login(username: String, password: String, remember: Bool) async -> String? {
        let name = username.trimmingCharacters(in: .whitespaces).lowercased()
        do {
            try await API.shared.login(username: name, password: password)
        } catch APIError.http(let code, _) {
            switch code {
            case 429: return "Too many tries. Wait 15 minutes."
            case 403: return "Your account request hasn't been approved yet."
            default: return "Wrong username or password."
            }
        } catch {
            return error.localizedDescription
        }
        let server = API.shared.base
        if remember {
            Keychain.save(user: name, password: password, server: server)
            UserDefaults.standard.set(name, forKey: userKey)
        } else {
            Keychain.clear(server: server)
            UserDefaults.standard.removeObject(forKey: userKey)
        }
        do {
            apply(try await API.shared.me())
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Quietly signs in again with the saved login after the cookie has expired.
    /// Several requests can hit a 401 at once, so they all share one attempt.
    func silentLogin() async -> Bool {
        if let running = silentTask { return await running.value }
        // only the login saved for this exact server is ever sent to it
        let server = API.shared.base
        guard let saved = Keychain.load(server: server) else { return false }
        let task = Task<Bool, Never> { @MainActor in
            do {
                try await API.shared.login(username: saved.user, password: saved.password)
                return true
            } catch APIError.http(let code, _) where code == 401 || code == 403 {
                Keychain.clear(server: server)   // the saved password no longer works
                return false
            } catch {
                return false
            }
        }
        silentTask = task
        let ok = await task.value
        silentTask = nil
        return ok
    }

    func expired() {
        if phase != .loggedOut { phase = .loggedOut }
    }

    func logout() async {
        await API.shared.logout()
        Keychain.clear(server: API.shared.base)
        user = ""
        isAdmin = false
        phase = .loggedOut
    }
}
