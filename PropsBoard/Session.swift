import Foundation

/// Login state for the whole app.
@MainActor
final class Session: ObservableObject {
    static let shared = Session()

    enum Phase { case checking, loggedOut, loggedIn }

    @Published private(set) var phase: Phase = .checking
    @Published private(set) var user = ""
    @Published private(set) var isAdmin = false
    // Who is signed in, as people see them. `user` stays the internal username and is never shown.
    @Published private(set) var name = ""
    @Published private(set) var handle: String?
    @Published private(set) var avatar: URL?
    /// True when the server offers connecting Discord and this account has not yet.
    @Published private(set) var canLink = false
    /// True for a password session; a Discord session has no password to change.
    @Published private(set) var hasPassword = true
    @Published private(set) var isDiscordSession = false
    /// Which ways of signing in the server offers, asked at launch.
    @Published private(set) var config = AuthConfig.off
    /// Set after a password sign-in of an account without Discord: the app offers to connect it, once.
    @Published var offerLink = false
    /// Set when the server couldn't be reached at launch, so the login screen can say why.
    @Published var notice: String?

    private var silentTask: Task<Bool, Never>?
    /// True only while the launch check runs: the one time a saved Discord token may put the cookie back.
    private var launching = false
    private var restoredToken = false
    private let userKey = "props.user"

    var savedUser: String { UserDefaults.standard.string(forKey: userKey) ?? "" }

    /// A fresh Discord account has a username of `d` and digits only; it can claim an older account.
    var isFreshDiscord: Bool {
        user.count > 1 && user.hasPrefix("d") && user.dropFirst().allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// What to show wherever the app showed the username.
    var displayName: String { name.isEmpty ? user : name }

    /// Asks the server which sign-in methods it offers. A server without the route reads as "Discord off".
    func refreshConfig() async {
        do {
            config = try await API.shared.authConfig()
        } catch {
            // the server could not be reached: keep what was known
        }
    }

    /// At launch: reuse the cookie if the server still accepts it, else fall back to the saved login
    /// (a password session) or the saved token (a Discord session).
    func bootstrap() async {
        phase = .checking
        notice = nil
        await refreshConfig()
        launching = true
        restoredToken = false
        defer { launching = false }
        do {
            apply(try await API.shared.me())
        } catch APIError.unauthorized {
            if restoredToken { Keychain.clearToken(server: API.shared.base) }
            phase = .loggedOut
        } catch {
            notice = error.localizedDescription
            phase = .loggedOut
        }
    }

    private func apply(_ me: Me) {
        user = me.user
        isAdmin = me.admin
        name = me.name
        handle = me.handle
        avatar = me.avatar
        canLink = me.link
        hasPassword = me.pw
        isDiscordSession = !me.pw
        // the server renews the cookie now and then; keep the newest copy for a Discord session
        if !me.pw, let token = API.shared.sessionToken() { Keychain.saveToken(token, server: API.shared.base) }
        phase = .loggedIn
    }

    /// Starts Discord sign-in. Returns nil on success or when the sheet was closed, else the sentence to show.
    func signInWithDiscord() async -> String? {
        await finishDiscord(await DiscordAuth.authorize())
    }

    /// Connects Discord to the signed-in account. Same answers as `signInWithDiscord`.
    func connectDiscord() async -> String? {
        let token: String
        do {
            token = try await API.shared.linkStart()
        } catch {
            return DiscordAuth.sentence(for: error)
        }
        return await finishDiscord(await DiscordAuth.authorize(link: token))
    }

    private func finishDiscord(_ outcome: DiscordAuth.Outcome) async -> String? {
        switch outcome {
        case .error(let word):
            return DiscordAuth.sentence(for: word)
        case .code(let code, let verifier):
            do {
                let login = try await API.shared.exchangeDiscord(code: code, verifier: verifier)
                return await adopt(login)
            } catch {
                return DiscordAuth.sentence(for: error)
            }
        }
    }

    /// A Discord sign-in or link went through: keep its token for this server only, forget any saved password.
    private func adopt(_ login: DiscordLogin) async -> String? {
        let server = API.shared.base
        if !login.token.isEmpty { Keychain.saveToken(login.token, server: server) }
        Keychain.clear(server: server)
        UserDefaults.standard.removeObject(forKey: userKey)
        do {
            apply(try await API.shared.me())
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// "Have An Older Account?": the fresh Discord account takes over an old username's picks and filters.
    func linkPassword(username: String, password: String) async -> String? {
        do {
            let login = try await API.shared.linkPassword(username: username, password: password)
            return await adopt(login)
        } catch {
            return DiscordAuth.linkPasswordSentence(for: error)
        }
    }

    /// Returns nil on success, or the message to show under the form.
    func login(username: String, password: String, remember: Bool) async -> String? {
        let name = username.trimmingCharacters(in: .whitespaces).lowercased()
        do {
            try await API.shared.login(username: name, password: password)
        } catch APIError.http(let code, let message) {
            switch code {
            case 429: return "Too many tries. Wait 15 minutes."
            case 403:
                switch message {
                case "blocked": return "This account has been blocked."
                case "discord": return "Passwords are switched off. Use Continue With Discord."
                default: return "Your account request hasn't been approved yet."
                }
            default: return name == "admin" ? "Wrong password." : "Wrong username or password."
            }
        } catch {
            return error.localizedDescription
        }
        let server = API.shared.base
        Keychain.clearToken(server: server)   // a password session replaces any saved Discord one
        if remember {
            Keychain.save(user: name, password: password, server: server)
            UserDefaults.standard.set(name, forKey: userKey)
        } else {
            Keychain.clear(server: server)
            UserDefaults.standard.removeObject(forKey: userKey)
        }
        do {
            apply(try await API.shared.me())
            offerLink = canLink
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Quietly signs in again with the saved login after the cookie has expired.
    /// Several requests can hit a 401 at once, so they all share one attempt.
    func silentLogin() async -> Bool {
        if let running = silentTask { return await running.value }
        // a Discord session that ended stays ended: no password to replay
        if isDiscordSession { return false }
        // only the login saved for this exact server is ever sent to it
        let server = API.shared.base
        guard let saved = Keychain.load(server: server) else {
            // no saved password: at launch, a Discord token saved for this server puts the cookie back, once
            if launching, !restoredToken, let token = Keychain.loadToken(server: server) {
                restoredToken = true
                API.shared.restoreSession(token: token)
                return true
            }
            return false
        }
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
        // a Discord session that ended: its saved token is no good any more
        if isDiscordSession { Keychain.clearToken(server: API.shared.base) }
        if phase != .loggedOut { phase = .loggedOut }
    }

    func logout() async {
        await API.shared.logout()
        Keychain.clear(server: API.shared.base)
        Keychain.clearToken(server: API.shared.base)
        user = ""
        name = ""
        handle = nil
        avatar = nil
        canLink = false
        hasPassword = true
        isDiscordSession = false
        isAdmin = false
        phase = .loggedOut
    }
}
