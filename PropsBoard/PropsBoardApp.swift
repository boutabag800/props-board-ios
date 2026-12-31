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
        // a swipe down anywhere above the keyboard puts it away, on every screen
        .background(KeyboardSwipe())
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
            // the server's Discord chat, when it has one set up
            if session.config.chat {
                DiscordView()
                    .tabItem { Label("Discord", systemImage: "bubble.left.and.bubble.right") }
            }
            // the website's admin dashboard, for the admin login only (the server refuses everyone else anyway)
            // never more than five tabs: with chat on, the admin opens Settings from the Dashboard's gear
            let settingsInDashboard = session.isAdmin && session.config.chat
            if session.isAdmin {
                AdminView(settingsInside: settingsInDashboard)
                    .tabItem { Label("Dashboard", systemImage: "person.2.badge.gearshape") }
            }
            if !settingsInDashboard {
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape") }
            }
        }
        .task { await board.boot() }
        .sheet(isPresented: $session.offerLink) { ConnectOfferSheet() }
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
    @State private var discordBusy = false
    @State private var showPassword = false
    @State private var message: String?
    @State private var showServer = false
    @FocusState private var focus: Field?

    private enum Field { case user, pass }

    /// Discord sign-in is on and passwords are off: only the admin's own password is left.
    private var adminOnly: Bool { session.config.discord && !session.config.password }

    /// The username and password form: always on a server without Discord, behind a small link otherwise.
    private var formShown: Bool { !session.config.discord || showPassword }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    // the Props Bag mark, cut to the shape of the home screen icon; the name is part of the picture
                    Image("PropsBagLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 168, height: 168)
                        .clipShape(RoundedRectangle(cornerRadius: 38, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 38, style: .continuous).stroke(Theme.line.opacity(0.6), lineWidth: 1))
                        .accessibilityLabel("Props Bag")
                        .accessibilityAddTraits(.isHeader)

                    if session.config.discord { discordSection }

                    if formShown { passwordForm }

                    if let message {
                        Text(message)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.bad)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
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

                    if !session.config.discord {
                        Text("Use the same username and password as on the website. Need an account? Request one on the website and the admin will approve it.")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.mute)
                            .multilineTextAlignment(.center)
                    }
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
            if !session.config.discord { focus = username.isEmpty ? .user : .pass }
        }
        // the server can be changed on this screen: ask the new one what it offers once typing stops
        .task(id: server.baseURL) {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await session.refreshConfig()
        }
    }

    // MARK: Discord

    private var discordSection: some View {
        VStack(spacing: 6) {
            Button {
                guard !discordBusy else { return }
                discordBusy = true
                message = nil
                Task {
                    message = await session.signInWithDiscord()
                    discordBusy = false
                }
            } label: {
                Group {
                    if discordBusy {
                        ProgressView().tint(Theme.onAccent)
                    } else {
                        Label("Continue With Discord", systemImage: "bubble.left.and.bubble.right.fill")
                            .font(.system(size: 17, weight: .semibold))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 54)
                .foregroundStyle(Theme.onAccent)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(discordBusy)
            .accessibilityIdentifier("login.discord")

            Button(showPassword ? "Hide" : (adminOnly ? "Admin Password" : "Use A Password Instead")) {
                showPassword.toggle()
                message = nil
                if showPassword { focus = adminOnly ? .pass : .user }
            }
            .font(.system(size: adminOnly ? 12 : 13))
            .foregroundStyle(Theme.mute)
            .frame(minHeight: 44)
            .accessibilityIdentifier("login.password.toggle")
        }
    }

    // MARK: Password

    private var passwordForm: some View {
        VStack(spacing: 14) {
            if !adminOnly {
                TextField("Username", text: $username)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .focused($focus, equals: .user)
                    .onSubmit { focus = .pass }
                    .fieldStyle()
                    .accessibilityIdentifier("login.username")
            }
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
            .disabled(busy || !formReady)
            .opacity(formReady ? 1 : 0.6)
            .accessibilityIdentifier("login.submit")
        }
    }

    private var formReady: Bool { (adminOnly || !username.isEmpty) && !password.isEmpty }

    private func submit() {
        guard !busy, formReady else { return }
        busy = true
        message = nil
        let name = adminOnly ? "admin" : username
        Task {
            let failure = await session.login(username: name, password: password, remember: remember)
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
    @State private var showOlder = false
    /// True when pushed onto another screen's navigation stack (the admin's Dashboard) instead of being a tab.
    var embedded = false

    var body: some View {
        if embedded { form } else { NavigationStack { form } }
    }

    private var form: some View {
        Form {
                Section("Account") {
                    HStack(spacing: 12) {
                        AvatarView(url: session.avatar, name: session.displayName, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(session.displayName).font(.headline).foregroundStyle(Theme.text)
                                if session.isAdmin { TagText(text: "ADMIN") }
                            }
                            if let handle = session.handle {
                                Text("@" + handle).font(.subheadline).foregroundStyle(Theme.mute)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                    if session.isFreshDiscord {
                        Button("Have An Older Account?") { showOlder = true }
                            .foregroundStyle(Theme.mute)
                    }
                    Button("Log Out", role: .destructive) { confirmLogout = true }
                }
                if session.canLink {
                    Section {
                        Text("Connect your Discord account to keep your picks when passwords are switched off.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.mute)
                        ConnectDiscordButton()
                    }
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
                    Text("Game times are shown in Central time. Lines and hit rates come from your Props Bag server; injuries come from ESPN's public feed.")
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
            .sheet(isPresented: $showOlder) { LinkAccountSheet() }
            .confirmationDialog("Log out of Props Bag?", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("Log Out", role: .destructive) { Task { await session.logout() } }
                Button("Cancel", role: .cancel) {}
            }
    }
}
