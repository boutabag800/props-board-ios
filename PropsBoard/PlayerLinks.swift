import SwiftUI

// MARK: - Player links
// Wherever a card names another player, the name opens that player's own card when he has props on
// the board. The list of who is on the board is one call per sport per session (RefData).

/// One entry of GET /api/players: a name and a team, as the board has them.
struct BoardPlayer: Hashable, Decodable {
    let name: String
    let team: String
    /// the roster position (football's list sends it as a third item); "" when the server has none or does not settle it
    let position: String

    init(name: String, team: String, position: String = "") {
        self.name = name
        self.team = team
        self.position = position
    }

    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        name = try c.decode(String.self)
        team = (try? c.decode(String.self)) ?? ""
        position = (try? c.decode(String.self)) ?? ""
    }
}

struct PlayersResponse: Decodable {
    let players: [BoardPlayer]
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        players = c.arr("players")
    }
}

/// The board's players for one sport, ready to be matched by name.
struct BoardPlayerIndex {
    let players: [BoardPlayer]
    private let byKey: [String: [Int]]

    private static let suffixes: Set<String> = ["jr", "sr", "ii", "iii", "iv", "v"]

    /// letters only, lower case; the words with and without a Jr., Sr., II ... at the end
    private static func words(_ name: String) -> (all: [String], bare: [String]) {
        let all = name.split(separator: " ").map { Hockey.fold(String($0)) }.filter { !$0.isEmpty }
        let bare = all.count > 1 ? all.filter { !suffixes.contains($0) } : all
        return (all, bare.isEmpty ? all : bare)
    }

    init(_ list: [BoardPlayer]) {
        players = list
        var keys: [String: [Int]] = [:]
        for (i, p) in list.enumerated() {
            let w = Self.words(p.name)
            var mine = Set([w.all.joined(), w.bare.joined()])
            // "D. Sterling": the first initial and the rest of the name
            if let first = w.bare.first, w.bare.count > 1 {
                mine.insert(String(first.prefix(1)) + w.bare.dropFirst().joined())
            }
            for k in mine where !k.isEmpty { keys[k, default: []].append(i) }
        }
        byKey = keys
    }

    private static func sameTeam(_ a: String, _ b: String) -> Bool {
        let x = Hockey.fold(a), y = Hockey.fold(b)
        return x == y || Teams.dataKey(a) == Teams.dataKey(b)
    }

    /// The one board player this name stands for, or nil when there is none or more than one.
    /// `team`, when the card knows it, has to match too.
    func match(_ name: String, team: String? = nil) -> BoardPlayer? {
        let w = Self.words(name)
        var found = Set<Int>()
        for k in Set([w.all.joined(), w.bare.joined()]) where !k.isEmpty { found.formUnion(byKey[k] ?? []) }
        var hits = found.map { players[$0] }
        if let team, !team.isEmpty { hits = hits.filter { Self.sameTeam($0.team, team) } }
        return Set(hits).count == 1 ? hits[0] : nil
    }
}

/// Which player a tapped name stands for, and which stat to open him on.
struct PlayerRequest {
    let name: String
    let sport: String
    let stat: String
}

private struct OpenPlayerKey: EnvironmentKey {
    static let defaultValue: ((PlayerRequest) -> Void)? = nil
}

extension EnvironmentValues {
    /// Set by the player card: opens another player's card on top of it.
    var openPlayer: ((PlayerRequest) -> Void)? {
        get { self[OpenPlayerKey.self] }
        set { self[OpenPlayerKey.self] = newValue }
    }
}

/// A name that opens that player's card when he is on the board. Otherwise it is the plain label.
/// The label is given whether it is a link, so it can leave its own colour alone when it is not.
struct PlayerLink<Label: View>: View {
    /// the name as the card shows it, then other spellings to try
    let names: [String]
    var team: String?
    let sport: String
    /// the stat of the card being read: the new card opens on it when the player has it
    let stat: String
    /// the player the card is about: never a link on his own card
    let own: String
    @ViewBuilder let label: (Bool) -> Label
    @EnvironmentObject private var ref: RefData
    @Environment(\.openPlayer) private var open

    init(_ name: String, aliases: [String] = [], team: String? = nil, sport: String, stat: String, own: String,
         @ViewBuilder label: @escaping (Bool) -> Label) {
        self.names = [name] + aliases
        self.team = team
        self.sport = sport
        self.stat = stat
        self.own = own
        self.label = label
    }

    private var target: BoardPlayer? {
        guard open != nil, let index = ref.boardPlayers[sport] else { return nil }
        let me = Fmt.norm(own)
        if names.contains(where: { Fmt.norm($0) == me }) { return nil }
        for n in names {
            if let hit = index.match(n, team: team), Fmt.norm(hit.name) != me { return hit }
        }
        return nil
    }

    var body: some View {
        Group {
            if let target {
                Button {
                    open?(PlayerRequest(name: target.name, sport: sport, stat: stat))
                } label: {
                    label(true).foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens that player's card.")
            } else {
                label(false)
            }
        }
        .task(id: sport) { await ref.ensurePlayers(sport) }
    }
}

// MARK: - Opening the other player's card

/// Gives the screen it is put on the ability to open another player's card on top of itself: it
/// finds the props the board has for the player and pushes his card, on the same stat as the card
/// being read when he has it, else his first prop. Back returns to the screen the name was tapped on.
struct PlayerLinkHost: ViewModifier {
    /// a sheet on this screen that has to close before the card is pushed under it
    var closing: Binding<Bool>?
    @EnvironmentObject private var board: BoardModel
    @State private var linked: Linked?

    private struct Linked: Hashable {
        let prop: Prop
        let siblings: [Prop]
    }

    func body(content: Content) -> some View {
        content
            .navigationDestination(item: $linked) { l in
                DetailView(row: l.prop, side: board.filters.side(for: l.prop), siblings: l.siblings)
            }
            .environment(\.openPlayer) { open($0) }
    }

    private func open(_ r: PlayerRequest) {
        Task {
            guard let resp = try? await API.shared.props([("sport", r.sport), ("search", r.name), ("side", "both"), ("limit", "500")]) else { return }
            let rows = resp.rows.filter { $0.player == r.name }
            guard let pick = rows.first(where: { $0.stat == r.stat && $0.isMain }) ?? rows.first(where: { $0.stat == r.stat })
                    ?? rows.first(where: { $0.isMain }) ?? rows.first else { return }
            let siblings = rows.filter { $0.game == pick.game }
            // a name tapped in a sheet: close the sheet first, the card is pushed underneath it
            if let closing, closing.wrappedValue {
                closing.wrappedValue = false
                try? await Task.sleep(nanoseconds: 450_000_000)
            }
            linked = Linked(prop: pick, siblings: siblings)
        }
    }
}

extension View {
    func playerLinks(closing: Binding<Bool>? = nil) -> some View { modifier(PlayerLinkHost(closing: closing)) }
}
