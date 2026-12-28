import Foundation

/// Everything behind one prop's detail screen: the game log, line history, how the opponent has
/// defended the stat, and (for basketball) minutes, teammates and shot zones.
@MainActor
final class DetailModel: ObservableObject {
    @Published private(set) var row: Prop
    @Published private(set) var data = DetailData()
    @Published private(set) var loaded = false
    @Published private(set) var history: [LinePoint] = []
    @Published private(set) var opp = OppStatResponse()
    @Published private(set) var card: NBACard?
    @Published private(set) var zones: ZonesResponse?
    @Published private(set) var lineups: [LineupTeam?] = []

    /// H2H, L5, L10, L20, Season or Prev
    @Published var window = "L10" { didSet { selected = nil } }
    @Published var side: Side { didSet { selected = nil } }
    /// index of the tapped bar in `bars`
    @Published var selected: Int?

    // game filters
    @Published var homeAway = "" { didSet { selected = nil } }
    @Published var b2bOnly = false { didSet { selected = nil } }
    @Published var minMinutes = "" { didSet { selected = nil } }
    @Published var dvpTier = "" { didSet { selected = nil } }
    @Published var without = "" { didSet { selected = nil } }

    @Published var trend = "minutes"
    @Published var vsStat = "points"

    private var token = 0

    static let windowKeys = ["H2H", "L5", "L10", "L20", "Season", "Prev"]
    private static let posMap = ["PG": "G", "SG": "G", "G": "G", "GF": "G", "SF": "F", "PF": "F", "F": "F", "FC": "F", "C": "C"]

    init(row: Prop, side: Side) {
        self.row = row
        self.side = side
    }

    var isBasketball: Bool { Teams.basketball.contains(row.sport) }
    var line: Double { row.line ?? 0 }
    func wins(_ v: Double) -> Bool { side == .over ? v > line : v < line }

    /// G, F or C: from the player card when it has loaded, else from the defence tables.
    var position: String? {
        if let p = card.flatMap({ DetailModel.posMap[$0.pos.uppercased()] }) { return p }
        return RefData.shared.position(of: row.player, sport: row.sport)
    }

    var matchup: MatchupInfo? { RefData.shared.matchup(for: row, pos: position) }

    // MARK: Loading

    /// Switches to another stat for the same player and game.
    func show(_ p: Prop, side newSide: Side) {
        guard p.id != row.id else { return }
        row = p
        side = newSide
        data = DetailData(); history = []; opp = OppStatResponse(); card = nil; zones = nil
        loaded = false
        clearFilters()
        Task { await load() }
    }

    func load() async {
        token += 1
        let mine = token
        let p = row
        let detailTask = Task { try? await API.shared.detail(p) }
        let historyTask = Task { try? await API.shared.lineHistory(p) }
        let oppTask = Task<OppStatResponse?, Never> {
            if p.game.isEmpty { return nil }
            return try? await API.shared.oppStat(p)
        }
        let d = await detailTask.value, h = await historyTask.value, o = await oppTask.value
        guard mine == token else { return }
        data = d ?? DetailData()
        history = h ?? []
        opp = o ?? OppStatResponse()
        loaded = true

        // Slower extras: each card fills in when its data arrives.
        Task { await RefData.shared.ensureInjuries(p.sport) }
        Task { await RefData.shared.ensureDvP(p.sport) }
        if lineups.isEmpty, let teams = DetailModel.lineupKey(p) {
            Task { [weak self] in
                let l = try? await API.shared.lineup(sport: p.sport, teams: teams)
                guard let self, mine == self.token else { return }
                self.lineups = l ?? []
            }
        }
        if isBasketball {
            Task { [weak self] in
                guard var c = try? await API.shared.nbaCard(p) else { return }
                guard let self, mine == self.token else { return }
                c.mates = c.mates.filter { Fmt.norm($0.player) != Fmt.norm(p.player) }
                self.card = c
            }
        }
        if p.sport == "NBA" {
            let oppName = data.opp ?? p.opp
            Task { [weak self] in
                let z = try? await API.shared.zones(p, opp: oppName)
                guard let self, mine == self.token else { return }
                self.zones = z
            }
        }
    }

    /// The two team keys the lineup endpoint expects: nickname for pro leagues, full name for college.
    private static func lineupKey(_ p: Prop) -> String? {
        guard ["NBA", "NFL", "NHL", "NCAAB"].contains(p.sport) else { return nil }
        let keys = p.game.components(separatedBy: " @ ").map { name -> String in
            p.sport == "NCAAB" ? String(Fmt.norm(name).prefix(48)) : Fmt.norm(Fmt.lastToken(name))
        }.filter { !$0.isEmpty }
        return keys.isEmpty ? nil : keys.joined(separator: ",")
    }

    // MARK: Game filters

    var filtersActive: Bool {
        !homeAway.isEmpty || b2bOnly || Double(minMinutes) != nil || !dvpTier.isEmpty || !without.isEmpty
    }

    func clearFilters() {
        homeAway = ""; b2bOnly = false; minMinutes = ""; dvpTier = ""; without = ""
    }

    /// Teammates with enough games to make a with/without split meaningful.
    var mateOptions: [Mate] { (card?.mates ?? []).filter { $0.games.count >= 10 } }

    var averageMinutes: Int? {
        guard let g = card?.extra["minutes"]?.games, !g.isEmpty else { return nil }
        return Int(Fmt.mean(g.prefix(10).map(\.value)).rounded())
    }

    /// This season's games after the filters above.
    var baseGames: [GameVal] {
        guard filtersActive else { return data.games }
        var minutes: [String: Double] = [:]
        for g in card?.extra["minutes"]?.games ?? [] { minutes[g.meta] = g.value }
        var dates = Set(data.games.map(\.date))
        for mate in card?.mates ?? [] { for g in mate.games { dates.insert(g.date) } }
        let mateGames: Set<String>? = without.isEmpty ? nil
            : (card?.mates.first { $0.player == without }).map { Set($0.games.map(\.meta)) }
        let wantedMinutes = Double(minMinutes)
        let pos = position
        let cal = Calendar(identifier: .gregorian)

        return data.games.filter { g in
            if homeAway == "Away" && !g.isAway { return false }
            if homeAway == "Home" && g.isAway { return false }
            if b2bOnly {
                guard let d = Fmt.seasonDate(g.meta, sport: row.sport),
                      let prev = cal.date(byAdding: .day, value: -1, to: d) else { return false }
                let c = cal.dateComponents([.month, .day], from: prev)
                if !dates.contains("\(c.month ?? 0)/\(c.day ?? 0)") { return false }
            }
            if let wanted = wantedMinutes {
                guard let played = minutes[g.meta], played >= wanted else { return false }
            }
            if !dvpTier.isEmpty {
                guard let pos, let r = RefData.shared.rank(sport: row.sport, stat: row.stat, pos: pos, teamKey: g.opp) else { return false }
                let tier = r.rank > 20 ? "W" : r.rank > 10 ? "A" : "S"
                if tier != dvpTier { return false }
            }
            if let mateGames, mateGames.contains(g.meta) { return false }
            return true
        }
    }

    // MARK: The chart

    private var source: [GameVal] {
        switch window {
        case "H2H": return data.h2h
        case "Prev": return data.prev.map { GameVal(value: $0, meta: "") }
        default: return baseGames
        }
    }

    private var limit: Int {
        switch window {
        case "L5": return 5
        case "L10": return 10
        case "L20": return 20
        default: return Int.max
        }
    }

    /// The games the headline numbers cover, newest first.
    var sample: [GameVal] { Array(source.prefix(limit)) }
    /// The same games, oldest to newest, for the chart.
    var bars: [GameVal] { sample.reversed() }
    var hits: Int { sample.filter { wins($0.value) }.count }
    var pct: Double? { sample.isEmpty ? nil : 100 * Double(hits) / Double(sample.count) }
    var average: Double? { sample.isEmpty ? nil : Fmt.mean(sample.map(\.value)) }
    var median: Double? { Fmt.median(sample.map(\.value)) }

    private func rate(_ games: [GameVal], _ n: Int) -> Double? {
        let a = games.prefix(n)
        return a.isEmpty ? nil : 100 * Double(a.filter { wins($0.value) }.count) / Double(a.count)
    }

    func label(_ key: String) -> String {
        switch key {
        case "Season": return Fmt.seasonLabel(row.sport)
        case "Prev": return Fmt.seasonLabel(row.sport, back: 1)
        default: return key
        }
    }

    func rate(for key: String) -> Double? {
        let base = baseGames
        switch key {
        case "H2H": return rate(data.h2h, Int.max)
        case "L5": return rate(base, 5)
        case "L10": return rate(base, 10)
        case "L20": return rate(base, 20)
        case "Season": return rate(base, Int.max)
        default: return rate(data.prev.map { GameVal(value: $0, meta: "") }, Int.max)
        }
    }

    // MARK: Line movement

    struct LineSnapshot: Identifiable {
        let id: String
        let date: Date?
        let line: Double
    }

    struct LineChange: Identifiable {
        let id: Int
        let book: String
        let when: Date?
        let line: Double?
        let delta: Double
        let odds: String?
    }

    /// The consensus (median) line at each time the lines were recorded, oldest first.
    var lineSnapshots: [LineSnapshot] {
        let grouped = Dictionary(grouping: history, by: \.seenAt)
        return grouped.keys.sorted().compactMap { t in
            let lines = (grouped[t] ?? []).compactMap(\.line).sorted()
            guard !lines.isEmpty else { return nil }
            return LineSnapshot(id: t, date: Fmt.parseISO(t), line: lines[lines.count / 2])
        }
    }

    /// Every time one book moved its line or its Over price, newest first.
    var lineChanges: [LineChange] {
        var last: [String: LinePoint] = [:]
        var out: [LineChange] = []
        for p in history {
            if let prev = last[p.book], prev.line != p.line || prev.overOdds != p.overOdds {
                out.append(LineChange(id: out.count, book: p.book, when: p.seenDate, line: p.line,
                                      delta: (p.line ?? 0) - (prev.line ?? 0), odds: p.overOdds))
            }
            last[p.book] = p
        }
        return out.reversed()
    }

    // MARK: Basketball extras

    /// Team game dates this season (any date at least four players on the roster logged a game),
    /// each marked with whether this player played. Oldest first.
    var teamGames: [(date: String, played: Bool)] {
        guard let card, !card.mates.isEmpty else { return [] }
        let mine = Set(data.games.map(\.date))
        var counts: [String: Int] = [:]
        var when: [String: Date] = [:]
        for games in [data.games] + card.mates.map(\.games) {
            for d in Set(games.map(\.date)) { counts[d, default: 0] += 1 }
            for g in games where when[g.date] == nil {
                if let dt = Fmt.seasonDate(g.meta, sport: row.sport) { when[g.date] = dt }
            }
        }
        return counts.filter { $0.value >= 4 }.keys
            .sorted { (when[$0] ?? .distantPast) < (when[$1] ?? .distantPast) }
            .map { ($0, mine.contains($0)) }
    }

    struct MateSplit: Identifiable {
        let id: String
        let player: String
        /// share of these games in which the teammate matched or beat his own season average
        let pct: Int
        let averageIn: Double
        let averageAll: Double
        /// the last ten of those games, oldest first
        let recent: [Double]
        let games: Int
    }

    /// How each teammate has done in the games where this prop hit.
    var mateSplits: [MateSplit] {
        guard let card, !card.mates.isEmpty else { return [] }
        let hitGames = Set(data.games.filter { wins($0.value) }.map(\.meta))
        guard hitGames.count >= 3 else { return [] }
        var out: [MateSplit] = []
        for mate in card.mates where mate.games.count >= 10 {
            let all = Fmt.mean(mate.games.map(\.value))
            let vals = mate.games.filter { hitGames.contains($0.meta) }.map(\.value)
            guard vals.count >= 3 else { continue }
            let pct = Int((100 * Double(vals.filter { $0 >= all }.count) / Double(vals.count)).rounded())
            out.append(MateSplit(id: mate.player, player: mate.player, pct: pct, averageIn: Fmt.mean(vals),
                                 averageAll: all, recent: Array(vals.prefix(10).reversed()), games: vals.count))
        }
        return Array(out.sorted { $0.pct > $1.pct }.prefix(7))
    }

    var hitGameCount: Int { data.games.filter { wins($0.value) }.count }

    struct OutSplit: Identifiable {
        let id: String
        let player: String
        let with: Double
        let without: Double
        let gamesWithout: Int
    }

    /// For teammates currently listed as out: this player's average with and without them.
    var outSplits: [OutSplit] {
        guard let card else { return [] }
        var out: [OutSplit] = []
        for team in RefData.shared.injuries(for: row) {
            for inj in team.injuries where inj.status.lowercased().contains("out") {
                guard let mate = card.mates.first(where: { Fmt.norm($0.player) == Fmt.norm(inj.name) }) else { continue }
                let played = Set(mate.games.map(\.meta))
                let with = data.games.filter { played.contains($0.meta) }.map(\.value)
                let without = data.games.filter { !played.contains($0.meta) }.map(\.value)
                guard with.count >= 3, without.count >= 3 else { continue }
                out.append(OutSplit(id: inj.name, player: inj.name, with: Fmt.mean(with), without: Fmt.mean(without), gamesWithout: without.count))
            }
        }
        return out
    }
}
