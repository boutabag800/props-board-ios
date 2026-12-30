import Foundation

// MARK: - Position rank: loading and the screen's state
// The tile on an NHL card and the rank screen it opens. The math is in PosRankMath.swift, the views in
// PosRankViews.swift; the rules are in props-board-site/tests/posrank_contract.md.

extension PRRow {
    /// A board row, cut down to what the rank list uses.
    init(prop p: Prop) {
        var hit: [String: Double] = [:]
        for k in ["h2h", "l5", "l10", "l20", "season"] { if let v = p.hit[k] { hit[k] = v } }
        self.init(player: p.player, team: p.team, stat: p.stat, line: p.line, isMain: p.isMain, books: p.books, game: p.game, hit: hit)
    }
}

/// What the app keeps in memory between visits: a position's table for 30 minutes (5 when the answer was empty,
/// so a job that has not run yet is asked again soon; a failed request is not kept) and today's lines for a stat
/// for 5 minutes. Callers that arrive while a request is out wait for the same answer.
@MainActor
final class PosRankCache {
    static let shared = PosRankCache()
    private struct Kept<T> {
        let value: T
        let until: Date
    }
    private var tables: [String: Kept<PRTable?>] = [:]
    private var tableTasks: [String: Task<PRTable?, Never>] = [:]
    private var lineMaps: [String: Kept<PRLineMap>] = [:]
    private var lineTasks: [String: Task<PRLineMap, Never>] = [:]

    /// the board reads 500 rows a page: a full night can hold more main lines than that in one stat
    private static let pageSize = 500
    private static let pages = 6

    func reset() {
        tables = [:]; lineMaps = [:]
        tableTasks.values.forEach { $0.cancel() }
        lineTasks.values.forEach { $0.cancel() }
        tableTasks = [:]; lineTasks = [:]
    }

    /// The table kept for a position, with no request; nil when none is kept or it is empty.
    func kept(_ pos: String) -> PRTable? {
        guard let k = tables[pos], k.until > Date() else { return nil }
        return k.value
    }

    /// A position's table: nil when the job has not posted it or the request failed.
    func table(_ pos: String) async -> PRTable? {
        guard let letter = PRPos.key(pos) else { return nil }
        if let k = tables[pos], k.until > Date() { return k.value }
        if let task = tableTasks[pos] { return await task.value }
        let task = Task { () -> PRTable? in
            do {
                let t = try await API.shared.posRankTable(letter)
                tables[pos] = Kept(value: t, until: Date().addingTimeInterval(t == nil ? 300 : 1800))
                return t
            } catch {
                return nil   // a failed request is not kept
            }
        }
        tableTasks[pos] = task
        let t = await task.value
        tableTasks[pos] = nil
        return t
    }

    /// Today's main lines for a rank stat, by player. Empty when the board has none or a request failed.
    func lines(_ stat: String) async -> PRLineMap {
        guard let names = PRStat.board[stat] else { return PRLineMap() }
        if let k = lineMaps[stat], k.until > Date() { return k.value }
        if let task = lineTasks[stat] { return await task.value }
        let task = Task { () -> PRLineMap in
            var rows: [PRRow] = []
            for name in names { rows += await Self.readAll(name) }
            let map = prLineMap(rows, names: names)
            lineMaps[stat] = Kept(value: map, until: Date().addingTimeInterval(300))
            return map
        }
        lineTasks[stat] = task
        let m = await task.value
        lineTasks[stat] = nil
        return m
    }

    private static func readAll(_ name: String) async -> [PRRow] {
        var out: [PRRow] = []
        for page in 0..<pages {
            let query = [("sport", "NHL"), ("stat", name), ("alt", "main"), ("side", "both"), ("sort", "game_time"), ("dir", "asc"),
                         ("limit", String(pageSize)), ("offset", String(page * pageSize))]
            let rows = (try? await API.shared.props(query))?.rows ?? []
            out += rows.map { PRRow(prop: $0) }
            if rows.count < pageSize { break }   // a page that is not full is the last
        }
        return out
    }

    /// The league's short name for a club the board or a table names in some other way; nil when the league table does not know it.
    static func club(_ name: String) -> String? { RefData.shared.nhlLeague?.code(matching: name) }
}

// MARK: - The tile's facts

/// The Pos Rank tile on a card: the player's rank over his last 5 games in the card's stat, among his position.
struct PosRankCard {
    let pos: String
    let stat: String
    let table: PRTable
    let me: PRPlayer
    /// 0 when he has not played 5 games
    let rank: Int
    /// how many are ranked over the last 5 games
    let n: Int

    /// "Position rank: 5th of 128 left wings in hits per game over the last 5 games. Opens the rank list."
    var spoken: String {
        let w = PRPos.words[pos]
        let what = "\(PRStat.full(stat).lowercased()) per game over the last 5 games"
        let who = n == 1 ? (w?.single ?? "player") : (w?.plural ?? "players")
        return rank > 0 ? "Position rank: \(Fmt.ordinal(rank)) of \(n) \(who) in \(what). Opens the rank list."
                        : "Position rank: not ranked in \(what). Opens the rank list."
    }

    /// The card's facts for a prop, or nil when there is no tile: not an NHL stat with a rank, no table, or the player is not in it.
    @MainActor static func make(prop p: Prop, skater: HockeySkater?, table t: PRTable?, pos: String) -> PosRankCard? {
        guard let t, let st = PRStat.key(forBoard: p.stat), t.stats.contains(st) else { return nil }
        var me: PRPlayer?
        // a skater is found by the id of his shot table; a goalie (or a skater with no id) by name, and club when two share it
        if st != "sv", let id = skater?.id { me = t.pl.first { $0.id == id } }
        if me == nil {
            let f = prFold(p.player)
            let found = t.pl.filter { prFold($0.n) == f || (t.al[String($0.id)] ?? []).contains(f) }
            let club = PosRankCache.club(p.team)
            me = found.count == 1 ? found[0] : found.first { club != nil && $0.t == club }
        }
        guard let me else { return nil }
        let list = prRank(t, .l5, st)
        return PosRankCard(pos: pos, stat: st, table: t, me: me, rank: list.first { $0.player.id == me.id }?.rank ?? 0, n: list.count)
    }
}

// MARK: - The rank screen's state

/// One row of the list.
struct PosRankRowItem: Identifiable {
    let entry: PREntry
    /// today's line for him, when the board has one
    let line: PRRow?
    let isMine: Bool
    var id: Int { entry.player.id }
}

@MainActor
final class PosRankModel: ObservableObject {
    enum Phase { case loading, ready, failed }
    enum Sheet: String, Identifiable { case games, position; var id: String { rawValue } }

    /// the card's own player: tinted, and not a link
    let mineID: Int
    let minePos: String

    @Published private(set) var pos: String
    @Published private(set) var stat: String
    @Published private(set) var range: PRRange = .l5
    @Published private(set) var phase = Phase.loading
    @Published private(set) var table: PRTable?
    @Published private(set) var lines: PRLineMap?
    @Published private(set) var withLines = false
    @Published private(set) var games = Set<String>()
    @Published private(set) var rows: [PosRankRowItem] = []
    @Published private(set) var rankedCount = 0
    @Published private(set) var days: [PRDay] = []
    /// how many of the picked games the table still lists: the badge on the calendar button
    @Published private(set) var picked = 0
    /// bumped when the list should go back to its top (a new position)
    @Published private(set) var topTick = 0
    @Published var sheet: Sheet?
    @Published var searching = false { didSet { if !searching { query = "" } } }
    @Published var query = "" { didSet { refresh() } }

    /// the stat each side (skaters, goalies) was last on
    private var kept: [String: String] = [:]
    private var linesFor = ""
    private var loadTask: Task<Void, Never>?
    private var linesTask: Task<Void, Never>?

    init(card: PosRankCard) {
        pos = card.pos
        stat = card.stat
        minePos = card.pos
        mineID = card.me.id
        // the card's own table is already in hand: the screen opens on it at once
        table = card.table
        phase = .ready
        refresh()
        needLines()
    }

    // MARK: Words

    var title: String { (PRPos.words[pos]?.title ?? "Player") + " Rank" }
    var rangeLabel: String { range.label(sid: table?.sid ?? "") }
    var subtitle: String { PRStat.full(stat) + " · " + rangeLabel }
    var seasonLabel: String { PRRange.s.label(sid: table?.sid ?? "") }
    var statKeys: [String] { table.map(PRStat.offered) ?? [] }
    var rangeLabels: [(PRRange, String)] { PRRange.allCases.map { ($0, $0.label(sid: table?.sid ?? "")) } }
    var caption: String {
        prCaption(pos: pos, range: range, min: table?.min[range.rawValue], n: rankedCount, shown: rows.count)
    }
    var linesLoading: Bool { lines == nil }

    // MARK: Changes

    func setRange(_ r: PRRange) { range = r; refresh() }

    func setStat(_ s: String) {
        stat = s
        needLines()
        refresh()
    }

    func setWithLines(_ on: Bool) { withLines = on; refresh() }

    func setPosition(_ p: String) {
        guard p != pos, PRPos.key(p) != nil else { return }
        kept[pos == "G" ? "g" : "s"] = stat
        pos = p
        topTick += 1
        load()
    }

    func toggle(game key: String) {
        if games.contains(key) { games.remove(key) } else { games.insert(key) }
        refresh()
    }

    /// A day's tick picks all its games, or clears them when all are picked.
    func toggle(day: PRDay) {
        let all = day.games.allSatisfy { games.contains($0.key) }
        for g in day.games { if all { games.remove(g.key) } else { games.insert(g.key) } }
        refresh()
    }

    func clearGames() { games = []; refresh() }

    func clearFilters() {
        games = []; withLines = false
        query = ""   // the search field stays open, empty
        refresh()
    }

    func isPicked(day: PRDay) -> Bool { !day.games.isEmpty && day.games.allSatisfy { games.contains($0.key) } }

    // MARK: Loading

    /// Loads the table of the position on screen, then draws.
    func load() {
        loadTask?.cancel()
        let want = pos
        if let t = PosRankCache.shared.kept(want) { adopt(t, for: want); return }
        table = nil
        phase = .loading
        refresh()
        loadTask = Task { [weak self] in
            let t = await PosRankCache.shared.table(want)
            guard let self, !Task.isCancelled, self.pos == want else { return }
            if let t { self.adopt(t, for: want) } else { self.phase = .failed; self.refresh() }
        }
    }

    private func adopt(_ t: PRTable, for p: String) {
        table = t
        phase = .ready
        // skaters and goalies have different stats: each side comes back to the one it was on
        if !t.stats.contains(stat) {
            let k = kept[p == "G" ? "g" : "s"]
            stat = k.flatMap { t.stats.contains($0) ? $0 : nil } ?? PRStat.offered(t).first ?? t.stats.first ?? stat
        }
        needLines()
        refresh()
    }

    private func needLines() {
        guard linesFor != stat else { return }
        linesFor = stat
        lines = nil
        let st = stat
        linesTask?.cancel()
        linesTask = Task { [weak self] in
            async let league: Void = RefData.shared.ensureNHL()
            let m = await PosRankCache.shared.lines(st)
            await league
            guard let self, !Task.isCancelled, self.stat == st else { return }
            self.lines = m
            self.refresh()
        }
    }

    // MARK: The list

    static let dayText: (Date) -> String = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = Fmt.central
        f.dateFormat = "EEEE, MMMM d"
        return { f.string(from: $0) }
    }()
    static let timeText: (Date) -> String = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = Fmt.central
        f.dateFormat = "h:mm a"
        return { f.string(from: $0) + " CT" }
    }()

    /// Works out the rows from the picks, the lines and the search. Ranks always count the whole league: the picks and the
    /// search only hide rows.
    private func refresh() {
        guard let t = table, phase == .ready else {
            rows = []; rankedCount = 0; days = []; picked = 0
            return
        }
        days = prDays(t, now: Date(), day: Self.dayText, time: Self.timeText)
        let live = Set(days.flatMap { $0.games.map(\.key) })
        picked = games.filter { live.contains($0) }.count
        let ranked = prRank(t, range, stat)
        rankedCount = ranked.count
        let join = lines.map { prJoin(t, $0, club: { PosRankCache.club($0) }) } ?? [:]
        var out = ranked
        if picked > 0 {
            var clubs = Set<String>()
            for d in days { for g in d.games where games.contains(g.key) { clubs.insert(g.away); clubs.insert(g.home) } }
            out = out.filter { clubs.contains($0.player.t) }
        }
        // while today's lines are on their way nobody is known to lack one: keep everyone
        if withLines, lines != nil { out = out.filter { join[$0.player.id] != nil } }
        let q = prFold(query)
        if !q.isEmpty { out = out.filter { prFold($0.player.n).contains(q) || prFold($0.player.t) == q } }
        rows = out.map { PosRankRowItem(entry: $0, line: join[$0.player.id], isMine: pos == minePos && $0.player.id == mineID) }
    }
}
