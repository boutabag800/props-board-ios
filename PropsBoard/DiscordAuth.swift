import SwiftUI
import UIKit
import CryptoKit
import AuthenticationServices

// MARK: - Discord sign-in
// The server does the OAuth dance. The app opens its start address in the system's web sign-in sheet,
// gets a one-time code back at propsboard://auth, and trades the code (with the secret it made up
// first) for a session. See the contract, section 3.

/// Anything that comes from Discord or a server is untrusted. These keep it to plain web addresses.
enum Safe {
    /// The address when it is http or https with a host, else nil.
    static func webURL(_ s: String?) -> URL? {
        guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty,
              let u = URL(string: s), let scheme = u.scheme?.lowercased(),
              scheme == "http" || scheme == "https", u.host?.isEmpty == false else { return nil }
        return u
    }
}

/// `GET /auth/config`: which ways of signing in the server offers.
struct AuthConfig: Equatable {
    var discord = false
    /// False once the admin has switched passwords off (the admin password itself still works).
    var password = true
    var chat = false
    /// True on a server that has the leaderboard.
    var board = false

    /// What the app assumes before the server has answered: exactly the screens of a server without Discord.
    static let off = AuthConfig()
}

extension AuthConfig: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        discord = c.flag("discord")
        password = (try? c.decode(Bool.self, forKey: AnyKey("password"))) ?? true
        chat = c.flag("chat")
        board = c.flag("board")
    }
}

/// The answer of `/auth/app/exchange` and `/api/link/password`.
struct DiscordLogin: Decodable {
    let token: String
    init(from decoder: Decoder) throws {
        token = try decoder.container(keyedBy: AnyKey.self).str("token") ?? ""
    }
}

enum DiscordAuth {
    /// The random secret kept in the app, and what the server is told about it.
    struct Challenge {
        let verifier: String
        let challenge: String
    }

    static func base64url(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// 32 random bytes, and the SHA-256 of their text.
    static func makeChallenge() -> Challenge {
        var bytes = [UInt8](repeating: 0, count: 32)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            var rng = SystemRandomNumberGenerator()
            bytes = bytes.map { _ in UInt8.random(in: 0...255, using: &rng) }
        }
        let verifier = base64url(Data(bytes))
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Challenge(verifier: verifier, challenge: base64url(Data(digest)))
    }

    enum Outcome {
        case code(String, verifier: String)
        /// One of the server's error words: canceled, blocked, taken, linked, expired, discord, failed.
        case error(String)
    }

    /// Opens the sign-in sheet. With `link`, the sheet connects Discord to the signed-in account instead.
    @MainActor
    static func authorize(link: String? = nil) async -> Outcome {
        let pair = makeChallenge()
        var comps = URLComponents(url: API.shared.base.appendingPathComponent("auth/discord/start"), resolvingAgainstBaseURL: false)
        var items = [URLQueryItem(name: "app", value: pair.challenge)]
        if let link { items.insert(URLQueryItem(name: "link", value: link), at: 0) }
        comps?.queryItems = items
        guard let url = comps?.url else { return .error("failed") }
        let runner = WebSheet()
        let callback = await runner.run(url)
        guard let callback, callback.scheme?.lowercased() == "propsboard",
              let query = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems else {
            return .error("canceled")
        }
        if let code = query.first(where: { $0.name == "code" })?.value, !code.isEmpty {
            return .code(code, verifier: pair.verifier)
        }
        return .error(query.first(where: { $0.name == "error" })?.value ?? "failed")
    }

    /// One plain sentence for each error word. Nil for `canceled`: closing the sheet needs no message.
    static func sentence(for code: String) -> String? {
        switch code {
        case "canceled": return nil
        case "blocked": return "This account has been blocked."
        case "taken": return "This Discord account already belongs to another account here. Sign in with Discord, then use Have An Older Account? to join them."
        case "linked": return "This account is already connected to a different Discord account."
        case "expired": return "That sign-in ran out. Try again."
        case "discord": return "Discord did not answer. Try again in a moment."
        default: return "Something went wrong. Try again."
        }
    }

    /// The sentence for an error of the exchange or the link calls.
    static func sentence(for error: Error) -> String {
        if case APIError.http(_, let word?) = error { return sentence(for: word) ?? "Something went wrong. Try again." }
        if case APIError.unauthorized = error { return sentence(for: "expired") ?? "" }
        return (error as? LocalizedError)?.errorDescription ?? "Something went wrong. Try again."
    }

    /// The sentence for an error of `/api/link/password`.
    static func linkPasswordSentence(for error: Error) -> String {
        if case APIError.http(_, let word?) = error {
            switch word {
            case "wrong": return "That username or password is not right."
            case "linked": return "That account is already connected to a Discord account."
            case "own": return "This sign-in is not a new Discord account, so there is nothing to join."
            case "slow": return "Too many tries. Wait 15 minutes."
            case "blocked": return "This account has been blocked."
            default: break
            }
        }
        if case APIError.unauthorized = error { return "Your sign-in ended. Log in again." }
        return (error as? LocalizedError)?.errorDescription ?? "Something went wrong. Try again."
    }
}

/// `ASWebAuthenticationSession` for one sign-in. It is not shared: the ephemeral flag stays off so the
/// system sheet can reuse the person's Discord session in Safari.
@MainActor
private final class WebSheet: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func run(_ url: URL) async -> URL? {
        await withCheckedContinuation { (cont: CheckedContinuation<URL?, Never>) in
            let s = ASWebAuthenticationSession(url: url, callbackURLScheme: "propsboard") { callback, _ in
                cont.resume(returning: callback)
            }
            s.presentationContextProvider = self
            s.prefersEphemeralWebBrowserSession = false
            session = s
            if !s.start() { cont.resume(returning: nil) }
        }
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let windows = scenes.flatMap(\.windows)
            return windows.first(where: \.isKeyWindow) ?? windows.first ?? ASPresentationAnchor()
        }
    }
}

// MARK: - Pictures

/// A person's picture: round, loaded from an http or https address only, with the initials badge
/// while it loads or when there is none.
struct AvatarView: View {
    let url: URL?
    let name: String
    var size: CGFloat = 36
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else {
                PlayerBadge(name: name, size: size)
            }
        }
        .frame(width: size, height: size)
        .task(id: url) {
            guard let url = Safe.webURL(url?.absoluteString) else { image = nil; return }
            if let hit = LogoCache.shared.cached(url) { image = hit; return }
            image = await LogoCache.shared.load(url)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Connecting Discord

/// The card of Settings that offers Connect Discord, and what the button does.
struct ConnectDiscordButton: View {
    var title = "Connect Discord"
    var onDone: () -> Void = {}
    @EnvironmentObject private var session: Session
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                guard !busy else { return }
                busy = true
                message = nil
                Task {
                    message = await session.connectDiscord()
                    busy = false
                    if message == nil { onDone() }
                }
            } label: {
                Group {
                    if busy { ProgressView().tint(Theme.onAccent) } else { Text(title).font(.system(size: 16, weight: .semibold)) }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(Theme.onAccent)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(busy)
            if let message {
                Text(message).font(.system(size: 13)).foregroundStyle(Theme.bad)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// "Have An Older Account?": a fresh Discord account claims an old username-and-password account.
struct LinkAccountSheet: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var username = ""
    @State private var password = ""
    @State private var busy = false
    @State private var message: String?
    @FocusState private var focus: Field?

    private enum Field { case user, pass }

    private var ready: Bool { !username.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Have An Older Account?", subtitle: "Join It To This Discord Account") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Enter the username and password you used before Discord. Your picks and saved filters come with it.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                    TextField("Username", text: $username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focus, equals: .user)
                        .onSubmit { focus = .pass }
                        .linkField()
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .submitLabel(.go)
                        .focused($focus, equals: .pass)
                        .onSubmit { submit() }
                        .linkField()
                    Button(action: submit) {
                        Group {
                            if busy { ProgressView().tint(Theme.onAccent) } else { Text("Link Account").font(.system(size: 16, weight: .semibold)) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .foregroundStyle(Theme.onAccent)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(busy || !ready)
                    .opacity(ready ? 1 : 0.6)
                    if let message {
                        Text(message).font(.system(size: 13)).foregroundStyle(Theme.bad)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .card(14)
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Theme.bg.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear { focus = .user }
    }

    private func submit() {
        guard !busy, ready else { return }
        busy = true
        message = nil
        let name = username.trimmingCharacters(in: .whitespaces).lowercased()
        let typed = password
        Task {
            let failure = await session.linkPassword(username: name, password: typed)
            busy = false
            if let failure { message = failure } else { password = ""; dismiss() }
        }
    }
}

private struct LinkField: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 16))
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .foregroundStyle(Theme.text)
    }
}

extension View {
    fileprivate func linkField() -> some View { modifier(LinkField()) }
}
