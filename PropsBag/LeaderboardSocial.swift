import SwiftUI

// MARK: - Follow and Copy (round 14)
// The Follow button and the three counters under a person's name, the pushed list of followers or of the
// people they follow, and the short banner both screens use for a note. The rules and every word are in
// props-board-site/tests/leaderboard_contract.md, section 10.

// MARK: A note

/// A short message at the bottom of a screen: green for what worked, red for what did not. It goes away
/// after a few seconds, or when it is dismissed.
struct LBNote: Equatable {
    let id = UUID()
    let text: String
    let ok: Bool
}

struct LBNoteBanner: View {
    let note: LBNote
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Label(note.text, systemImage: note.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(note.ok ? Theme.good : Theme.bad)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.mute).frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.leading, 12)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.edge, lineWidth: Theme.edgeWidth))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityElement(children: .combine)
        .task(id: note.id) {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if !Task.isCancelled { dismiss() }
        }
    }
}

// MARK: The Follow button

/// Follow (filled, the accent color) or Following (outlined). A tap on Following stops following, with no question asked.
struct LBFollowButton: View {
    let name: String
    let following: Bool
    let busy: Bool
    var small = false
    let action: () -> Void
    /// fixed sizes, like the rest of the card
    private let scale: CGFloat = 1

    var body: some View {
        Button(action: action) {
            ZStack {
                Text(following ? "Following" : "Follow")
                    .font(.system(size: (small ? 13 : 15) * scale, weight: .semibold))
                    .lineLimit(1)
                    .opacity(busy ? 0 : 1)
                if busy { ProgressView().tint(following ? Theme.accent : Theme.onAccent) }
            }
            .foregroundStyle(following ? Theme.link : Theme.onAccent)
            .padding(.horizontal, small ? 12 : 22)
            .frame(minWidth: (small ? 92 : 150) * scale, minHeight: (small ? 32 : 40) * scale)
            .background(following ? Color.clear : Theme.accent, in: Capsule())
            .overlay(Capsule().strokeBorder(following ? Theme.accent : Theme.rim, lineWidth: following ? 1.5 : Theme.edgeWidth))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(busy)
        .accessibilityLabel(following ? "Following \(name)" : "Follow \(name)")
        .accessibilityHint(following ? "Double tap to stop following" : "")
    }
}

// MARK: The counters

/// Followers, Following and Copies: the number with its label under it, thin lines between. Followers and
/// Following open their list; Copies is only a number.
struct LBCounters: View {
    let person: LBPerson
    let social: LBSocial
    /// fixed sizes, like the rest of the card
    private let scale: CGFloat = 1

    var body: some View {
        HStack(spacing: 0) {
            NavigationLink(value: LBFollowRoute(person: person, kind: "followers")) {
                column(social.followers, social.followers == 1 ? "Follower" : "Followers")
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(LB.plural(social.followers, "Follower", "Followers"))
            .accessibilityHint("Shows the list")
            divider
            NavigationLink(value: LBFollowRoute(person: person, kind: "following")) {
                column(social.following, "Following")
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("\(social.following) Following")
            .accessibilityHint("Shows the list")
            divider
            column(social.copies, social.copies == 1 ? "Copy" : "Copies")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(LB.plural(social.copies, "Copy", "Copies"))
        }
        .padding(.vertical, 2)
    }

    private var divider: some View {
        Rectangle().fill(Theme.line).frame(width: 1, height: 34 * scale)
    }

    private func column(_ n: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text("\(n)")
                .font(.system(size: 20 * scale, weight: .bold)).monospacedDigit()
                .foregroundStyle(Theme.text)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(label)
                .font(.system(size: 12 * scale))
                .foregroundStyle(Theme.mute)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }
}

// MARK: The list of followers or following

@MainActor
final class LBFollowsModel: ObservableObject {
    let route: LBFollowRoute
    @Published private(set) var people: [LBFollowPerson]?
    @Published private(set) var failed = false
    /// the people whose Follow button is waiting for its answer
    @Published private(set) var busy: Set<String> = []
    @Published var note: LBNote?
    private var seq = 0
    private var changes = 0

    init(route: LBFollowRoute) { self.route = route }

    func load() async {
        seq += 1
        let mine = seq, seen = changes
        do {
            let r = try await API.shared.lbFollows(route.person.id, kind: route.kind)
            // a newer request, or a Follow that was answered while this one was on its way, makes this answer old
            guard mine == seq, seen == changes else { return }
            people = r.people
            failed = false
        } catch is CancellationError {
        } catch APIError.unauthorized {
        } catch {
            guard mine == seq else { return }
            if people == nil { failed = true }
        }
    }

    func toggle(_ p: LBFollowPerson) async {
        guard !busy.contains(p.u), !p.me else { return }
        busy.insert(p.u)
        defer { busy.remove(p.u) }
        do {
            let a = try await API.shared.lbFollow(p.u, on: !p.follows)
            changes += 1
            if let i = people?.firstIndex(where: { $0.u == p.u }) { people?[i].follows = a.follows }
        } catch is CancellationError {
        } catch APIError.unauthorized {
        } catch {
            note = LBNote(text: LB.followSentence(error), ok: false)
        }
    }
}

struct LBFollowsView: View {
    let route: LBFollowRoute
    @StateObject private var model: LBFollowsModel

    init(route: LBFollowRoute) {
        self.route = route
        _model = StateObject(wrappedValue: LBFollowsModel(route: route))
    }

    private var title: String { route.kind == "following" ? "Following" : "Followers" }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                if let people = model.people {
                    if people.isEmpty {
                        message(route.kind == "following" ? "Not following anyone yet." : "No followers yet.", icon: "person.2")
                    } else {
                        ForEach(people) { p in row(p) }
                    }
                } else if model.failed {
                    VStack(spacing: 8) {
                        Text("This list is not answering.")
                            .font(.system(size: 14)).foregroundStyle(Theme.mute).multilineTextAlignment(.center)
                        Button("Try Again") { Task { await model.load() } }.frame(minHeight: 44)
                    }
                    .padding(40)
                } else {
                    ProgressView().padding(40)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                    Text(route.person.name).font(.system(size: 12)).foregroundStyle(Theme.mute).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
        }
        .refreshable { await model.load() }
        .task { await model.load() }
        .overlay(alignment: .bottom) {
            if let note = model.note {
                LBNoteBanner(note: note) { model.note = nil }
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.note)
    }

    private func message(_ text: String, icon: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 26)).foregroundStyle(Theme.mute)
            Text(text).font(.system(size: 14)).foregroundStyle(Theme.mute).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(40)
    }

    private func row(_ p: LBFollowPerson) -> some View {
        HStack(spacing: 6) {
            NavigationLink(value: p.person) {
                HStack(spacing: 10) {
                    AvatarView(url: p.avatar, name: p.name, size: 40)
                    Text(p.name)
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(p.name)
            .accessibilityHint("Opens the card")
            if p.me {
                Text("You").font(.system(size: 13)).foregroundStyle(Theme.mute).padding(.trailing, 8)
            } else {
                LBFollowButton(name: p.name, following: p.follows, busy: model.busy.contains(p.u), small: true) {
                    Task { await model.toggle(p) }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.edge, lineWidth: Theme.edgeWidth))
        .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
    }
}
