import SwiftUI

/// Display preferences, kept on the device.
@MainActor
final class Prefs: ObservableObject {
    static let shared = Prefs()

    @Published var odds: OddsFormat {
        didSet { UserDefaults.standard.set(odds.rawValue, forKey: "props.odds") }
    }
    @Published var theme: ThemePref {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "props.theme") }
    }

    private init() {
        odds = OddsFormat(rawValue: UserDefaults.standard.string(forKey: "props.odds") ?? "") ?? .american
        theme = ThemePref(rawValue: UserDefaults.standard.string(forKey: "props.theme") ?? "") ?? .system
    }

    func price(_ american: String?) -> String { Odds.format(american, odds) }
}

@main
struct PropsBoardApp: App {
    @StateObject private var session = Session.shared
    @StateObject private var board = BoardModel()
    @StateObject private var picks = PickPrefs()
    @StateObject private var ref = RefData.shared
    @StateObject private var server = ServerConfig.shared
    @StateObject private var prefs = Prefs.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .environmentObject(board)
                .environmentObject(picks)
                .environmentObject(ref)
                .environmentObject(server)
                .environmentObject(prefs)
                .preferredColorScheme(prefs.theme.scheme)
                .tint(Theme.accent)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var session: Session
    @EnvironmentObject private var board: BoardModel

    var body: some View {
        Group {
            switch session.phase {
            case .checking:
                ZStack {
                    Theme.bg.ignoresSafeArea()
                    ProgressView().controlSize(.large)
                }
            case .loggedOut:
                LoginView()
            case .loggedIn:
                MainTabs()
            }
        }
        .task { await session.bootstrap() }
        .onChange(of: session.phase) { _, phase in
            if phase == .loggedOut {
                board.resetForLogout()
                RefData.shared.reset()
            }
        }
    }
}

struct MainTabs: View {
    @EnvironmentObject private var board: BoardModel
    @EnvironmentObject private var session: Session

    var body: some View {
        TabView {
            BoardView()
                .tabItem { Label("Props", systemImage: "list.bullet.rectangle") }
            MoversView()
                .tabItem { Label("Movers", systemImage: "chart.line.uptrend.xyaxis") }
            // the starred props: what used to be two tabs, Watchlist and My picks
            MyPicksView()
                .tabItem { Label("My Picks", systemImage: "star") }
                .badge(board.watch.count)
            // the website's admin dashboard, for the admin login only (the server refuses everyone else anyway)
            if session.isAdmin {
                AdminView()
                    .tabItem { Label("Dashboard", systemImage: "person.2.badge.gearshape") }
            }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .task { await board.boot() }
    }
}

// MARK: - Login

struct LoginView: View {
    @EnvironmentObject private var session: Session
    @EnvironmentObject private var server: ServerConfig
    @State private var username = ""
    @State private var password = ""
    @State private var remember = true
    @State private var busy = false
    @State private var message: String?
    @State private var showServer = false
    @FocusState private var focus: Field?

    private enum Field { case user, pass }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    Image(systemName: "chart.bar.fill")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(Theme.onAccent)
                        .frame(width: 64, height: 64)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    Text("Props Board")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Theme.text)

                    TextField("Username", text: $username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focus, equals: .user)
                        .onSubmit { focus = .pass }
                        .fieldStyle()
                        .accessibilityIdentifier("login.username")
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .submitLabel(.go)
                        .focused($focus, equals: .pass)
                        .onSubmit { submit() }
                        .fieldStyle()
                        .accessibilityIdentifier("login.password")
                    Toggle("Save Login on This Device", isOn: $remember)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.mute)

                    Button(action: submit) {
                        Group {
                            if busy { ProgressView().tint(Theme.onAccent) } else { Text("Log In").font(.system(size: 17, weight: .semibold)) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .foregroundStyle(Theme.onAccent)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(busy || username.isEmpty || password.isEmpty)
                    .opacity(username.isEmpty || password.isEmpty ? 0.6 : 1)
                    .accessibilityIdentifier("login.submit")

                    if let message {
                        Text(message)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.bad)
                            .multilineTextAlignment(.center)
                    }

                    DisclosureGroup(isExpanded: $showServer) {
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("https://…", text: $server.urlString)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .fieldStyle()
                                .accessibilityIdentifier("login.server")
                            if !server.isDefault {
                                Button("Use the Default Server") { server.reset() }
                                    .font(.system(size: 13))
                            }
                        }
                        .padding(.top, 8)
                    } label: {
                        Text("Server").font(.system(size: 13)).foregroundStyle(Theme.mute)
                    }

                    Text("Use the same username and password as the Props Board website. Need an account? Request one on the website and the admin will approve it.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.mute)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.08), radius: 14, y: 6)
                .frame(maxWidth: 380)
                .padding(20)
                .padding(.top, 40)
            }
        }
        .onAppear {
            username = session.savedUser
            message = session.notice
            focus = username.isEmpty ? .user : .pass
        }
    }

    private func submit() {
        guard !busy, !username.isEmpty, !password.isEmpty else { return }
        busy = true
        message = nil
        Task {
            let failure = await session.login(username: username, password: password, remember: remember)
            busy = false
            if let failure { message = failure } else { password = "" }
        }
    }
}

private struct FieldStyle: ViewModifier {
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
    fileprivate func fieldStyle() -> some View { modifier(FieldStyle()) }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject private var session: Session
    @EnvironmentObject private var board: BoardModel
    @EnvironmentObject private var server: ServerConfig
    @EnvironmentObject private var prefs: Prefs
    @State private var confirmLogout = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    LabeledContent("Logged In As", value: session.user + (session.isAdmin ? " (admin)" : ""))
                    Button("Log Out", role: .destructive) { confirmLogout = true }
                }
                Section("Display") {
                    Picker("Theme", selection: $prefs.theme) {
                        ForEach(ThemePref.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("Odds Format", selection: $prefs.odds) {
                        ForEach(OddsFormat.allCases) { Text($0.label).tag($0) }
                    }
                }
                Section {
                    LabeledContent("Lines Last Updated", value: board.meta.lastUpdated.map { Fmt.gameTime($0) } ?? "–")
                    LabeledContent("Server", value: server.baseURL.host ?? server.urlString)
                } header: {
                    Text("Data")
                } footer: {
                    Text("Game times are shown in Central time. Lines and hit rates come from your Props Board server; injuries come from ESPN's public feed.")
                }
                Section {
                    Text("Props is a research tool. It doesn't place bets, hold money or connect to a sportsbook. My Picks are the props you star: they are saved with your account, and the website shows the same list as its watchlist.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("Settings")
            .confirmationDialog("Log out of Props Board?", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("Log Out", role: .destructive) { Task { await session.logout() } }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}
