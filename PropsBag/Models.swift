import Foundation

// MARK: - Lenient decoding
// The API is the web board's own backend, so shapes can drift. Every field is read
// leniently: a missing or oddly typed value never throws away the whole response.

struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

/// A number that may arrive as a number, a numeric string or null.
struct Num: Decodable {
    let value: Double?
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            value = nil
        } else if let d = try? c.decode(Double.self) {
            value = d
        } else if let s = try? c.decode(String.self) {
            value = Double(s)
        } else if let b = try? c.decode(Bool.self) {
            value = b ? 1 : 0
        } else {
            value = nil
        }
    }
}

/// An array that skips elements it can't decode instead of failing.
struct Lossy<T: Decodable>: Decodable {
    var items: [T] = []
    private struct Skip: Decodable { init(from decoder: Decoder) throws {} }

    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        while !c.isAtEnd {
            let before = c.currentIndex
            if let v = try? c.decode(T.self) {
                items.append(v)
            } else {
                _ = try? c.decode(Skip.self)
            }
            if c.currentIndex == before { break }
        }
    }
}

extension KeyedDecodingContainer where K == AnyKey {
    func str(_ k: String) -> String? {
        let key = AnyKey(k)
        if let s = try? decode(String.self, forKey: key) { return s }
        if let d = try? decode(Double.self, forKey: key) { return Fmt.num(d) }
        return nil
    }

    func num(_ k: String) -> Double? {
        (try? decode(Num.self, forKey: AnyKey(k)))?.value
    }

    func flag(_ k: String) -> Bool {
        if let b = try? decode(Bool.self, forKey: AnyKey(k)) { return b }
        return (num(k) ?? 0) != 0
    }

    func arr<T: Decodable>(_ k: String) -> [T] {
        (try? decode(Lossy<T>.self, forKey: AnyKey(k)))?.items ?? []
    }

    func nums(_ k: String) -> [Double?] {
        ((try? decode([Num].self, forKey: AnyKey(k))) ?? []).map(\.value)
    }

    func obj<T: Decodable>(_ k: String) -> T? {
        try? decode(T.self, forKey: AnyKey(k))
    }
}

// MARK: - Books

enum Books {
    static let names = ["draftkings": "DraftKings", "fanduel": "FanDuel", "betmgm": "BetMGM", "caesars": "Caesars", "espnbet": "ESPN BET"]
    static let abbrs = ["draftkings": "DK", "fanduel": "FD", "betmgm": "MGM", "caesars": "CZR", "espnbet": "ESPN"]
    static func name(_ b: String) -> String { names[b.lowercased()] ?? b }
    static func abbr(_ b: String) -> String { abbrs[b.lowercased()] ?? b.uppercased() }
}

enum Side: String, Codable, CaseIterable {
    case over, under
    var letter: String { self == .over ? "O" : "U" }
    var label: String { self == .over ? "Over" : "Under" }
}

struct BookPrice: Hashable, Identifiable {
    let book: String
    let over: String?
    let under: String?
    var id: String { book }
    func odds(_ side: Side) -> String? { side == .under ? under : over }

    /// "fanduel|-114/-114,caesars|+138" -> one entry per book; the second price is the Under.
    static func parse(_ raw: String) -> [BookPrice] {
        raw.split(separator: ",").compactMap { item in
            let parts = item.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            guard let bk = parts.first, !bk.isEmpty else { return nil }
            let odds = parts.count > 1 ? parts[1].split(separator: "/", omittingEmptySubsequences: false).map(String.init) : []
            let over = odds.first.flatMap { $0.isEmpty ? nil : $0 }
            let under = odds.count > 1 ? (odds[1].isEmpty ? nil : odds[1]) : nil
            return BookPrice(book: String(bk), over: over, under: under)
        }
    }
}

// MARK: - Props

struct Prop: Identifiable, Hashable, Decodable {
    let id: String
    /// The name exactly as the API stores it. Every request and comparison uses this one.
    let player: String
    /// The name as shown on screen, with capitalisation tidied ("Connor McDavid").
    let name: String
    let sport: String
    let stat: String
    let game: String
    let gameTimeRaw: String
    let gameTime: Date?
    let team: String
    let opp: String
    let line: Double?
    let books: String
    let prices: [BookPrice]
    let isMain: Bool
    /// Last games for this stat, newest first.
    let spark: [Double]
    let avgL5: Double?
    let avgL10: Double?
    /// Over hit rate by window: l5, l10, l20, l30, season, h2h.
    let hit: [String: Double]
    /// Under hit rate by window (pushes excluded, so not simply 100 minus the Over rate).
    let und: [String: Double]
    /// True for a tab of the user's own on a hockey card (hits, blocked shots, face-off wins: OwnLine.swift): a stat the
    /// board has no row of, with a line the user sets. It has no sportsbook, no prices and no hit rates of its own.
    let own: Bool

    static let windows = ["l5", "l10", "l20", "l30", "season", "h2h"]

    /// A tab of the user's own for `stat`, for the player and the game of `base`.
    init(own stat: String, line: Double, like base: Prop) {
        player = base.player
        name = base.name
        sport = base.sport
        self.stat = stat
        game = base.game
        gameTimeRaw = base.gameTimeRaw
        gameTime = base.gameTime
        team = base.team
        opp = base.opp
        self.line = line
        books = ""
        prices = []
        isMain = true
        spark = []
        avgL5 = nil
        avgL10 = nil
        hit = [:]
        und = [:]
        own = true
        id = Prop.key(game: base.game, player: base.player, stat: stat, line: line, gameTime: base.gameTimeRaw)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let player = c.str("player"), let stat = c.str("stat") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "prop without a player or stat"))
        }
        self.player = player
        name = Fmt.playerName(player)
        self.stat = stat
        sport = c.str("sport") ?? ""
        game = c.str("game") ?? ""
        gameTimeRaw = c.str("game_time") ?? ""
        gameTime = Fmt.parseISO(gameTimeRaw)
        team = c.str("team") ?? ""
        opp = c.str("opp") ?? ""
        line = c.num("line")
        books = c.str("books") ?? ""
        prices = BookPrice.parse(books)
        isMain = c.num("is_main").map { $0 != 0 } ?? true
        if let s = c.str("spark"), let data = s.data(using: .utf8), let v = try? JSONDecoder().decode([Num].self, from: data) {
            spark = v.compactMap(\.value)
        } else {
            spark = c.nums("spark").compactMap { $0 }
        }
        avgL5 = c.num("avg_l5")
        avgL10 = c.num("avg_l10")
        var h: [String: Double] = [:], u: [String: Double] = [:]
        for w in Prop.windows {
            if let v = c.num("hit_" + w) { h[w] = v }
            if let v = c.num("und_" + w) { u[w] = v }
        }
        hit = h
        und = u
        own = false
        id = Prop.key(game: game, player: player, stat: stat, line: line, gameTime: gameTimeRaw)
    }

    /// Identity of a prop, built the same way as the web board's watchlist key.
    static func key(game: String, player: String, stat: String, line: Double?, gameTime: String) -> String {
        [game, player, stat, line.map { Fmt.num($0) } ?? "", gameTime].joined(separator: "\u{1}")
    }

    var groupKey: String { "\(game)|\(player)|\(stat)|\(line.map { Fmt.num($0) } ?? "")" }
    var lineText: String { line.map { Fmt.num($0) } ?? "" }

    /// The Over rate for a window, or the Under rate when `side` is under.
    func rate(_ window: String, side: Side) -> Double? {
        guard side == .under else { return hit[window] }
        if let u = und[window] { return u }
        return hit[window].map { 100 - $0 }
    }
}

struct PropsResponse: Decodable {
    let rows: [Prop]
    let total: Int
    let error: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        rows = c.arr("rows")
        total = Int(c.num("total") ?? Double(rows.count))
        error = c.str("error")
    }
}

struct Meta: Decodable {
    var sports: [String] = []
    var books: [String] = []
    var statsBySport: [String: [String]] = [:]
    var gameTimes: [Date] = []
    var lastUpdated: Date?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        sports = c.arr("sports")
        books = c.arr("books")
        statsBySport = c.obj("stats_by_sport") ?? [:]
        let times: [String] = c.arr("game_times")
        gameTimes = times.compactMap { Fmt.parseISO($0) }
        lastUpdated = Fmt.parseISO(c.str("last_updated"))
    }
}

struct GameEntry: Decodable {
    let game: String
    let gameTime: Date?
    let team: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        game = c.str("game") ?? ""
        gameTime = Fmt.parseISO(c.str("game_time"))
        team = (c.str("team") ?? "").uppercased()
    }
}

struct GamesResponse: Decodable {
    let games: [GameEntry]
    init(from decoder: Decoder) throws {
        games = try decoder.container(keyedBy: AnyKey.self).arr("games")
    }
}

struct Me: Decodable {
    /// The internal username. It keys the account's data and is not shown to people.
    let user: String
    let admin: Bool
    /// The display name (the username for an account without Discord).
    let name: String
    /// The Discord username, when the account has Discord.
    let handle: String?
    let avatar: URL?
    let discord: Bool
    /// True when the account has no Discord yet and the server offers it.
    let link: Bool
    /// True for a password session. A server that doesn't say is an older one, which only has passwords.
    let pw: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        user = c.str("user") ?? ""
        admin = c.flag("admin")
        name = (c.str("name") ?? "").isEmpty ? (c.str("user") ?? "") : (c.str("name") ?? "")
        handle = c.str("handle").flatMap { $0.isEmpty ? nil : $0 }
        avatar = Safe.webURL(c.str("avatar"))
        discord = c.flag("discord")
        link = c.flag("link")
        pw = (try? c.decode(Bool.self, forKey: AnyKey("pw"))) ?? true
    }
}

// MARK: - Prop detail

/// One past game: the stat value plus "12/27|vs|WSH" (date, home or away, opponent).
struct GameVal: Hashable {
    let value: Double
    let meta: String

    private var parts: [String] { meta.split(separator: "|", omittingEmptySubsequences: false).map(String.init) }
    var date: String { parts.first ?? "" }
    var isAway: Bool { parts.count > 1 && parts[1] == "@" }
    var opp: String { parts.count > 2 ? parts[2] : "" }

    static func zip(_ vals: [Double?], _ meta: [String]) -> [GameVal] {
        vals.enumerated().compactMap { i, v in
            v.map { GameVal(value: $0, meta: i < meta.count ? meta[i] : "") }
        }
    }
}

struct DetailData: Decodable {
    /// This season, newest first.
    var games: [GameVal] = []
    /// Every meeting with tonight's opponent, newest first.
    var h2h: [GameVal] = []
    /// Last season's values.
    var prev: [Double] = []
    var opp: String?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        games = GameVal.zip(c.nums("vals"), c.arr("meta"))
        h2h = GameVal.zip(c.nums("h2h"), c.arr("h2hMeta"))
        prev = c.nums("prev").compactMap { $0 }
        opp = c.str("opp")
    }
}

struct LinePoint: Decodable, Hashable {
    let book: String
    let line: Double?
    let overOdds: String?
    let seenAt: String
    let seenDate: Date?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        book = c.str("book") ?? ""
        line = c.num("line")
        // stored as "over/under"; the Over price comes first
        overOdds = c.str("over_odds").flatMap { $0.split(separator: "/").first.map(String.init) }
        seenAt = c.str("seen_at") ?? ""
        seenDate = Fmt.parseISO(seenAt)
    }
}

struct LineHistoryResponse: Decodable {
    let history: [LinePoint]
    init(from decoder: Decoder) throws {
        history = try decoder.container(keyedBy: AnyKey.self).arr("history")
    }
}

struct OppStatRow: Decodable, Hashable {
    let player: String
    let val: Double
    let mt: String

    init(player: String, val: Double, mt: String) {
        self.player = player; self.val = val; self.mt = mt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let v = c.num("val") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "row without a value"))
        }
        player = c.str("player") ?? ""
        val = v
        mt = c.str("mt") ?? ""
    }
}

struct OppStatResponse: Decodable {
    var rows: [OppStatRow] = []
    var opp = ""
    var n: Double?
    var avg: Double?
    var over: Double?
    var under: Double?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        rows = c.arr("rows")
        opp = c.str("opp") ?? ""
        n = c.num("n")
        avg = c.num("avg")
        over = c.num("over")
        under = c.num("under")
    }
}

struct Series: Decodable {
    /// Newest first, each with its "date|vs|opp" tag.
    var games: [GameVal] = []
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        games = GameVal.zip(c.nums("vals"), c.arr("meta"))
    }
}

struct Mate: Decodable, Identifiable {
    let player: String
    let pos: String
    let games: [GameVal]
    var id: String { player }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        player = c.str("player") ?? ""
        pos = c.str("pos") ?? ""
        games = GameVal.zip(c.nums("vals"), c.arr("meta"))
    }
}

/// Basketball extras for one player: position, minutes and scoring trend, and every teammate's log.
struct NBACard: Decodable {
    var pos = ""
    var extra: [String: Series] = [:]
    var mates: [Mate] = []

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        pos = c.str("pos") ?? ""
        extra = c.obj("extra") ?? [:]
        mates = c.arr("mates")
    }
}

// MARK: - Defence vs position

struct RecentGame: Decodable, Hashable {
    let date: String
    let opp: String
    let home: Bool
    let pointsFor: Double
    let pointsAgainst: Double
    let won: Bool
    /// the game's id for its page (the job's tables from 2026-12-31 on); nil in an older table, whose chip stays plain
    let id: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = c.str("id").flatMap { $0.isEmpty ? nil : $0 }
        date = c.str("d") ?? ""
        opp = c.str("o") ?? ""
        home = (c.str("h") ?? "") == "home"
        pointsFor = c.num("f") ?? 0
        pointsAgainst = c.num("a") ?? 0
        won = c.flag("w")
    }
}

struct DvPTable: Decodable {
    var games = 0
    /// team -> position (G, F, C) -> stat -> allowed per game
    var teams: [String: [String: [String: Double]]] = [:]
    var recent: [String: [RecentGame]] = [:]
    /// normalised team name -> abbreviation
    var names: [String: String] = [:]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        games = Int(c.num("games") ?? 0)
        let raw: [String: [String: [String: Num]]] = c.obj("teams") ?? [:]
        teams = raw.mapValues { byPos in byPos.mapValues { stats in stats.compactMapValues(\.value) } }
        let rec: [String: Lossy<RecentGame>] = c.obj("recent") ?? [:]
        recent = rec.mapValues(\.items)
        names = c.obj("names") ?? [:]
    }
}

/// What one player did against a given defence.
struct VsGame: Decodable, Hashable {
    static let statNames = ["points", "rebounds", "assists", "threePointersMade", "steals", "blocks"]
        + DefenseGroups.football.statKeys.sorted()

    let name: String
    let team: String
    let date: String
    let minutes: Double
    let stats: [String: Double]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        name = c.str("n") ?? ""
        team = c.str("t") ?? ""
        date = c.str("d") ?? ""
        minutes = c.num("m") ?? 0
        var s: [String: Double] = [:]
        // basketball's six stats and football's thirteen; a stat a row does not carry is zero for that player
        for k in VsGame.statNames {
            if let v = c.num(k) { s[k] = v }
        }
        stats = s
    }
}

struct VsTable: Decodable {
    /// defending team -> position -> recent player games against them
    var vs: [String: [String: [VsGame]]] = [:]
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        let raw: [String: [String: Lossy<VsGame>]] = c.obj("vs") ?? [:]
        vs = raw.mapValues { $0.mapValues(\.items) }
    }
}

struct DvPEnvelope<T: Decodable>: Decodable {
    let dvp: T?
    init(from decoder: Decoder) throws {
        dvp = try? decoder.container(keyedBy: AnyKey.self).decode(T.self, forKey: AnyKey("dvp"))
    }
}

// MARK: - Lineups, zones, injuries

struct LineupPlayer: Decodable, Hashable {
    let name: String
    let pos: String
    let aliases: [String]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        name = c.str("n") ?? ""
        pos = c.str("pos") ?? ""
        aliases = c.arr("m")
    }
}

struct LineupTeam: Decodable {
    let team: String
    let asof: Date?
    let kind: String
    let offense: [LineupPlayer]
    let defense: [LineupPlayer]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        team = c.str("team") ?? ""
        let raw = c.str("asof") ?? ""
        asof = Fmt.parseISO(raw) ?? Fmt.parseISO(raw.replacingOccurrences(of: "Z", with: ":00Z"))
        kind = c.str("kind") ?? ""
        offense = c.arr("p")
        defense = c.arr("d")
    }
}

struct LineupResponse: Decodable {
    /// Away then home; a side is nil when no lineup is known yet.
    let lineups: [LineupTeam?]
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        lineups = (try? c.decode([LineupTeam?].self, forKey: AnyKey("lineups"))) ?? []
    }
}

struct PlayerZones: Decodable {
    /// Five zones (rim, paint, mid-range, corner 3, above-the-break 3): [made, attempted]
    let zones: [[Double]]
    /// The player's name as this source spells it.
    let name: String
    let usage: Double?
    let minutes: Double?
    let gamesPlayed: Double?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        zones = (c.obj("z") as [[Num]]?)?.map { $0.map { $0.value ?? 0 } } ?? []
        name = c.str("n") ?? ""
        usage = c.num("u")
        minutes = c.num("m")
        gamesPlayed = c.num("gp")
    }

    var isComplete: Bool { zones.count == 5 && zones.allSatisfy { $0.count >= 2 } }
}

struct TeamZones: Decodable {
    /// Five zones allowed by the defence: [made, attempted, pct, league rank]. Rank 1 allows the highest percentage.
    let zones: [[Double]]
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        zones = (c.obj("z") as [[Num]]?)?.map { $0.map { $0.value ?? 0 } } ?? []
    }

    var isComplete: Bool { zones.count == 5 && zones.allSatisfy { $0.count >= 4 } }
}

/// The two places the board gets shot locations from.
enum ZoneSource: String, CaseIterable, Identifiable {
    case nba, espn
    var id: String { rawValue }
    var label: String { self == .nba ? "NBA.com Data" : "ESPN Shot Data" }
}

/// One source's view of a matchup: where the player shoots, and what the opponent allows there.
struct ZoneSet {
    let player: PlayerZones?
    let defense: TeamZones?
}

struct ZonesResponse: Decodable {
    let nba: ZoneSet
    let espn: ZoneSet

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        // a source with missing or malformed zones counts as not having the player
        func read(_ player: String, _ defense: String) -> ZoneSet {
            let p: PlayerZones? = c.obj(player), d: TeamZones? = c.obj(defense)
            return ZoneSet(player: p.flatMap { $0.isComplete ? $0 : nil }, defense: d.flatMap { $0.isComplete ? $0 : nil })
        }
        nba = read("pz", "tdz")
        espn = read("pz2", "tdz2")
    }

    func set(_ source: ZoneSource) -> ZoneSet { source == .nba ? nba : espn }

    /// NBA.com data first, ESPN's when NBA.com has nothing for the player: the web board's own default.
    var defaultSource: ZoneSource? {
        nba.player != nil ? .nba : espn.player != nil ? .espn : nil
    }
}

// MARK: - Team records and rankings

/// One team's season, as the Team breakdown sheet shows it.
struct TeamStats: Decodable {
    /// Per-game numbers on offence, and what opponents did against this team.
    let offense: [String: Double]
    let defense: [String: Double]
    /// League rank of each number, 1 = best.
    let offenseRank: [String: Int]
    let defenseRank: [String: Int]
    let pace: Double?
    /// "1Q", "2Q", "1H", "3Q", "4Q", "2H" -> [won, lost, tied]
    let periods: [String: [Int]]
    /// Division name -> [won, lost] against its teams.
    let byDivision: [String: [Int]]
    /// "home" and "away" -> [won, lost]
    let byVenue: [String: [Int]]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        func numbers(_ k: String) -> [String: Double] {
            ((c.obj(k) as [String: Num]?) ?? [:]).compactMapValues(\.value)
        }
        func records(_ k: String) -> [String: [Int]] {
            ((c.obj(k) as [String: [Num]]?) ?? [:]).mapValues { $0.map { Int($0.value ?? 0) } }
        }
        offense = numbers("off")
        defense = numbers("def")
        offenseRank = numbers("offr").mapValues { Int($0) }
        defenseRank = numbers("defr").mapValues { Int($0) }
        pace = c.num("pace")
        periods = records("q")
        byDivision = records("div")
        byVenue = records("hv")
    }
}

struct TeamTable: Decodable {
    var games = 0
    /// Keyed the same way as the defence tables ("GS", "NO", "UTAH").
    var teams: [String: TeamStats] = [:]
    /// Team -> its division. Empty for leagues that have none.
    var divisionOf: [String: String] = [:]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        games = Int(c.num("games") ?? 0)
        teams = c.obj("teams") ?? [:]
        divisionOf = c.obj("divs") ?? [:]
    }
}

/// Which side of the ball a team's numbers are read from.
enum TeamSide: String, CaseIterable, Identifiable {
    case offense, defense
    var id: String { rawValue }
    var label: String { self == .offense ? "Offense" : "Defense" }
    var short: String { self == .offense ? "OFF" : "DEF" }
}

/// The two teams compared in the Team breakdown sheet. It opens on the prop's own team (offense)
/// against tonight's opponent (defense), and either side can be changed.
struct TeamPick: Equatable {
    var a: String
    var b: String
    var sideA: TeamSide = .offense
    var sideB: TeamSide = .defense
}

struct InjuryItem: Decodable, Hashable {
    let name: String
    let status: String
    let comment: String
    /// when the report was made (Market Movers lists the newest first)
    let date: Date?
    /// "PG", "C": empty when the feed does not say
    let pos: String
    /// the short reason, "Right Knee": empty when the feed does not say
    let reason: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        status = c.str("status") ?? ""
        comment = c.str("shortComment") ?? ""
        date = Fmt.parseISO(c.str("date"))
        let athlete = try? c.nestedContainer(keyedBy: AnyKey.self, forKey: AnyKey("athlete"))
        name = athlete?.str("displayName") ?? "?"
        if let p = athlete?.str("position") {
            pos = p
        } else if let pc = try? athlete?.nestedContainer(keyedBy: AnyKey.self, forKey: AnyKey("position")) {
            pos = pc.str("abbreviation") ?? ""
        } else {
            pos = ""
        }
        if let d = try? c.nestedContainer(keyedBy: AnyKey.self, forKey: AnyKey("details")) {
            let side = d.str("side").flatMap { $0 == "Not Specified" ? nil : $0 }
            let part = [side, d.str("type")].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
            reason = part.isEmpty ? (d.str("detail") ?? "") : part
        } else {
            reason = ""
        }
    }
}

struct InjuryTeam: Decodable {
    let name: String
    let injuries: [InjuryItem]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        name = c.str("displayName") ?? ""
        injuries = c.arr("injuries")
    }
}

struct InjuryResponse: Decodable {
    let injuries: [InjuryTeam]
    init(from decoder: Decoder) throws {
        injuries = try decoder.container(keyedBy: AnyKey.self).arr("injuries")
    }
}

// MARK: - Watchlist, presets, group picks

struct WatchlistResponse: Decodable {
    let items: [Prop]
    /// prop id -> the side it was starred on
    let sides: [String: Side]
    /// prop id -> what the leaderboard knows about the pick (price, lock, slip)
    let metas: [String: PickMeta]

    init(from decoder: Decoder) throws {
        let picks: [RecordItem] = try decoder.container(keyedBy: AnyKey.self).arr("items")
        items = picks.map(\.prop)
        sides = Dictionary(picks.map { ($0.prop.id, $0.side) }, uniquingKeysWith: { first, _ in first })
        metas = Dictionary(picks.map { ($0.prop.id, $0.meta) }, uniquingKeysWith: { first, _ in first })
    }
}

struct RecordItem: Decodable, Identifiable {
    let prop: Prop
    /// hit, miss, push, dnp or pending
    let result: String
    let actual: Double?
    let side: Side
    /// What the leaderboard adds to a pick; empty on a server without one.
    let meta: PickMeta
    var id: String { prop.id }

    init(from decoder: Decoder) throws {
        prop = try Prop(from: decoder)
        let c = try decoder.container(keyedBy: AnyKey.self)
        meta = PickMeta(c)
        result = c.str("result") ?? "pending"
        actual = c.num("actual")
        side = (c.str("side") ?? "over") == "under" ? .under : .over
    }
}

struct RecordResponse: Decodable {
    var items: [RecordItem] = []
    var summary: [String: Double] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        items = c.arr("items")
        let raw: [String: Num] = c.obj("summary") ?? [:]
        summary = raw.compactMapValues(\.value)
    }
}

struct Preset: Decodable, Identifiable, Hashable {
    let name: String
    /// The saved filters as a JSON string, in the web board's own shape.
    let data: String
    var id: String { name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        name = c.str("name") ?? ""
        data = c.str("data") ?? "{}"
    }
}

struct PresetsResponse: Decodable {
    let items: [Preset]
    init(from decoder: Decoder) throws {
        items = try decoder.container(keyedBy: AnyKey.self).arr("items")
    }
}

struct GroupPick: Decodable {
    let n: Int
    let who: [String]
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        n = Int(c.num("n") ?? 0)
        who = c.arr("who")
    }
}

struct GroupPicksResponse: Decodable {
    let picks: [String: GroupPick]
    init(from decoder: Decoder) throws {
        picks = (try? decoder.container(keyedBy: AnyKey.self).decode([String: GroupPick].self, forKey: AnyKey("picks"))) ?? [:]
    }
}

struct LogosResponse: Decodable {
    /// sport -> team key -> ESPN team id
    let dvp: [String: [String: String]]
    init(from decoder: Decoder) throws {
        dvp = (try? decoder.container(keyedBy: AnyKey.self).decode([String: [String: String]].self, forKey: AnyKey("dvp"))) ?? [:]
    }
}

// MARK: - Admin

/// An account on the board, as the admin dashboard lists it.
struct AdminUser: Decodable, Identifiable, Hashable {
    let username: String
    let created: Date?
    let lastLogin: Date?
    /// Discord fields, present once the server has Discord sign-in.
    let name: String?
    let handle: String?
    let avatar: URL?
    let discord: Bool
    let blocked: Bool
    let picks: Int?
    var id: String { username }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        username = c.str("username") ?? ""
        created = Fmt.parseISO(c.str("created_at"))
        lastLogin = Fmt.parseISO(c.str("last_login"))
        name = c.str("name").flatMap { $0.isEmpty ? nil : $0 }
        handle = c.str("handle").flatMap { $0.isEmpty ? nil : $0 }
        avatar = Safe.webURL(c.str("avatar"))
        discord = c.flag("discord")
        blocked = c.flag("blocked")
        picks = c.num("picks").map { Int($0) }
    }

    /// What people see for this account.
    var display: String { name ?? username }
}

struct AdminUsersResponse: Decodable {
    let users: [AdminUser]
    init(from decoder: Decoder) throws {
        let all: [AdminUser] = try decoder.container(keyedBy: AnyKey.self).arr("users")
        users = all.filter { !$0.username.isEmpty }
    }
}

/// Someone who asked for an account on the website and is waiting for the admin's answer.
struct SignupRequest: Decodable, Identifiable, Hashable {
    let username: String
    let note: String
    let requested: Date?
    var id: String { username }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        username = c.str("username") ?? ""
        note = c.str("note") ?? ""
        requested = Fmt.parseISO(c.str("created_at"))
    }
}

struct SignupRequestsResponse: Decodable {
    let requests: [SignupRequest]
    init(from decoder: Decoder) throws {
        let all: [SignupRequest] = try decoder.container(keyedBy: AnyKey.self).arr("requests")
        requests = all.filter { !$0.username.isEmpty }
    }
}

struct OKResponse: Decodable {
    let error: String?
    init(from decoder: Decoder) throws {
        error = (try? decoder.container(keyedBy: AnyKey.self))?.str("error")
    }
}

/// `/api/admin/settings`: how people sign in on this server.
struct AdminSettings: Decodable {
    let passwordLogin: Bool
    let discord: Bool
    let chat: Bool
    let linked: Int
    let unlinked: Int
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        passwordLogin = c.str("password_login") != "off"
        discord = c.flag("discord")
        chat = c.flag("chat")
        linked = Int(c.num("linked") ?? 0)
        unlinked = Int(c.num("unlinked") ?? 0)
    }
}

/// One text channel of the Discord server, and whether the app shows it.
struct AdminChannel: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let category: String?
    var on: Bool
    /// False when the bot is missing Manage Webhooks there, so people could read but not post.
    let send: Bool
    /// Ids of the roles this channel is limited to inside PropsBag; empty means everyone who can see it in Discord.
    var view: [String]
    /// True when a role it was limited to has since been deleted in Discord.
    let lost: Bool
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = c.str("id") ?? ""
        name = c.str("name") ?? ""
        category = c.str("category").flatMap { $0.isEmpty ? nil : $0 }
        on = c.flag("on")
        send = (try? c.decode(Bool.self, forKey: AnyKey("send"))) ?? true
        view = ((try? c.decode([String].self, forKey: AnyKey("view"))) ?? []).filter { !$0.isEmpty }
        lost = c.flag("lost")
    }
}

/// A role of the Discord server that a channel can be limited to.
struct AdminRole: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = c.str("id") ?? ""
        name = c.str("name") ?? ""
    }
}

struct AdminChannelsResponse: Decodable {
    let channels: [AdminChannel]
    /// The roles the owner can pick from, highest first.
    let roles: [AdminRole]
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        let all: [AdminChannel] = c.arr("channels")
        channels = all.filter { !$0.id.isEmpty }
        let rs: [AdminRole] = c.arr("roles")
        roles = rs.filter { !$0.id.isEmpty }
    }
}
