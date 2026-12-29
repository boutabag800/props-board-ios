import SwiftUI
import UIKit

// MARK: - Admin dashboard
// The website's admin dashboard as a tab: accounts, sign-up requests and password resets. The
// tab is only shown to the admin login, and the server refuses these calls for anyone else.

/// The server's rules for usernames and passwords, checked here first so the message is a full
/// sentence, and a generator for temporary passwords that always passes them.
enum Credentials {
    // no look-alikes: 0 and O, 1 and l and I are left out
    private static let letters = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz")
    private static let digits = Array("23456789")

    /// Twelve characters, always with letters and numbers, from the system's secure random source.
    static func temporaryPassword() -> String {
        var rng = SystemRandomNumberGenerator()
        var chars = (0..<9).map { _ in letters.randomElement(using: &rng)! } + (0..<3).map { _ in digits.randomElement(using: &rng)! }
        chars.shuffle(using: &rng)
        return String(chars)
    }

    /// nil when the username is one the server accepts.
    static func usernameProblem(_ name: String) -> String? {
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789._-")
        if name == "admin" { return "\"admin\" is the admin login and can't be used for an account." }
        if name.count < 2 || name.count > 24 || !name.allSatisfy({ allowed.contains($0) }) {
            return "A username is 2 to 24 characters: lowercase letters, numbers, dots, dashes and underscores."
        }
        return nil
    }

    /// nil when the password is one the server accepts.
    static func passwordProblem(_ password: String, username: String) -> String? {
        if password.count < 10 { return "The password must be at least 10 characters." }
        if password.count > 128 { return "The password is too long (128 characters at most)." }
        let ascii = password.unicodeScalars
        if !ascii.contains(where: { ("a"..."z").contains($0) || ("A"..."Z").contains($0) }) || !ascii.contains(where: { ("0"..."9").contains($0) }) {
            return "The password needs at least one letter and one number."
        }
        if !username.isEmpty, password.lowercased().contains(username.lowercased()) { return "The password can't contain the username." }
        return nil
    }
}

@MainActor
final class AdminModel: ObservableObject {
    struct Notice: Equatable {
        let text: String
        let ok: Bool
    }

    /// A password the admin has just set for someone. Shown once so it can be passed on, then forgotten.
    struct Issued: Equatable {
        let username: String
        let password: String
    }

    @Published private(set) var users: [AdminUser] = []
    @Published private(set) var requests: [SignupRequest] = []
    @Published private(set) var loadedOnce = false
    @Published private(set) var busy = false
    @Published var notice: Notice?
    @Published var issued: Issued?

    func load() async {
        defer { loadedOnce = true }
        do {
            users = try await API.shared.adminUsers()
        } catch {
            notice = Notice(text: Self.sentence(error), ok: false)
        }
        // no requests is the usual case; a failure here just leaves the section out, as on the website
        requests = (try? await API.shared.adminRequests()) ?? []
    }

    func exists(_ username: String) -> Bool { users.contains { $0.username == username } }

    /// Adds an account, or gives an existing one a new password. Returns true when the server took it.
    func save(username: String, password: String) async -> Bool {
        let existed = exists(username)
        return await run(existed ? "Password replaced for \(username)." : "Added \(username).") {
            try await API.shared.adminSaveUser(username, password: password)
            self.issued = Issued(username: username, password: password)
        }
    }

    /// Sets a new password and signs that person out everywhere.
    func setPassword(_ username: String, to password: String, generated: Bool) async {
        _ = await run(generated ? "Password reset for \(username)." : "Password set for \(username).") {
            try await API.shared.adminResetPassword(username, password: password)
            if generated { self.issued = Issued(username: username, password: password) }
        }
    }

    func remove(_ username: String) async {
        _ = await run("Removed \(username).") { try await API.shared.adminRemoveUser(username) }
    }

    func answer(_ request: SignupRequest, approve: Bool) async {
        _ = await run("\(approve ? "Approved" : "Denied") \(request.username).") {
            try await API.shared.adminAnswerRequest(request.username, approve: approve)
        }
    }

    private func run(_ done: String, _ work: () async throws -> Void) async -> Bool {
        busy = true
        notice = nil
        issued = nil
        defer { busy = false }
        do {
            try await work()
            await load()
            notice = Notice(text: done, ok: true)
            return true
        } catch {
            await load()   // the list may have changed anyway, for example a request that was already answered
            notice = Notice(text: Self.sentence(error), ok: false)
            return false
        }
    }

    /// The server words its errors as fragments ("no such user"). Shown as a sentence.
    static func sentence(_ error: Error) -> String {
        var s = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = s.first else { return "Something went wrong. Try again." }
        s = first.uppercased() + s.dropFirst()
        if let last = s.last, !".!?".contains(last) { s += "." }
        return s
    }
}

struct AdminView: View {
    @StateObject private var model = AdminModel()
    @State private var newName = ""
    @State private var newPassword = ""
    @State private var search = ""
    @State private var copied = false
    @State private var ask: Question?
    @State private var setFor: AdminUser?
    @State private var typedPassword = ""
    @FocusState private var focus: Field?

    private enum Field { case name, password }

    /// Something that needs a yes before it happens.
    private enum Question: Identifiable {
        case replace(String, String)
        case reset(AdminUser)
        case remove(AdminUser)
        case deny(SignupRequest)

        var id: String {
            switch self {
            case .replace(let u, _): return "replace:" + u
            case .reset(let u): return "reset:" + u.username
            case .remove(let u): return "remove:" + u.username
            case .deny(let r): return "deny:" + r.username
            }
        }

        var title: String {
            switch self {
            case .replace(let u, _): return "\(u) already has an account. Replace the password?"
            case .reset(let u): return "Reset the password for \(u.username)?"
            case .remove(let u): return "Remove \(u.username)? They will lose access."
            case .deny(let r): return "Deny and delete the request from \(r.username)?"
            }
        }

        var action: String {
            switch self {
            case .replace: return "Replace Password"
            case .reset: return "Reset Password"
            case .remove: return "Remove Account"
            case .deny: return "Deny Request"
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    tiles
                    if let notice = model.notice { banner(notice) }
                    if let issued = model.issued { issuedCard(issued) }
                    addCard
                    if !model.requests.isEmpty { requestsCard }
                    accountsCard
                    Text("The admin login is not listed here; its password is the SITE_PASSWORD secret in Cloudflare. Resetting a password logs that person out of every device straight away. Removing an account blocks it within about a minute.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.mute)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Admin Dashboard")
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await model.load() }
            .task { await model.load() }
            // a password on screen does not outlive the visit to this tab
            .onDisappear { model.issued = nil; copied = false }
            .confirmationDialog(ask?.title ?? "", isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), titleVisibility: .visible, presenting: ask) { q in
                Button(q.action, role: .destructive) { confirm(q) }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Set Password", isPresented: Binding(get: { setFor != nil }, set: { if !$0 { setFor = nil; typedPassword = "" } }), presenting: setFor) { user in
                TextField("New Password", text: $typedPassword)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Set Password") {
                    let password = typedPassword
                    typedPassword = ""
                    if let problem = Credentials.passwordProblem(password, username: user.username) {
                        model.notice = .init(text: problem, ok: false)
                    } else {
                        Task { await model.setPassword(user.username, to: password, generated: false) }
                    }
                }
                Button("Cancel", role: .cancel) { typedPassword = "" }
            } message: { user in
                Text("New password for \(user.username): at least 10 characters, with a letter and a number. It signs them out of every device.")
            }
        }
    }

    private func confirm(_ q: Question) {
        copied = false
        switch q {
        case .replace(let name, let password):
            Task { if await model.save(username: name, password: password) { newName = ""; newPassword = "" } }
        case .reset(let user):
            Task { await model.setPassword(user.username, to: Credentials.temporaryPassword(), generated: true) }
        case .remove(let user):
            Task { await model.remove(user.username) }
        case .deny(let request):
            Task { await model.answer(request, approve: false) }
        }
    }

    // MARK: Summary

    private var tiles: some View {
        let week = Date().addingTimeInterval(-7 * 86400)
        return HStack(spacing: 8) {
            tile(model.loadedOnce ? "\(model.users.count)" : "–", "Accounts")
            tile(model.loadedOnce ? "\(model.users.filter { ($0.lastLogin ?? .distantPast) > week }.count)" : "–", "Signed In, Last 7 Days")
            tile(model.loadedOnce ? "\(model.users.filter { $0.lastLogin == nil }.count)" : "–", "Never Signed In")
        }
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(size: 22, weight: .bold)).monospacedDigit().foregroundStyle(Theme.text)
            Text(label).font(.system(size: 11)).foregroundStyle(Theme.mute).multilineTextAlignment(.center).lineLimit(2)
        }
        .frame(maxWidth: .infinity, minHeight: 58)
        .card(10)
    }

    private func banner(_ notice: AdminModel.Notice) -> some View {
        Label(notice.text, systemImage: notice.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(notice.ok ? Theme.good : Theme.bad)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(10)
    }

    /// The password just set for someone, shown once so the admin can pass it on.
    private func issuedCard(_ issued: AdminModel.Issued) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(text: "New Password")
            Text("For **\(issued.username)**. Shown once, so send it to them privately.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.mute)
            HStack(spacing: 10) {
                Text(issued.password)
                    .font(.system(size: 18, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.text)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
                Button(copied ? "Copied" : "Copy") {
                    // kept on this device and cleared from the clipboard after two minutes
                    UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: issued.password]],
                                                  options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                    copied = true
                }
                .font(.system(size: 14, weight: .semibold))
                Button {
                    model.issued = nil
                    copied = false
                } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.mute).frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Hide the password")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.accent.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
    }

    // MARK: Add account

    private var addCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(text: "Add Account")
            TextField("Username", text: $newName)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: .name)
                .submitLabel(.next)
                .onSubmit { focus = .password }
                .adminField()
            HStack(spacing: 8) {
                TextField("Password", text: $newPassword)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 16, design: .monospaced))
                    .focused($focus, equals: .password)
                    .adminField()
                Button("Generate") { newPassword = Credentials.temporaryPassword() }
                    .font(.system(size: 14, weight: .semibold))
            }
            Text("Usernames: 2 to 24 lowercase letters, numbers, dots, dashes or underscores. Passwords: at least 10 characters, with a letter and a number.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.mute)
            Button {
                add()
            } label: {
                Group {
                    if model.busy { ProgressView().tint(Theme.onAccent) } else { Text("Add Account").font(.system(size: 15, weight: .semibold)) }
                }
                .frame(maxWidth: .infinity, minHeight: 42)
                .foregroundStyle(Theme.onAccent)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(model.busy || newName.isEmpty || newPassword.isEmpty)
            .opacity(newName.isEmpty || newPassword.isEmpty ? 0.6 : 1)
        }
        .card()
    }

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespaces).lowercased(), password = newPassword
        focus = nil
        copied = false
        if let problem = Credentials.usernameProblem(name) ?? Credentials.passwordProblem(password, username: name) {
            model.notice = .init(text: problem, ok: false)
            return
        }
        if model.exists(name) {
            ask = .replace(name, password)
            return
        }
        Task { if await model.save(username: name, password: password) { newName = ""; newPassword = "" } }
    }

    // MARK: Sign-up requests

    private var requestsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardTitle(text: "Sign-Up Requests").padding(.bottom, 4)
            ForEach(model.requests) { request in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(request.username).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                        Spacer(minLength: 6)
                        Text("Requested \(Self.ago(request.requested))").font(.system(size: 12)).foregroundStyle(Theme.mute)
                    }
                    if !request.note.isEmpty {
                        Text(request.note).font(.system(size: 13)).foregroundStyle(Theme.mute)
                    }
                    HStack(spacing: 10) {
                        Button {
                            copied = false
                            Task { await model.answer(request, approve: true) }
                        } label: {
                            Text("Approve")
                                .font(.system(size: 14, weight: .semibold))
                                .padding(.horizontal, 14)
                                .frame(minHeight: 34)
                                .foregroundStyle(Theme.onAccent)
                                .background(Theme.accent, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        Button("Deny", role: .destructive) { ask = .deny(request) }
                            .font(.system(size: 14))
                    }
                    .disabled(model.busy)
                }
                .padding(.vertical, 9)
                .overlay(alignment: .top) { Rectangle().fill(Theme.fill).frame(height: 1) }
            }
        }
        .card()
    }

    // MARK: Accounts

    private var shown: [AdminUser] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty ? model.users : model.users.filter { $0.username.contains(q) }
    }

    private var accountsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardTitle(text: "Accounts").padding(.bottom, 6)
            TextField("Search", text: $search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .adminField()
                .padding(.bottom, 4)
            if !model.loadedOnce {
                ProgressView().frame(maxWidth: .infinity).padding(20)
            } else if shown.isEmpty {
                Text(search.isEmpty ? "No accounts yet." : "No accounts match.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.mute)
                    .padding(.vertical, 10)
            }
            ForEach(shown) { user in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(user.username).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                        Text(detail(user)).font(.system(size: 12)).foregroundStyle(Theme.mute)
                    }
                    Spacer(minLength: 6)
                    Menu {
                        Button("Reset Password", systemImage: "arrow.clockwise") { ask = .reset(user) }
                        Button("Set Password…", systemImage: "key") { typedPassword = ""; setFor = user }
                        Button("Remove Account", systemImage: "trash", role: .destructive) { ask = .remove(user) }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 20))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 40, height: 40)
                    }
                    .disabled(model.busy)
                    .accessibilityLabel("Manage \(user.username)")
                }
                .padding(.vertical, 5)
                .overlay(alignment: .top) { Rectangle().fill(Theme.fill).frame(height: 1) }
            }
        }
        .card()
    }

    private func detail(_ user: AdminUser) -> String {
        var parts: [String] = []
        if let created = user.created { parts.append("Created \(created.formatted(date: .numeric, time: .omitted))") }
        parts.append(user.lastLogin == nil ? "Never signed in" : "Last sign-in \(Self.ago(user.lastLogin))")
        return parts.joined(separator: " · ")
    }

    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f
    }()

    /// "just now", "5 minutes ago", "3 days ago"
    static func ago(_ date: Date?) -> String {
        guard let date else { return "at an unknown time" }
        if Date().timeIntervalSince(date) < 90 { return "just now" }
        return relative.localizedString(for: date, relativeTo: Date())
    }
}

private struct AdminField: ViewModifier {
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
    fileprivate func adminField() -> some View { modifier(AdminField()) }
}
