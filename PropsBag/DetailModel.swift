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
    /// The hockey cards' data: nil for other sports, goalies and skaters without a table.
    @Published private(set) var hockey: HockeyContext?
    private var hockeyKey = ""
    /// The Pos Rank tile's facts (NHL, skaters and goalies): nil when the stat has no rank, the table is missing or the player is not in it.
    @Published private(set) var posRank: PosRankCard?
    /// The college basketball tables for this player and game: nil for other sports and when the job has not posted them.
    @Published private(set) var college: CollegeContext?
    private var collegeKey = ""
    /// The player's own photo for the top of the card, when one of the card's tables has one: a hockey skater's headshot
    /// from his shot table (the daily hockey job takes its address from the NHL's feed), a goalie's from his position's
    /// rank table, a college player's from ESPN. nil for everyone else, who keep the initials disc.
    var photo: URL? {
        if let u = hockey?.skater.headshot { return u }
        if let s = posRank?.me.hs, !s.isEmpty, let u = URL(string: s) { return u }
        return college?.player?.photoURL
    }
    /// The player's soccer table (Champions League and MLS): nil for other sports and when the job has not posted it.
    @Published private(set) var soccer: SoccerPlayer?
    private var soccerKey = ""
    /// True while `card` is the one built from the soccer table.
    @Published private(set) var soccerAdapter = false
    /// True while `card` is the one built from the team table (and not the NBA route's answer).
    @Published private(set) var collegeAdapter = false
    @Published private(set) var lineups: [LineupTeam?] = []
    /// Every prop the board has for this player in this game: each stat, and each line of it.
    @Published private(set) var family: [Prop] = []
    /// The player's season, game by game, for the Game Log card. It belongs to the player, so it is asked for once and
    /// kept while the stat, line or side changes. nil while loading, on a failure (a server without the route included)
    /// and for a sport with no Game Log.
    @Published private(set) var gameLog: GLAnswer?
    private var gameLogKey = ""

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
    /// college only: the DRank and Attempts chips
    @Published var drank = false { didSet { selected = nil } }
    @Published var attempts = false { didSet { selected = nil } }
    /// soccer only: the competition (its slug), and the Stat Filter with its range (nil = the smallest or largest number)
    @Published var scComp = "" { didSet { selected = nil } }
    @Published var scStat = "" { didSet { selected = nil } }
    @Published var scFrom: Int? { didSet { selected = nil } }
    @Published var scTo: Int? { didSet { selected = nil } }

    // Filter By (the NBA, WNBA, NFL and NHL cards): the rules are in GameFilters.swift, the facts in FilterBy.swift
    /// what is switched on, apart from Home and Away (`homeAway`)
    @Published var gf = GameFilterSet() { didSet { selected = nil } }
    /// the stat drawn over the chart as dots ("" for none)
    @Published var secondary = ""
    /// the rows of the player's own game table: who played whom and the score, for Wins and Losses. nil until they load.
    @Published private(set) var results: [GameLogEntry]?
    private var resultsKey = ""
    /// the facts of each game, kept until something they are made from changes (see `gameFacts`)
    var factsCache: (key: String, facts: [GameFact])?

    @Published var trend = "minutes"

    /// Which shot data the chart shows. nil follows the default: NBA.com, or ESPN when NBA.com has nothing.
    @Published var zoneSource: ZoneSource?
    /// The teams and sides compared in Team info, once the user has changed them.
    @Published var teamPick: TeamPick?

    /// The stats feed's spelling of this player's name ("Donte DiVincenzo"), once the app has learned it.
    @Published private(set) var properName: String?
    private var triedNames = Set<String>()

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
        if row.sport == "NCAAB", let p = college?.pos { return p }
        if Soccer.isSport(row.sport), let p = soccer?.pos, !p.isEmpty { return p }
        // the card's own position is a basketball one only on a basketball card (football and hockey load a card too,
        // for their teammates, and a hockey C is not a basketball C)
        if isBasketball, let p = card.flatMap({ DetailModel.posMap[$0.pos.uppercased()] }) { return p }
        if let p = RefData.shared.position(of: row.player, sport: row.sport) { return p }
        // football: the roster position in the projected depth chart (QB; RB or FB as RB; WR; TE; anything else none)
        if row.sport == "NFL", RefData.shared.rosterPosition(of: row.player) == nil, let tag = positionTag { return DefenseGroups.footballGroup(fromRoster: tag) }
        return nil
    }

    var matchup: MatchupInfo? { RefData.shared.matchup(for: row, pos: position) }

    /// The shot data on screen: the user's choice when that source has this player, else the default.
    var activeZoneSource: ZoneSource? {
        guard let zones else { return nil }
        if let pick = zoneSource, zones.set(pick).player != nil { return pick }
        return zones.defaultSource
    }

    /// The two teams Team info compares, with their numbers. nil when the league has no team table
    /// or one of the teams is not in it.
    func teamCompare(_ table: TeamTable?) -> (pick: TeamPick, a: TeamStats, b: TeamStats)? {
        guard let table else { return nil }
        let mine = Teams.dataKey(row.team), other = row.oppKey ?? ""
        var pick = teamPick ?? TeamPick(a: mine, b: other)
        if table.teams[pick.a] == nil { pick.a = mine }
        if table.teams[pick.b] == nil { pick.b = other }
        guard let a = table.teams[pick.a], let b = table.teams[pick.b] else { return nil }
        return (pick, a, b)
    }

    /// The best spelling the app has for the name on screen.
    var displayName: String {
        properName ?? RefData.shared.properName(of: row.player, sport: row.sport) ?? row.name
    }

    /// A window's name on the bar at the top of the card. Seasons go by the year they start in:
    /// "2026" for 2026-27, "2025" for the one before.
    func shortLabel(_ key: String) -> String {
        switch key {
        case "Season": return soccerSeason(back: false) ?? Fmt.seasonYear(row.sport)
        case "Prev": return soccerSeason(back: true) ?? Fmt.seasonYear(row.sport, back: 1)
        default: return key
        }
    }

    /// The position shown beside the name: the roster's own ("SG") when the player card has it,
    /// else the one in the projected lineup, else the group the defense tables use (G, F or C).
    var positionTag: String? {
        if let p = card?.pos.uppercased(), !p.isEmpty { return p }
        let me = Fmt.norm(row.player)
        for team in lineups.compactMap({ $0 }) {
            let listed = (team.offense + team.defense).first { p in ([p.name] + p.aliases).contains { Fmt.norm($0) == me } }
            if let pos = listed?.pos.uppercased(), !pos.isEmpty { return pos }
        }
        return RefData.shared.position(of: row.player, sport: row.sport)
    }

    /// The player's props for this game, from the board's own list until the full set has loaded.
    func props(orElse siblings: [Prop]) -> [Prop] {
        family.isEmpty ? siblings : family
    }

    // MARK: Tabs of his own (hockey's hits, blocked shots and face-off wins: OwnLine.swift)

    /// His games of this season for one of those stats, out of the Game Log answer. Head-to-head and last season are
    /// filled in by `load()` from the server.
    private func ownData(_ stat: String) -> DetailData {
        var d = DetailData()
        if let log = gameLog {
            d.games = OwnLine.games(labels: log.games, values: log.stats[stat]).map { GameVal(value: $0.value, meta: $0.label) }
        }
        return d
    }

    /// The tabs of his own on this card: each of the three stats his Game Log has numbers for and the board has no row
    /// of (`board` is every prop the board has for him in this game). Each starts at the line the user last set for
    /// it, else at the median of his last 20 games.
    func ownProps(board: [Prop]) -> [Prop] {
        guard let log = gameLog else { return [] }
        let onBoard = Set(board.filter { !$0.own }.map(\.stat))
        let numbers: (String) -> [Double] = { OwnLine.games(labels: log.games, values: log.stats[$0]).map(\.value) }
        return OwnLine.tabs(sport: row.sport, game: row.game, onBoard: onBoard) { numbers($0).count }.map { stat in
            Prop(own: stat, line: OwnLine.line(player: row.player, stat: stat) ?? OwnLine.startLine(numbers(stat)), like: row)
        }
    }

    /// One press of the plus or the minus under a tab of his own: the line moves half a point and is kept for this
    /// player and stat. The games stay as they are; only the bar to clear moves.
    func stepOwnLine(up: Bool) {
        guard row.own, let now = row.line else { return }
        let next = OwnLine.stepped(now, up: up)
        guard next != now else { return }
        OwnLine.keep(next, player: row.player, stat: row.stat)
        row = Prop(own: row.stat, line: next, like: row)
        selected = nil
    }

    // MARK: Loading

    /// Switches to another stat, or another line of the same stat, for the same player and game.
    /// A change of line keeps the game filters: the games are the same, only the bar to clear moves.
    func show(_ p: Prop, side newSide: Side, keepFilters: Bool = false) {
        guard p.id != row.id else { return }
        row = p
        side = newSide
        data = DetailData(); history = []; opp = OppStatResponse(); card = nil; zones = nil; collegeAdapter = false; soccerAdapter = false
        posRank = nil
        loaded = false
        triedNames = []   // the proper name carries over: same player, another stat
        if !keepFilters { clearFilters() }
        selected = nil
        Task { await load() }
    }

    func load() async {
        token += 1
        let mine = token
        let p = row
        if p.own {
            // a tab of his own: this season's games are already here (the Game Log answer), so the card shows at once, and
            // there is no sportsbook to have a line history or prices.
            data = ownData(p.stat)
            history = []
            opp = OppStatResponse()
            // His last season and his games against tonight's opponent are asked for like any other stat's (the hockey
            // job writes them) and fill in when they come. A move of his line keeps them: the stat is the same.
            Task { [weak self] in
                guard let more = try? await API.shared.ownDetail(p) else { return }
                guard let self, mine == self.token, self.row.own, self.row.stat == p.stat else { return }
                var d = self.data
                d.h2h = more.h2h
                d.prev = more.prev
                d.opp = more.opp
                self.data = d
            }
        } else {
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
        }
        loaded = true

        // Slower extras: each card fills in when its data arrives. Several of them also teach the
        // app the player's proper spelling, so each one gives the missing history another try.
        Task { [weak self] in await self?.fillHistory(p, mine) }
        // Every stat and line the board has for this player in this game. The board's own list can be
        // short of them (one stat picked, main lines only, or more props than it loads at once).
        if family.isEmpty, !p.game.isEmpty {
            Task { [weak self] in
                guard let r = try? await API.shared.props([("search", p.player), ("sport", p.sport), ("game", p.game),
                                                           ("side", "both"), ("limit", "500")]) else { return }
                guard let self, self.family.isEmpty, self.row.player == p.player else { return }
                var seen = Set<String>()
                self.family = r.rows.filter { $0.player == p.player && $0.game == p.game && seen.insert($0.id).inserted }
                // a tab of his own that was opened before this list came in, for a stat a sportsbook does post after
                // all: show that row in its place
                if self.row.own, let real = self.family.first(where: { $0.stat == self.row.stat && $0.isMain }) ?? self.family.first(where: { $0.stat == self.row.stat }) {
                    self.show(real, side: self.side)
                }
            }
        }
        Task { [weak self] in await self?.loadGameLog(p) }
        Task { await RefData.shared.ensureInjuries(p.sport) }
        Task { await RefData.shared.ensureTeams(p.sport) }
        Task { [weak self] in
            await RefData.shared.ensureDvP(p.sport)
            await self?.fillHistory(p, mine)
        }
        if lineups.isEmpty, let teams = DetailModel.lineupKey(p) {
            Task { [weak self] in
                let l = try? await API.shared.lineup(sport: p.sport, teams: teams)
                guard let self, mine == self.token else { return }
                self.lineups = l ?? []
                await self.fillHistory(p, mine)
            }
        }
        // Basketball's card (minutes, trend series, teammates). Football and hockey ask for it too, for the teammates:
        // a server from before round 20 refuses them, and then those cards simply have no teammates.
        if isBasketball || FilterRules.covers(p.sport) {
            Task { [weak self] in
                guard var c = try? await API.shared.nbaCard(p) else { return }
                guard let self, mine == self.token else { return }
                // a college card is built from the team table: the route that knows only a few players does not replace it
                if self.collegeAdapter { return }
                // the team list includes the player himself, under the stats feed's spelling
                let own = c.mates.first { Fmt.norm($0.player) == Fmt.norm(p.player) }?.player
                c.mates = c.mates.filter { Fmt.norm($0.player) != Fmt.norm(p.player) }
                self.card = c
                if let own, own != p.player { self.properName = own }
                await self.fillHistory(p, mine)
            }
        }
        if FilterRules.covers(p.sport) {
            Task { [weak self] in await self?.loadResults(p) }
        }
        if p.sport == "NCAAB" {
            Task { [weak self] in await self?.loadCollege(p, mine) }
        }
        if Soccer.isSport(p.sport) {
            Task { [weak self] in await self?.loadSoccer(p, mine) }
        }
        if p.sport == "NHL" {
            Task { [weak self] in
                await self?.loadHockey(p)
                await self?.loadPosRank(p)
                await self?.fillHistory(p, mine)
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

    /// The game log belongs to a player, so it is loaded once and kept while the user moves between that player's props.
    /// A failure, an empty answer or a route the server does not have yet means no card, quietly. A request that did not
    /// reach the server is asked again the next time; an answer of any kind is kept.
    private func loadGameLog(_ p: Prop) async {
        let key = Fmt.norm(p.player) + "|" + p.sport
        guard key != gameLogKey, GLColumns.bundled?.set(forSport: p.sport) != nil else { return }
        gameLogKey = key
        gameLog = nil
        do {
            let answer = try await API.shared.gameLog(player: p.player, sport: p.sport, team: p.team)
            guard gameLogKey == key else { return }
            gameLog = answer.isEmpty ? nil : answer
        } catch {
            guard gameLogKey == key else { return }
            gameLog = nil
            if case APIError.transport = error { gameLogKey = "" }
            if error is CancellationError { gameLogKey = "" }
        }
    }

    /// The player's own game table (the one his game pages read) says who won each of his games and by how much. It
    /// belongs to the player, so it is asked for once and kept. A sport or a server without it leaves `results` nil,
    /// and the card then offers no Wins or Losses.
    private func loadResults(_ p: Prop) async {
        let key = Fmt.norm(p.player) + "|" + p.sport
        guard key != resultsKey else { return }
        resultsKey = key
        results = nil
        do {
            let answer = try await API.shared.gameTable(sport: p.sport, player: p.player, team: p.team)
            guard resultsKey == key else { return }
            results = answer.player?.games
        } catch {
            guard resultsKey == key else { return }
            // a request that never reached the server is asked again the next time; an answer of any kind is kept
            if case APIError.transport = error { resultsKey = "" }
            if error is CancellationError { resultsKey = "" }
        }
    }

    /// The hockey tables belong to a player and a game, not to a stat or a line, so they are loaded
    /// once and kept while the user moves between that player's props.
    private func loadHockey(_ p: Prop) async {
        let key = Fmt.norm(p.player) + "|" + p.game
        guard key != hockeyKey else { return }
        hockeyKey = key
        hockey = nil
        guard !p.stat.hasPrefix("goalie") else { return }
        await RefData.shared.ensureNHL()
        guard let league = RefData.shared.nhlLeague else {
            if hockeyKey == key { hockeyKey = "" }   // try again the next time
            return
        }
        let ctx = await HockeyContext.build(prop: p, league: league)
        guard hockeyKey == key else { return }
        hockey = ctx
        // the league's own spelling ("Connor McDavid" for the board's "Connor Mcdavid"), when the app has none yet
        if let n = ctx?.skater.name, n != p.player, properName == nil,
           RefData.shared.properName(of: p.player, sport: p.sport) == nil, Fmt.norm(n) == Fmt.norm(p.player) {
            properName = n
        }
        // nothing came back: a skater with no table yet, or a request that failed. Forget the key so
        // the next prop of this player asks once more instead of staying empty until the card is reopened.
        if ctx == nil { hockeyKey = "" }
    }

    /// The Pos Rank tile: the player's row in his position's table (a goalie stat means the goalies' table), once the
    /// hockey tables have said which position a skater plays.
    private func loadPosRank(_ p: Prop) async {
        guard p.sport == "NHL", let st = PRStat.key(forBoard: p.stat) else { posRank = nil; return }
        let pos: String
        if st == "sv" { pos = "G" } else if let letter = hockey?.skater.pos, PRPos.key(letter) != nil { pos = letter } else { posRank = nil; return }
        await RefData.shared.ensureNHL()
        let t = await PosRankCache.shared.table(pos)
        guard row.player == p.player, row.stat == p.stat else { return }   // another stat was picked while the table came (a move of his own line is the same stat)
        posRank = PosRankCard.make(prop: p, skater: hockey?.skater, table: t, pos: pos)
    }

    /// The soccer table belongs to a player, not to a stat or a line, so it is loaded once and kept while the user
    /// moves between that player's props. The card the Recent Trends and Games Played cards read is rebuilt for
    /// each stat, from the player's own game tags.
    private func loadSoccer(_ p: Prop, _ mine: Int) async {
        let key = Soccer.tableKey(sport: p.sport, name: p.player)
        if key != soccerKey {
            soccerKey = key
            soccer = nil
            soccerAdapter = false
            let table: SoccerPlayer? = try? await API.shared.soccerTable(key)
            guard soccerKey == key else { return }
            soccer = table
            if table == nil { soccerKey = "" }   // missing or failed: ask again the next time
        }
        applySoccer(mine)
    }

    /// Builds `card` from the player's table. With no table nothing changes: the card is the plain one.
    private func applySoccer(_ mine: Int) {
        guard mine == token, loaded, Soccer.isSport(row.sport), let pl = soccer else { return }
        card = Soccer.adapter(player: pl, ownTags: data.games.map(\.meta))
        soccerAdapter = true
    }

    /// The window labels of the two seasons, as the table writes them ("26/27", "2026").
    private func soccerSeason(back: Bool) -> String? {
        guard Soccer.isSport(row.sport), let s = soccer else { return nil }
        let label = back ? s.pn : s.sn
        return label.isEmpty ? nil : label
    }

    /// The college tables belong to a player and a game, not to a stat or a line, so they are loaded once and
    /// kept while the user moves between that player's props. The card the NBA cards read is rebuilt for each
    /// stat, from the player's own game tags.
    private func loadCollege(_ p: Prop, _ mine: Int) async {
        let key = Fmt.norm(p.player) + "|" + p.game
        if key != collegeKey {
            collegeKey = key
            college = nil
            collegeAdapter = false
            await RefData.shared.ensureCollege()
            guard let index = RefData.shared.collegeIndex else {
                if collegeKey == key { collegeKey = "" }   // try again the next time
                return
            }
            let ctx = await CollegeContext.build(prop: p, index: index)
            guard collegeKey == key else { return }
            college = ctx
            if ctx == nil { collegeKey = "" }
        }
        applyCollege(mine)
    }

    /// Builds `card` from the team table, when the player is in it. When the tables are missing or he is not in
    /// them, nothing changes: the card stays what the NBA route made of it.
    private func applyCollege(_ mine: Int) {
        guard mine == token, loaded, row.sport == "NCAAB", let c = college, let team = c.own, let pl = c.player else { return }
        card = College.adapter(team: team, player: pl, ownTags: data.games.map(\.meta), statKey: College.statKey(prop: row.stat))
        collegeAdapter = true
        // the table's own spelling of the name, when the app has none yet
        if properName == nil, pl.name != row.player, Fmt.norm(pl.name) == Fmt.norm(row.player) { properName = pl.name }
    }

    /// The board takes its names from the sportsbook feed, which flattens capitals ("Donte
    /// Divincenzo", "Connor Mcdavid"). The backend keeps last season under the stats feed's spelling
    /// ("Donte DiVincenzo"), so a lookup by the board name comes back with no last season. When
    /// that happens, ask again under every other spelling of the same name the app knows.
    /// Head-to-head history can't be recovered this way: the backend only works out the opponent
    /// for the board's spelling.
    private func fillHistory(_ p: Prop, _ mine: Int) async {
        // (a tab of his own gets its last season and head-to-head in `load()`, under the board's spelling, which is the
        // one the hockey job files them under: there is no other spelling to try)
        guard mine == token, loaded, !p.own, data.prev.isEmpty || data.h2h.isEmpty else { return }
        let key = Fmt.norm(p.player)
        var candidates = [Fmt.playerName(p.player)]
        if let n = properName { candidates.append(n) }
        if let n = RefData.shared.properName(of: p.player, sport: p.sport) { candidates.append(n) }
        for team in lineups.compactMap({ $0 }) {
            candidates += (team.offense + team.defense).map(\.name)
        }
        for name in candidates where name != p.player && Fmt.norm(name) == key && !triedNames.contains(name) {
            triedNames.insert(name)
            guard let alt = try? await API.shared.detail(player: name, sport: p.sport, stat: p.stat, game: p.game),
                  mine == token else { continue }
            var merged = data
            if merged.prev.isEmpty { merged.prev = alt.prev }
            if merged.h2h.isEmpty { merged.h2h = alt.h2h }
            if alt.games.count > merged.games.count { merged.games = alt.games }
            data = merged
            if properName == nil, !alt.prev.isEmpty || !alt.games.isEmpty { properName = name }
            if collegeAdapter { applyCollege(mine) }
            if soccerAdapter { applySoccer(mine) }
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
        !homeAway.isEmpty || b2bOnly || Double(minMinutes) != nil || !dvpTier.isEmpty || !without.isEmpty || drank || attempts
            || !scComp.isEmpty || soccerFilter.rangeOn || gf.isOn
    }

    func clearFilters() {
        homeAway = ""; b2bOnly = false; minMinutes = ""; dvpTier = ""; without = ""; drank = false; attempts = false
        scComp = ""; scStat = ""; scFrom = nil; scTo = nil
        gf = GameFilterSet(); secondary = ""
    }

    /// How many game filters are switched on.
    var filterCount: Int {
        [!homeAway.isEmpty, b2bOnly, Double(minMinutes) != nil, !dvpTier.isEmpty, !without.isEmpty, drank, attempts].filter { $0 }.count
            + [!scComp.isEmpty, soccerFilter.rangeOn].filter { $0 }.count + gf.count
    }

    /// Game filters need a game log that says where and against whom each game was played.
    var canFilter: Bool { loaded && data.games.contains { !$0.meta.isEmpty } }

    /// Teammates with enough games to make a with/without split meaningful.
    var mateOptions: [Mate] { (card?.mates ?? []).filter { $0.games.count >= 10 } }

    var averageMinutes: Int? {
        guard let g = card?.extra["minutes"]?.games, !g.isEmpty else { return nil }
        return Int(Fmt.mean(g.prefix(10).map(\.value)).rounded())
    }

    /// This season's games after the filters above.
    var baseGames: [GameVal] {
        guard filtersActive else { return data.games }
        // the pro cards (Filter By): every filter is a question about a game's facts
        if filterByOn { return keptFacts.map { GameVal(value: $0.value, meta: $0.tag) } }
        // a soccer card: the games are matched to the player's table by their date
        if soccerAdapter, let pl = soccer {
            let tags = Soccer.tags(player: pl, ownTags: data.games.map(\.meta)), f = soccerFilter
            return data.games.filter { Soccer.passes($0, player: pl, tags: tags, filter: f) }
        }
        // a college card: the games are matched to the team's table by their date
        if collegeAdapter, let c = college {
            let min = Double(minMinutes), tags = c.tags(ownTags: data.games.map(\.meta))
            return data.games.filter {
                c.passes($0, tags: tags, stat: row.stat, venue: homeAway, without: without, minimum: min, third: dvpTier, drank: drank, attempts: attempts)
            }
        }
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

    /// how many games the window on screen takes
    var limit: Int {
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
        case "Season": return soccerSeason(back: false) ?? Fmt.seasonLabel(row.sport)
        case "Prev": return soccerSeason(back: true) ?? Fmt.seasonLabel(row.sport, back: 1)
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
        // soccer: every competitive game of his club this season, and "played" is his own line in it
        if soccerAdapter, let pl = soccer { return Soccer.teamGames(pl) }
        // college: the team's games are those of its table that have a box score, and "played" is his own line
        // in that game (two games can share a day, so days are not compared)
        if collegeAdapter, let c = college, let team = c.own, let pl = c.player {
            let entries = team.entries(of: pl), boxed = team.boxed
            return team.games.indices.filter { boxed[$0] }.map { (team.games[$0].label, entries[$0].played) }
        }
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

    /// Games of the team's schedule that are still to come, when the college table says.
    var scheduledLeft: Int? {
        if soccerAdapter, let pl = soccer { return pl.left }
        guard collegeAdapter, let t = college?.own, t.scheduled > 0 else { return nil }
        return max(t.scheduled - t.games.count, 0)
    }

    var hitGameCount: Int { data.games.filter { wins($0.value) }.count }

    struct OutSplit: Identifiable {
        let id: String
        let player: String
        let with: Double
        let without: Double
        let gamesWithout: Int
    }

    /// For teammates currently listed as out: this player's average with and without them. For a college card
    /// the teammates are the team's missing regulars (no injury report exists).
    var outSplits: [OutSplit] {
        guard let card else { return [] }
        func split(_ name: String) -> OutSplit? {
            guard let mate = card.mates.first(where: { Fmt.norm($0.player) == Fmt.norm(name) }) else { return nil }
            let played = Set(mate.games.map(\.meta))
            let with = data.games.filter { played.contains($0.meta) }.map(\.value)
            let without = data.games.filter { !played.contains($0.meta) }.map(\.value)
            guard with.count >= 3, without.count >= 3 else { return nil }
            return OutSplit(id: name, player: name, with: Fmt.mean(with), without: Fmt.mean(without), gamesWithout: without.count)
        }
        if collegeAdapter, let c = college { return c.missingMates.compactMap { split($0.name) } }
        var out: [OutSplit] = []
        for team in RefData.shared.injuries(for: row) {
            for inj in team.injuries where inj.status.lowercased().contains("out") {
                if let s = split(inj.name) { out.append(s) }
            }
        }
        return out
    }
}
