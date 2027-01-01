import SwiftUI

/// Display preferences, kept on the device.
@MainActor
final class Prefs: ObservableObject {
    static let shared = Prefs()

    @Published var odds: OddsFormat {
        didSet { UserDefaults.standard.set(odds.rawValue, forKey: "props.odds") }
    }
    /// Kept under a new name since the peach theme arrived (2026-12-31): the app used to follow the phone, so on a phone
    /// in dark mode it showed the dark theme and its owner never saw the peach one. Everyone starts on Peach once; a
    /// choice made in Settings after that is kept.
    @Published var theme: ThemePref {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "props.theme.v2") }
    }

    private init() {
        odds = OddsFormat(rawValue: UserDefaults.standard.string(forKey: "props.odds") ?? "") ?? .american
        theme = ThemePref(rawValue: UserDefaults.standard.string(forKey: "props.theme.v2") ?? "") ?? .light
    }

    func price(_ american: String?) -> String { Odds.format(american, odds) }
}

@main
struct PropsBagApp: App {
    @StateObject private var session = Session.shared
    @StateObject private var board = BoardModel()
    @StateObject private var picks = PickPrefs()
    @StateObject private var ref = RefData.shared
    @StateObject private var server = ServerConfig.shared
    @StateObject private var prefs = Prefs.shared

    init() {
        // the system's segmented switches take the same look as the app's own: the chosen part in the loud color
        let seg = UISegmentedControl.appearance()
        seg.selectedSegmentTintColor = UIColor(Theme.accent)
        // ...and the track under it is the theme's tan instead of the system's gray wash
        seg.backgroundColor = UIColor(Theme.chip)
        seg.setTitleTextAttributes([.foregroundColor: UIColor(Theme.onAccent)], for: .selected)
        seg.setTitleTextAttributes([.foregroundColor: UIColor(Theme.text)], for: .normal)
        // a screen's title in the bar at the top is the theme's ink, not the system's black
        let bar = UINavigationBar.appearance()
        bar.titleTextAttributes = [.foregroundColor: UIColor(Theme.text)]
        bar.largeTitleTextAttributes = [.foregroundColor: UIColor(Theme.text)]
    }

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
                // the system's own controls take their color from here: words drawn as buttons, the text cursor
                .tint(Theme.link)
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
    @State private var tab: AppTab = .props
    /// counted up when the chosen tab is tapped again: that tab's screen starts over at its first page, at the top
    @State private var fresh: [AppTab: Int] = [:]
    @StateObject private var keys = KeyboardWatch()

    /// the website's admin dashboard holds Settings behind its gear when chat is on: never more than five tabs
    private var settingsInDashboard: Bool { session.isAdmin && session.config.chat }

    private var items: [BottomBarItem] {
        var out = [
            BottomBarItem(tab: .props, title: "Props", symbol: "list.bullet.rectangle"),
            BottomBarItem(tab: .movers, title: "Movers", symbol: "chart.line.uptrend.xyaxis"),
            // the starred props: what used to be two tabs, Watchlist and My picks
            BottomBarItem(tab: .picks, title: "My Picks", symbol: "star", badge: board.watch.count),
        ]
        // the server's Discord chat, when it has one set up
        if session.config.chat { out.append(BottomBarItem(tab: .discord, title: "Discord", symbol: "bubble.left.and.bubble.right")) }
        // for the admin login only (the server refuses everyone else anyway)
        if session.isAdmin { out.append(BottomBarItem(tab: .dashboard, title: "Dashboard", symbol: "person.2.badge.gearshape")) }
        if !settingsInDashboard { out.append(BottomBarItem(tab: .settings, title: "Settings", symbol: "gearshape")) }
        return out
    }

    var body: some View {
        TabView(selection: $tab) {
            page(.props) { BoardView() }
            page(.movers) { MoversView() }
            page(.picks) { MyPicksView() }
            if session.config.chat { page(.discord) { DiscordView() } }
            if session.isAdmin { page(.dashboard) { AdminView(settingsInside: settingsInDashboard) } }
            if !settingsInDashboard { page(.settings) { SettingsView() } }
        }
        // the app's own bar stands where the system's would; every screen's content ends above it
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !keys.up {
                BottomBar(items: items, selection: $tab) { fresh[$0, default: 0] += 1 }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onChange(of: items.map(\.tab)) { _, now in
            if !now.contains(tab) { tab = .props }   // the chosen tab went away (chat switched off, signed in as someone else)
        }
        .task { await board.boot() }
        .sheet(isPresented: $session.offerLink) { ConnectOfferSheet() }
    }

    /// One tab's screen, with the system's bar hidden. The title and symbol are still given to the system, for anything
    /// that reads tabs from it.
    private func page<V: View>(_ which: AppTab, @ViewBuilder _ content: () -> V) -> some View {
        let item = items.first { $0.tab == which }
        return content()
            .id(fresh[which, default: 0])
            .toolbar(.hidden, for: .tabBar)
            .tabItem { Label(item?.title ?? "", systemImage: item?.symbol ?? "circle") }
            .tag(which)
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
                    // the PropsBag badge: a leather shield with nothing around it, so it is drawn as it is; the name is
                    // part of the picture
                    Image("PropsBagLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 210)
                        .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                        .accessibilityLabel("PropsBag")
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
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.edge, lineWidth: Theme.edgeWidth))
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
                .accentFill(RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                .accentFill(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
            Group {
                Section {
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
                        .foregroundStyle(Theme.bad)
                } header: {
                    Text("Account").foregroundStyle(Theme.mute)
                }
                if session.canLink {
                    Section {
                        Text("Connect your Discord account to keep your picks when passwords are switched off.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.mute)
                        ConnectDiscordButton()
                    }
                }
                Section {
                    Picker("Theme", selection: $prefs.theme) {
                        ForEach(ThemePref.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("Odds Format", selection: $prefs.odds) {
                        ForEach(OddsFormat.allCases) { Text($0.label).tag($0) }
                    }
                } header: {
                    Text("Display").foregroundStyle(Theme.mute)
                }
                Section {
                    // a row's value is the softer brown, where the system would use its gray
                    LabeledContent("Lines Last Updated") { Text(board.meta.lastUpdated.map { Fmt.gameTime($0) } ?? "–").foregroundStyle(Theme.mute) }
                    LabeledContent("Server") { Text(server.baseURL.host ?? server.urlString).foregroundStyle(Theme.mute) }
                } header: {
                    Text("Data").foregroundStyle(Theme.mute)
                } footer: {
                    Text("Game times are shown in Central time. Lines and hit rates come from your PropsBag server; injuries come from ESPN's public feed.").foregroundStyle(Theme.mute)
                }
                Section {
                    Text("PropsBag is a research tool. It doesn't place bets, hold money or connect to a sportsbook. My Picks are the props you star: they are saved with your account, and the website shows the same list as its watchlist.")
                        .font(.footnote)
                        .foregroundStyle(Theme.mute)
                }
            }
            // the rows are the color of the app's cards instead of the system's white
            .listRowBackground(Theme.panel)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .themeInk()
            .navigationTitle("Settings")
            .sheet(isPresented: $showOlder) { LinkAccountSheet() }
            .confirmationDialog("Log out of PropsBag?", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("Log Out", role: .destructive) { Task { await session.logout() } }
                Button("Cancel", role: .cancel) {}
            }
    }
}
