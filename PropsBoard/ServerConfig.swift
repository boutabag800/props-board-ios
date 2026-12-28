import Foundation

/// Which props-board server the app talks to. The default is the live site; the URL can be
/// changed from the login screen or Settings (for example to a local mock server while developing).
@MainActor
final class ServerConfig: ObservableObject {
    static let shared = ServerConfig()
    static let defaultURL = "https://props-board.pages.dev"
    private let key = "props.serverURL"

    @Published var urlString: String {
        didSet { UserDefaults.standard.set(urlString, forKey: key) }
    }

    private init() {
        urlString = UserDefaults.standard.string(forKey: key) ?? ServerConfig.defaultURL
    }

    var baseURL: URL {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if let u = URL(string: trimmed), u.scheme == "http" || u.scheme == "https", u.host != nil { return u }
        return URL(string: ServerConfig.defaultURL)!
    }

    var isDefault: Bool { baseURL.absoluteString == ServerConfig.defaultURL }

    func reset() { urlString = ServerConfig.defaultURL }
}
