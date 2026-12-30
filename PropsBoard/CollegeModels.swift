import Foundation

// MARK: - College basketball data
// The two kinds of table the daily college job posts: the league index ("cbx") and one table per team
// ("cbt<team key>"). Both are positional arrays, so they are read by position and every piece on its
// own: a missing or odd piece hides the one thing that needs it, never the whole card. The rules that
// turn the tables into what the cards show (finding the teams, the adapter, thirds, the grade, health,
// shares) are plain functions in `College`, so they can be read and checked on their own.
// The contract is props-board-site/tests/college_contract.md.

/// One cell of a positional table: a number, a string, a list of cells or nothing.
indirect enum CJ: Decodable {
    case null
    case num(Double)
    case str(String)
    case list([CJ])

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.singleValueContainer() else { self = .null; return }
        if c.decodeNil() { self = .null }
        else if let d = try? c.decode(Double.self) { self = .num(d) }
        else if let s = try? c.decode(String.self) { self = .str(s) }
        else if let a = try? c.decode([CJ].self) { self = .list(a) }
        else { self = .null }
    }

    var double: Double? {
        switch self {
        case .num(let d): return d
        case .str(let s): return Double(s)
        default: return nil
        }
    }

    var int: Int? { double.map { Int($0.rounded()) } }

    var string: String {
        switch self {
        case .str(let s): return s
        case .num(let d): return Fmt.num(d)
        default: return ""
        }
    }

    var items: [CJ] { if case .list(let a) = self { return a } else { return [] } }
    var isNull: Bool { if case .null = self { return true } else { return false } }
    var isZero: Bool { if case .num(let d) = self { return d == 0 } else { return false } }

    subscript(i: Int) -> CJ {
        let a = items
        return i >= 0 && i < a.count ? a[i] : .null
    }
}

// MARK: League index

/// One row of the index: who a team is, and where its defense ranks (all players, guards, forwards, centers).
struct CollegeTeamRef {
    let key: String
    let ab: String
    let name: String
    let short: String
    let conference: String
    let id: String
    /// four lists of nine ranks in `st` order: all opponents, guards, forwards, centers (0 = no rank)
    let ranks: [[Int]]
}

struct CollegeIndex: Decodable {
    let asof: String
    let season: String
    /// Division I teams: the denominator of every team rank
    let n: Int
    let st: [String]
    let npos: [String: Int]
    let teams: [String: CollegeTeamRef]
    let alias: [String: String]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        asof = c.str("asof") ?? ""
        season = c.str("season") ?? ""
        n = Int(c.num("n") ?? 0)
        let list: [String] = c.arr("st")
        st = list.isEmpty ? College.stats : list
        let np: [String: Num] = c.obj("npos") ?? [:]
        npos = np.compactMapValues { $0.value.map { Int($0) } }
        let raw: [String: CJ] = c.obj("teams") ?? [:]
        var out: [String: CollegeTeamRef] = [:]
        for (key, row) in raw {
            let r = row.items
            guard r.count >= 5 else { continue }
            func ranks(_ i: Int) -> [Int] {
                var v = row[i].items.map { $0.int ?? 0 }
                while v.count < 9 { v.append(0) }
                return v
            }
            out[key] = CollegeTeamRef(key: key, ab: r[0].string, name: r[1].string, short: r[2].string.isEmpty ? r[1].string : r[2].string,
                                      conference: r[3].string, id: r[4].string, ranks: [ranks(5), ranks(6), ranks(7), ranks(8)])
        }
        teams = out
        alias = c.obj("alias") ?? [:]
    }

    /// The key of the team a spelling stands for.
    func key(for name: String) -> String? {
        let f = College.fold(name)
        guard !f.isEmpty else { return nil }
        if teams[f] != nil { return f }
        if let k = alias[f], teams[k] != nil { return k }
        return nil
    }

    func statIndex(_ key: String) -> Int? { st.firstIndex(of: key) }

    /// `team`'s rank against a position (G, F or C) in a stat; the rank against everyone when the position
    /// is unknown or has no rank. `positional` says which one it is.
    func rank(team: String, pos: String?, stat: Int) -> (rank: Int, positional: Bool)? {
        guard let t = teams[team], stat >= 0, stat < 9 else { return nil }
        let p = College.posIndex(pos)
        if p > 0, t.ranks[p][stat] > 0 { return (t.ranks[p][stat], true) }
        return t.ranks[0][stat] > 0 ? (t.ranks[0][stat], false) : nil
    }

    func overallRank(team: String, stat: Int) -> Int? {
        guard let t = teams[team], stat >= 0, stat < 9, t.ranks[0][stat] > 0 else { return nil }
        return t.ranks[0][stat]
    }

    func positionalRank(team: String, pos: String?, stat: Int) -> Int? {
        let p = College.posIndex(pos)
        guard p > 0, let t = teams[team], stat >= 0, stat < 9, t.ranks[p][stat] > 0 else { return nil }
        return t.ranks[p][stat]
    }

    func logoURL(id: String) -> URL? {
        id.isEmpty ? nil : URL(string: "https://a.espncdn.com/i/teamlogos/ncaa/500/\(id).png")
    }
}

// MARK: Team table

struct CollegeGame {
    let id: String
    /// "2026-12-22"
    let date: String
    /// "12/22"
    let label: String
    /// h, a or n
    let venue: String
    let oppKey: String
    let oppAb: String
    let own: Int
    let theirs: Int
    let conference: Bool
}

struct CollegeNext {
    let id: String
    /// ISO, UTC
    let start: String
    let venue: String
    let oppKey: String
    let oppAb: String
}

struct CollegeOdds {
    let by: String
    let spread: Double?
    let spreadPrices: [Double?]
    let total: Double?
    let totalPrices: [Double?]
    let moneyline: [Double?]
}

/// What a defense allows per game in one stat: [value, rank, at home, rank, away, rank].
struct CollegeDef {
    let value: Double?
    let rank: Int
    let home: Double?
    let homeRank: Int
    let away: Double?
    let awayRank: Int
}

struct CollegePlayer {
    let id: String
    let name: String
    let short: String
    /// G, F, C or ""
    let pos: String
    let jersey: String
    let games: Int
    let minutes: Double
    /// per game, in `st` order
    let avg: [Double?]
    /// rank among Division I players of his position, 0 = too few games
    let rank: [Int]
    let fga: Double?
    let tpa: Double?

    var photoURL: URL? {
        id.isEmpty ? nil : URL(string: "https://a.espncdn.com/i/headshots/mens-college-basketball/players/full/\(id).png")
    }
}

/// One game line: minutes, points, rebounds, assists, threes made, field goals tried, threes tried, turnovers, started.
struct CollegeLine {
    let minutes: Double
    let pts: Double
    let reb: Double
    let ast: Double
    let tpm: Double
    let fga: Double
    let tpa: Double
    let tov: Double
    let started: Bool

    /// The value of a stat key. nil for a stat a line does not carry (steals, blocks).
    func value(_ key: String) -> Double? {
        switch key {
        case "pts": return pts
        case "reb": return reb
        case "ast": return ast
        case "tpm": return tpm
        case "pra": return pts + reb + ast
        case "pr": return pts + reb
        case "pa": return pts + ast
        case "ra": return reb + ast
        case "tov": return tov
        default: return nil
        }
    }
}

/// A player's entry for one game of the team: a line, 0 (on the list, did not play) or null (not on the list).
enum CollegeEntry {
    case absent
    case didNotPlay
    case played(CollegeLine)

    var line: CollegeLine? { if case .played(let l) = self { return l } else { return nil } }
    var played: Bool { line != nil }

    init(_ cell: CJ) {
        let a = cell.items
        if a.count >= 5 {
            func n(_ i: Int) -> Double { cell[i].double ?? 0 }
            self = .played(CollegeLine(minutes: n(0), pts: n(1), reb: n(2), ast: n(3), tpm: n(4), fga: n(5), tpa: n(6), tov: n(7), started: n(8) != 0))
        } else if cell.isNull {
            self = .absent
        } else {
            self = .didNotPlay
        }
    }
}

/// An opposing player in one of the team's latest games.
struct CollegeVs {
    let game: Int
    let name: String
    let pos: String
    let minutes: Double
    let pts: Double
    let reb: Double
    let ast: Double
    let tpm: Double
    let tov: Double

    func value(_ key: String) -> Double? {
        switch key {
        case "pts": return pts
        case "reb": return reb
        case "ast": return ast
        case "tpm": return tpm
        case "pra": return pts + reb + ast
        case "pr": return pts + reb
        case "pa": return pts + ast
        case "ra": return reb + ast
        case "tov": return tov
        default: return nil
        }
    }
}

struct CollegeTeam: Decodable {
    let key: String
    let id: String
    let ab: String
    let name: String
    let short: String
    let conference: String
    let color: String
    /// overall, conference, home, away
    let record: [String]
    /// games on its schedule this season, played or not
    let scheduled: Int
    /// finished games, oldest first
    let games: [CollegeGame]
    let next: CollegeNext?
    let odds: CollegeOdds?
    /// one per stat in `st` order; nil where the table has none
    let def: [CollegeDef?]
    /// its players who have played, most total minutes first
    let players: [CollegePlayer]
    /// player id -> one entry per game of `games`
    let log: [String: [CollegeEntry]]
    let vs: [CollegeVs]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let k = c.str("k"), !k.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "team table without a key"))
        }
        key = k
        id = c.str("id") ?? ""
        ab = c.str("ab") ?? ""
        name = c.str("n") ?? ""
        short = (c.str("sn")).flatMap { $0.isEmpty ? nil : $0 } ?? name
        conference = c.str("conf") ?? ""
        color = c.str("color") ?? ""
        let rec: [String] = c.arr("rec")
        record = rec
        scheduled = Int(c.num("tg") ?? 0)

        let g: [CJ] = c.arr("g")
        games = g.compactMap { r in
            guard !r[1].string.isEmpty else { return nil }
            return CollegeGame(id: r[0].string, date: r[1].string, label: r[2].string.isEmpty ? College.md(r[1].string) : r[2].string,
                               venue: r[3].string, oppKey: r[4].string, oppAb: r[5].string,
                               own: r[6].int ?? 0, theirs: r[7].int ?? 0, conference: (r[8].double ?? 0) != 0)
        }
        let nx: CJ? = c.obj("next")
        if let nx, !nx[1].string.isEmpty {
            next = CollegeNext(id: nx[0].string, start: nx[1].string, venue: nx[2].string, oppKey: nx[3].string, oppAb: nx[4].string)
        } else {
            next = nil
        }
        if let o = try? c.nestedContainer(keyedBy: AnyKey.self, forKey: AnyKey("odds")) {
            odds = CollegeOdds(by: o.str("by") ?? "", spread: o.num("spread"), spreadPrices: o.nums("spo"),
                               total: o.num("total"), totalPrices: o.nums("tot"), moneyline: o.nums("ml"))
        } else {
            odds = nil
        }
        let d: [CJ] = c.arr("def")
        var defs: [CollegeDef?] = d.map { r in
            guard r.items.count >= 2 else { return nil }
            return CollegeDef(value: r[0].double, rank: r[1].int ?? 0, home: r[2].double, homeRank: r[3].int ?? 0,
                              away: r[4].double, awayRank: r[5].int ?? 0)
        }
        while defs.count < 9 { defs.append(nil) }
        def = defs

        let p: [CJ] = c.arr("pl")
        players = p.compactMap { r in
            let id = r[0].string, name = r[1].string
            guard !id.isEmpty, !name.isEmpty else { return nil }
            var avg: [Double?] = [], rank: [Int] = []
            for i in 0..<9 { avg.append(r[7 + i][0].double); rank.append(r[7 + i][1].int ?? 0) }
            return CollegePlayer(id: id, name: name, short: r[2].string.isEmpty ? Fmt.initialName(name) : r[2].string,
                                 pos: College.fold(r[3].string).uppercased(), jersey: r[4].string, games: r[5].int ?? 0,
                                 minutes: r[6].double ?? 0, avg: avg, rank: rank, fga: r[16].double, tpa: r[17].double)
        }
        let lg: [String: CJ] = c.obj("log") ?? [:]
        log = lg.mapValues { $0.items.map { CollegeEntry($0) } }
        let v: [CJ] = c.arr("vs")
        vs = v.compactMap { r in
            guard let gi = r[0].int, !r[1].string.isEmpty else { return nil }
            func n(_ i: Int) -> Double { r[i].double ?? 0 }
            return CollegeVs(game: gi, name: r[1].string, pos: College.fold(r[2].string).uppercased(), minutes: n(3), pts: n(4),
                             reb: n(5), ast: n(6), tpm: n(7), tov: n(8))
        }
    }

    var logoURL: URL? { id.isEmpty ? nil : URL(string: "https://a.espncdn.com/i/teamlogos/ncaa/500/\(id).png") }

    /// "12-2, 2-0 Conf"
    var recordText: String? {
        guard record.count >= 2, !record[0].isEmpty else { return nil }
        return record[1].isEmpty ? record[0] : "\(record[0]), \(record[1]) Conf"
    }

    /// The entries of one player, one per game; a list that is short is filled with "not on the list".
    func entries(of player: CollegePlayer) -> [CollegeEntry] {
        var e = log[player.id] ?? []
        while e.count < games.count { e.append(.absent) }
        return e
    }

    /// One flag per game: does it have a box score? The feed sometimes has only the score: then nobody has a
    /// line for that game. Such a game counts for the record and Past Games, and for nothing about the players.
    var boxed: [Bool] {
        let lists = players.map { entries(of: $0) }
        return games.indices.map { i in lists.contains { $0[i].played } }
    }
}

// MARK: - The rules

enum College {
    /// the order of every per-stat list in the tables
    static let stats = ["pts", "reb", "ast", "tpm", "pra", "pr", "pa", "ra", "tov"]

    private static let statOfProp = [
        "points": "pts", "rebounds": "reb", "assists": "ast", "threePointersMade": "tpm",
        "points+rebounds+assists": "pra", "points+rebounds": "pr", "points+assists": "pa",
        "rebounds+assists": "ra", "turnovers": "tov",
    ]

    /// The table's key for a prop's stat. nil for any other stat: no tile, no DvP or DRank chip.
    static func statKey(prop stat: String) -> String? { statOfProp[stat] }

    /// Lower case, accents dropped, letters a-z only.
    static func fold(_ s: String?) -> String { Hockey.fold(s) }

    /// "2026-12-22" -> "12/22"
    static func md(_ iso: String) -> String { Hockey.md(iso) }

    // MARK: positions

    static func posIndex(_ pos: String?) -> Int {
        switch (pos ?? "").uppercased() {
        case "G": return 1
        case "F": return 2
        case "C": return 3
        default: return 0
        }
    }

    /// "guards", "forwards", "centers", or "all players" when the position is unknown
    static func group(_ pos: String?) -> String {
        ["all players", "guards", "forwards", "centers"][posIndex(pos)]
    }

    // MARK: thirds and the grade

    enum Third: String {
        case tough, middle, soft

        /// the letter the filter state keeps: soft W, middle A, tough S (the NBA's tiers, kept for the shared field)
        var code: String { self == .soft ? "W" : self == .middle ? "A" : "S" }
    }

    /// Ranks 1...ceil(n/3) are tough, the next ceil(n/3) middle, the rest soft.
    static func third(rank: Int, of n: Int) -> Third {
        let size = (n + 2) / 3
        return rank <= size ? .tough : rank <= 2 * size ? .middle : .soft
    }

    /// The rank as the side on screen sees it: a soft defense (a high rank) helps an Over and hurts an Under.
    static func favorable(rank: Int, of n: Int, over: Bool) -> Int { over ? rank : n + 1 - rank }

    /// 1 + 29 x (fav - 1) / (n - 1), on the scale the NBA Matchup Overview uses.
    static func grade(rank: Int, of n: Int, over: Bool) -> String {
        guard n > 1 else { return "–" }
        let fav = favorable(rank: rank, of: n, over: over)
        let a = 1 + 29 * Double(fav - 1) / Double(n - 1)
        switch a {
        case 26...: return "A+"
        case 23..<26: return "A"
        case 20..<23: return "B+"
        case 17..<20: return "B"
        case 14..<17: return "C+"
        case 11..<14: return "C"
        case 8..<11: return "D+"
        case 5..<8: return "D"
        default: return "F"
        }
    }

    // MARK: sums that add up

    /// Whole percents that add up to 100 (largest remainder). All zeros when there is nothing to share.
    static func shares(_ values: [Double]) -> [Int] {
        let total = values.reduce(0, +)
        guard total > 0 else { return values.map { _ in 0 } }
        let raw = values.map { max($0, 0) / total * 100 }
        var out = raw.map { Int($0.rounded(.down)) }
        let left = 100 - out.reduce(0, +)
        let order = raw.indices.sorted {
            let a = raw[$0] - raw[$0].rounded(.down), b = raw[$1] - raw[$1].rounded(.down)
            return a != b ? a > b : $0 < $1
        }
        for i in order.prefix(max(left, 0)) { out[i] += 1 }
        return out
    }

    // MARK: health

    /// Days of rest before a game and games over the 8 days before it, with the battery bars. `gameDays` are
    /// day numbers of the team's finished games. nil when the team has no earlier game.
    static func health(gameDays: [Int], today: Int) -> (rest: Int, games: Int, bars: Int)? {
        guard let newest = gameDays.filter({ $0 < today }).max() else { return nil }
        let rest = max(today - newest - 1, 0)
        let games = gameDays.filter { $0 < today && $0 >= today - 8 }.count
        var bars = 4
        if games >= 3 { bars -= 1 }
        if games >= 4 { bars -= 1 }
        if rest == 0 { bars -= 1 }
        return (rest, games, max(bars, 1))
    }

    /// "<Team> played yesterday, ..." or "<Team> have 2 days of rest ..."
    static func healthText(team: String, rest: Int, games: Int) -> String {
        let g = "\(games) \(games == 1 ? "game" : "games")"
        return rest == 0
            ? "\(team) played yesterday, and have played \(g) over the last 8 days."
            : "\(team) have \(rest) \(rest == 1 ? "day" : "days") of rest before this one and have played \(g) over the last 8 days."
    }

    // MARK: dates

    /// Day number of a Central-time calendar day for an instant.
    static func centralDay(_ d: Date) -> Int? {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = Fmt.central
        f.locale = Locale(identifier: "en_US_POSIX")
        return Hockey.dayNumber(f.string(from: d))
    }

    /// "2026-12-30T23:00Z" (no seconds) and the usual forms.
    static func parseStart(_ s: String) -> Date? {
        if let d = Fmt.parseISO(s) { return d }
        if let r = s.range(of: #"T\d\d:\d\dZ$"#, options: .regularExpression) {
            var t = s
            t.replaceSubrange(r, with: String(s[r].dropLast()) + ":00Z")
            return Fmt.parseISO(t)
        }
        return nil
    }

    // MARK: numbers as words

    static func thousands(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: n)) ?? String(n)
    }

    // MARK: finding the teams and the player (contract 1c)

    /// The two teams of "<away> @ <home>", by key. nil for a side the index does not know.
    static func sides(of game: String, index: CollegeIndex) -> (away: String?, home: String?)? {
        let parts = game.components(separatedBy: " @ ")
        guard parts.count == 2 else { return nil }
        return (index.key(for: parts[0]), index.key(for: parts[1]))
    }

    /// 0 when the player's team (the board's abbreviation) is the away side, 1 when it is the home side.
    static func ownSide(team: String, sides: (away: String?, home: String?), index: CollegeIndex) -> Int? {
        let t = team.trimmingCharacters(in: .whitespaces).lowercased()
        guard !t.isEmpty else { return nil }
        if let a = sides.away, index.teams[a]?.ab.lowercased() == t { return 0 }
        if let h = sides.home, index.teams[h]?.ab.lowercased() == t { return 1 }
        return nil
    }

    private static let suffixes: Set<String> = ["jr", "sr", "ii", "iii", "iv"]

    /// folded words of a name, without a trailing Jr., Sr., II ...
    private static func words(_ name: String, dropSuffix: Bool) -> [String] {
        var w = name.split(separator: " ").map { fold(String($0)) }.filter { !$0.isEmpty }
        if dropSuffix, w.count > 1, let last = w.last, suffixes.contains(last) { w.removeLast() }
        return w
    }

    /// The player in a team's list: the same folded full name; else the same without a Jr. or III; else
    /// first initial and last name when exactly one player matches.
    static func findPlayer(_ name: String, in players: [CollegePlayer]) -> CollegePlayer? {
        let full = words(name, dropSuffix: false).joined()
        guard !full.isEmpty else { return nil }
        if let p = players.first(where: { words($0.name, dropSuffix: false).joined() == full }) { return p }
        let bare = words(name, dropSuffix: true).joined()
        if let p = players.first(where: { words($0.name, dropSuffix: true).joined() == bare }) { return p }
        let w = words(name, dropSuffix: true)
        guard w.count > 1, let first = w.first?.first, let last = w.last else { return nil }
        let hits = players.filter {
            let x = words($0.name, dropSuffix: true)
            return x.count > 1 && x.first?.first == first && x.last == last
        }
        return hits.count == 1 ? hits[0] : nil
    }

    // MARK: the adapter (contract 2c)

    /// The tags the cards compare as whole strings ("12/22|@|VILL"), one per game of the team's table. A game of
    /// the player's own log with the same date uses its own tag; otherwise the tag is built from the table.
    /// A day can hold two games (a tournament in Hawaii: one starts at 06:00 UTC, the next at 03:30 UTC the day
    /// after, and both get the same label). His games of that day then go, in order, with the team's games of
    /// that day that he played in. `ownTags` are newest first, as the game log gives them.
    static func tags(team: CollegeTeam, entries: [CollegeEntry], ownTags: [String]) -> [String] {
        var byDate: [String: [String]] = [:]
        for t in ownTags.reversed() {
            let date = t.split(separator: "|", omittingEmptySubsequences: false).first.map(String.init) ?? ""
            if !date.isEmpty { byDate[date, default: []].append(t) }
        }
        return team.games.enumerated().map { i, g in
            if i < entries.count, entries[i].played, var mine = byDate[g.label], !mine.isEmpty {
                let t = mine.removeFirst()
                byDate[g.label] = mine
                return t
            }
            return "\(g.label)|\(g.venue == "a" ? "@" : "vs")|\(g.oppAb)"
        }
    }

    /// The object the NBA cards read, built from the team table: position, his minutes, points, assists and threes
    /// over the games he played (newest first), and every other player's log in the prop's own stat.
    static func adapter(team: CollegeTeam, player: CollegePlayer, ownTags: [String], statKey: String?) -> NBACard {
        let mine = team.entries(of: player)
        let tags = tags(team: team, entries: mine, ownTags: ownTags)
        func series(_ of: (CollegeLine) -> Double, _ entries: [CollegeEntry]) -> [GameVal] {
            var out: [GameVal] = []
            for i in stride(from: entries.count - 1, through: 0, by: -1) {
                if let l = entries[i].line, i < tags.count { out.append(GameVal(value: of(l), meta: tags[i])) }
            }
            return out
        }
        var extra: [String: Series] = [:]
        extra["minutes"] = Series(games: series({ $0.minutes }, mine))
        extra["points"] = Series(games: series({ $0.pts }, mine))
        extra["assists"] = Series(games: series({ $0.ast }, mine))
        extra["threePointersMade"] = Series(games: series({ $0.tpm }, mine))
        var mates: [Mate] = []
        // a stat that is not in a line (steals, blocks) gives no teammates
        if let key = statKey, stats.contains(key) {
            for p in team.players where p.id != player.id {
                let games = series({ $0.value(key) ?? 0 }, team.entries(of: p))
                mates.append(Mate(player: p.name, pos: p.pos, games: games))
            }
        }
        return NBACard(pos: player.pos, extra: extra, mates: mates)
    }

    // MARK: who is missing

    /// How many of the team's latest games in a row he has missed (0 when he played in the latest). Games
    /// without a box score are skipped: nobody has a line for them.
    static func missedInARow(_ entries: [CollegeEntry], boxed: [Bool]) -> Int {
        var k = 0
        for i in entries.indices.reversed() where i < boxed.count && boxed[i] {
            if entries[i].played { break } else { k += 1 }
        }
        return k
    }

    /// Players with at least 3 games and 10 minutes a game who did not play in the team's latest game, and
    /// who played in an earlier one: most minutes a game first.
    static func missing(team: CollegeTeam, excluding id: String? = nil) -> [CollegePlayer] {
        guard team.games.count >= 2 else { return [] }
        let boxed = team.boxed
        let list = team.players.enumerated().filter { _, p in
            guard p.id != id, p.games >= 3, p.minutes >= 10 else { return false }
            return missedInARow(team.entries(of: p), boxed: boxed) > 0   // at least 3 games played, so he played in an earlier one
        }
        return list.sorted { $0.element.minutes != $1.element.minutes ? $0.element.minutes > $1.element.minutes : $0.offset < $1.offset }.map(\.element)
    }
}

// The NBA card's building blocks have no memberwise initializers (they are read from JSON); the adapter
// makes them by hand.
extension Series {
    init(games: [GameVal]) { self.games = games }
}

extension Mate {
    init(player: String, pos: String, games: [GameVal]) {
        self.player = player
        self.pos = pos
        self.games = games
    }
}

extension NBACard {
    init(pos: String, extra: [String: Series], mates: [Mate]) {
        self.pos = pos
        self.extra = extra
        self.mates = mates
    }
}

// MARK: - Loading

extension API {
    /// One college table: "cbx", or "cbt<team key>". nil when the job has not posted it.
    func collegeTable<T: Decodable>(_ key: String) async throws -> T? {
        let r: DvPEnvelope<T> = try await get("api/dvp", [("sport", key)])
        return r.dvp
    }
}

/// The team tables read so far this session. A table that failed to load is asked for again the next time.
@MainActor
final class CollegeStore {
    static let shared = CollegeStore()
    private var teams: [String: CollegeTeam] = [:]
    private var inflight: [String: Task<CollegeTeam?, Never>] = [:]

    func reset() { teams = [:]; inflight = [:] }

    func team(_ key: String) async -> CollegeTeam? {
        guard !key.isEmpty else { return nil }
        if let t = teams[key] { return t }
        if let task = inflight[key] { return await task.value }
        let task = Task<CollegeTeam?, Never> {
            let t: CollegeTeam? = try? await API.shared.collegeTable("cbt" + key)
            return t
        }
        inflight[key] = task
        let t = await task.value
        inflight[key] = nil
        if let t { teams[key] = t }
        return t
    }
}

// MARK: - What the cards need

/// Everything the college cards share for one player in one game: the two teams, and the player if his
/// team's table lists him. Independent of the stat on screen, so it is kept while the user moves between props.
struct CollegeContext {
    let index: CollegeIndex
    let ownKey: String
    let oppKey: String?
    let own: CollegeTeam?
    let opp: CollegeTeam?
    let player: CollegePlayer?
    /// G, F or C
    let pos: String?
    /// is the player's team the home side of the board's game string; nil when it can not be told
    let ownHome: Bool?
    let neutral: Bool

    var ownRef: CollegeTeamRef? { index.teams[ownKey] }
    var oppRef: CollegeTeamRef? { oppKey.flatMap { index.teams[$0] } }
    var ownName: String { own?.name ?? ownRef?.name ?? "" }
    var ownShort: String { own?.short ?? ownRef?.short ?? "" }
    var oppName: String { opp?.name ?? oppRef?.name ?? "" }
    var oppShort: String { opp?.short ?? oppRef?.short ?? "" }
    var oppAb: String { opp?.ab ?? oppRef?.ab ?? "" }
    var oppColor: String { opp?.color ?? "" }
    var n: Int { index.n }
    var group: String { College.group(pos) }

    /// "Home" or "Away" for the player's team today; nil on a neutral court or when unknown.
    var venue: String? {
        guard !neutral, let h = ownHome else { return nil }
        return h ? "Home" : "Away"
    }

    /// The row of the DEF table for where the opponent's defense plays today: "Away" when that is unknown or neutral.
    var oppDefenseVenue: String {
        guard !neutral, let h = ownHome else { return "Away" }
        return h ? "Away" : "Home"
    }

    /// The opponent's rank against the player's position in a stat (the overall rank when he has no position or no rank).
    func oppRank(_ stat: String) -> (rank: Int, positional: Bool)? {
        guard let oppKey, let i = index.statIndex(stat) else { return nil }
        return index.rank(team: oppKey, pos: pos, stat: i)
    }

    /// The letter of the Matchup tile for the prop's stat and the side on screen. nil for a stat the tables do not cover.
    func tileGrade(prop stat: String, over: Bool) -> (letter: String, favorable: Int)? {
        guard let key = College.statKey(prop: stat), let r = oppRank(key) else { return nil }
        return (College.grade(rank: r.rank, of: n, over: over), College.favorable(rank: r.rank, of: n, over: over))
    }

    /// His rank among players of his position in a stat, and the number of players ranked at the position.
    func posRank(prop stat: String) -> (rank: Int, of: Int)? {
        guard let p = player, let key = College.statKey(prop: stat), let i = index.statIndex(key), i < p.rank.count,
              p.rank[i] > 0, let total = index.npos[p.pos] else { return nil }
        return (p.rank[i], total)
    }

    /// The team's missing teammates for Roster Insights and the "w/o" chips: at most three.
    var missingMates: [CollegePlayer] {
        guard let own, let player else { return [] }
        return Array(College.missing(team: own, excluding: player.id).prefix(3))
    }

    /// The team game a game of the player's log was played in: by its tag (`tags` are the adapter's, one per
    /// team game), so two games on one day are told apart; by its date label when the tag is not among them.
    func teamGame(forMeta meta: String, tags: [String]) -> (index: Int, game: CollegeGame)? {
        guard let own else { return nil }
        if let i = tags.firstIndex(of: meta), i < own.games.count { return (i, own.games[i]) }
        let date = meta.split(separator: "|", omittingEmptySubsequences: false).first.map(String.init) ?? ""
        guard !date.isEmpty, let i = own.games.firstIndex(where: { $0.label == date }) else { return nil }
        return (i, own.games[i])
    }

    /// The tags of the team's games for this player (see `College.tags`).
    func tags(ownTags: [String]) -> [String] {
        guard let own, let player else { return [] }
        return College.tags(team: own, entries: own.entries(of: player), ownTags: ownTags)
    }

    // MARK: the chips and the filter

    /// The average the Minutes chip shows (and filters by), one decimal.
    var minutesText: String? {
        guard let p = player, p.minutes > 0 else { return nil }
        return Fmt.f1(p.minutes)
    }

    /// The attempts the Attempts chip is about: FGA for points and its sums, 3PTA for threes. nil for any other stat.
    func attempts(prop stat: String) -> (label: String, value: String)? {
        guard let p = player, let key = College.statKey(prop: stat) else { return nil }
        if ["pts", "pra", "pr", "pa"].contains(key), let v = p.fga, v > 0 { return ("FGA", Fmt.f1(v)) }
        if key == "tpm", let v = p.tpa, v > 0 { return ("3PTA", Fmt.f1(v)) }
        return nil
    }

    /// Does one game of the player's log pass the filters that are on?
    func passes(_ g: GameVal, tags: [String], stat: String, venue: String, without: String, minimum: Double?, third: String, drank: Bool, attempts wantAttempts: Bool) -> Bool {
        let tg = teamGame(forMeta: g.meta, tags: tags)
        let key = College.statKey(prop: stat)
        let si = key.flatMap { index.statIndex($0) }
        if !venue.isEmpty {
            let v = tg?.game.venue ?? (g.isAway ? "a" : "h")
            guard v == (venue == "Home" ? "h" : "a") else { return false }
        }
        if !without.isEmpty {
            guard let tg, let own, let mate = own.players.first(where: { $0.name == without }) else { return false }
            if own.entries(of: mate)[tg.index].played { return false }
        }
        if !third.isEmpty {
            guard let tg, let si, let r = oppRankFor(tg.game, si, positional: true), College.third(rank: r, of: n).code == third else { return false }
        }
        if drank {
            guard let tg, let si, let today = todayRank(si, positional: false), let r = oppRankFor(tg.game, si, positional: false),
                  College.third(rank: r, of: n) == College.third(rank: today, of: n) else { return false }
        }
        if minimum != nil || wantAttempts {
            guard let tg, let own, let player, let line = own.entries(of: player)[tg.index].line else { return false }
            if let minimum, line.minutes < minimum { return false }
            if wantAttempts {
                guard let a = attempts(prop: stat), let thr = Double(a.value) else { return false }
                if (a.label == "FGA" ? line.fga : line.tpa) < thr { return false }
            }
        }
        return true
    }

    /// Today's opponent's rank in a stat: against the player's position, or overall.
    func todayRank(_ stat: Int, positional: Bool) -> Int? {
        guard let oppKey else { return nil }
        return positional ? index.positionalRank(team: oppKey, pos: pos, stat: stat) : index.overallRank(team: oppKey, stat: stat)
    }

    /// The rank of the opponent of a past game. nil when that opponent is not in the index.
    private func oppRankFor(_ game: CollegeGame, _ stat: Int, positional: Bool) -> Int? {
        guard index.teams[game.oppKey] != nil else { return nil }
        return positional ? index.positionalRank(team: game.oppKey, pos: pos, stat: stat) : index.overallRank(team: game.oppKey, stat: stat)
    }

    // MARK: loading

    /// Finds the two teams of a board row and loads their tables.
    static func build(prop p: Prop, index: CollegeIndex) async -> CollegeContext? {
        guard index.n > 1, let sides = College.sides(of: p.game, index: index) else { return nil }
        var side = College.ownSide(team: p.team, sides: sides, index: index)
        var ownKey: String?, oppKey: String?
        var preloaded: [String: CollegeTeam] = [:]
        if let s = side {
            ownKey = s == 0 ? sides.away : sides.home
            oppKey = s == 0 ? sides.home : sides.away
        } else {
            // neither abbreviation fits: the team whose list has the player
            for (i, k) in [sides.away, sides.home].enumerated() {
                guard let k, let t = await CollegeStore.shared.team(k) else { continue }
                preloaded[k] = t
                if ownKey == nil, College.findPlayer(p.player, in: t.players) != nil {
                    ownKey = k
                    side = i
                    oppKey = i == 0 ? sides.home : sides.away
                }
            }
        }
        guard let ownKey else { return nil }
        let own: CollegeTeam?
        if let t = preloaded[ownKey] { own = t } else { own = await CollegeStore.shared.team(ownKey) }
        let opp: CollegeTeam?
        if let k = oppKey {
            if let t = preloaded[k] { opp = t } else { opp = await CollegeStore.shared.team(k) }
        } else {
            opp = nil
        }
        let player = own.flatMap { College.findPlayer(p.player, in: $0.players) }
        let pos = player.flatMap { $0.pos.isEmpty ? nil : $0.pos }
        var neutral = false
        if let nx = own?.next, nx.venue == "n", nx.oppKey == oppKey { neutral = true }
        return CollegeContext(index: index, ownKey: ownKey, oppKey: oppKey, own: own, opp: opp, player: player, pos: pos,
                              ownHome: side.map { $0 == 1 }, neutral: neutral)
    }
}
