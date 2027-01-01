import Foundation

// MARK: - Position rank: the math
// Where a hockey player stands among everyone at his position: one table per position comes from the
// daily hockey job (each player's totals over his last 5, 10 and 20 games, this season and last).
// This file divides, ranks and joins today's lines to the players. It imports Foundation only, so the
// command-line check in Checks/posrank_math_check.swift builds it on its own. The rules are in
// props-board-site/tests/posrank_contract.md, section 2; the website's PR-CORE block does the same.

// MARK: Reading a table

/// Decoding that never fails on a stray field: a number that is not one is just missing.
private struct PRKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

/// Stands in for one array element that could not be read, so the reading goes on past it.
private struct PRSkip: Decodable { init(from decoder: Decoder) throws {} }

private extension KeyedDecodingContainer where K == PRKey {
    func string(_ k: String) -> String? {
        if let s = try? decode(String.self, forKey: PRKey(k)) { return s }
        if let d = try? decode(Double.self, forKey: PRKey(k)) { return d == d.rounded() ? String(Int(d)) : String(d) }
        return nil
    }
    func double(_ k: String) -> Double? {
        if let d = try? decode(Double.self, forKey: PRKey(k)), d.isFinite { return d }
        if let s = try? decode(String.self, forKey: PRKey(k)), let d = Double(s), d.isFinite { return d }
        return nil
    }
    func int(_ k: String) -> Int? { double(k).flatMap { Int(exactly: $0.rounded()) } }
    /// a list of totals; one entry that is not a number makes the whole list missing
    func totals(_ k: String) -> [Double]? {
        guard var c = try? nestedUnkeyedContainer(forKey: PRKey(k)) else { return nil }
        var out: [Double] = []
        while !c.isAtEnd {
            guard let d = try? c.decode(Double.self), d.isFinite else { return nil }
            out.append(d)
        }
        return out
    }
}

/// One player of a position's table.
struct PRPlayer: Decodable {
    var id: Int
    /// the name as the table spells it
    var n: String
    /// the club of his latest game, as a short name
    var t: String
    /// the headshot's address ("" when there is none)
    var hs: String
    /// games this season and the totals, in the order of the table's stats
    var gp: Int
    var s: [Double]?
    var l5: [Double]?, l10: [Double]?, l20: [Double]?
    /// games last season and the totals; nil when he did not play
    var pg: Int?
    var p: [Double]?

    init(id: Int, n: String, t: String = "", hs: String = "", gp: Int = 0, s: [Double]? = nil,
         l5: [Double]? = nil, l10: [Double]? = nil, l20: [Double]? = nil, pg: Int? = nil, p: [Double]? = nil) {
        self.id = id; self.n = n; self.t = t; self.hs = hs; self.gp = gp; self.s = s
        self.l5 = l5; self.l10 = l10; self.l20 = l20; self.pg = pg; self.p = p
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: PRKey.self)
        guard let id = c.int("id") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "player without an id"))
        }
        self.id = id
        n = c.string("n") ?? ""
        t = c.string("t") ?? ""
        hs = c.string("hs") ?? ""
        gp = c.int("gp") ?? 0
        s = c.totals("s")
        l5 = c.totals("l5"); l10 = c.totals("l10"); l20 = c.totals("l20")
        pg = c.int("pg")
        p = c.totals("p")
    }
}

/// One of the next days' games: start (UTC, as the table has it), away club, home club.
struct PRUpGame: Decodable {
    var start: String
    var away: String
    var home: String

    init(_ start: String, _ away: String, _ home: String) { self.start = start; self.away = away; self.home = home }

    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        start = try c.decode(String.self)
        away = try c.decode(String.self)
        home = try c.decode(String.self)
    }
}

/// A position's table, as the daily job posts it. Missing or unknown fields never fail the reading;
/// a table with no list of players or no list of stats is not a table.
struct PRTable: Decodable {
    var pos: String
    var u: String
    var sid: String
    var stats: [String]
    /// the fewest games that count in each range ("l5", "l10", "l20", "s", "p")
    var min: [String: Int]
    var pl: [PRPlayer]
    /// the board's own spellings (folded) of a player's name, by player id
    var al: [String: [String]]
    /// per club, in the order of `stats`: its league rank in what it allows per game to this position
    var dvp: [String: [Int?]]
    var up: [PRUpGame]

    init(pos: String = "", u: String = "", sid: String = "", stats: [String], min: [String: Int] = [:], pl: [PRPlayer],
         al: [String: [String]] = [:], dvp: [String: [Int?]] = [:], up: [PRUpGame] = []) {
        self.pos = pos; self.u = u; self.sid = sid; self.stats = stats; self.min = min; self.pl = pl
        self.al = al; self.dvp = dvp; self.up = up
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: PRKey.self)
        stats = try c.decode([String].self, forKey: PRKey("stats"))
        var list = try c.nestedUnkeyedContainer(forKey: PRKey("pl"))
        var players: [PRPlayer] = []
        while !list.isAtEnd {
            let before = list.currentIndex
            if let p = try? list.decode(PRPlayer.self) { players.append(p) } else { _ = try? list.decode(PRSkip.self) }
            if list.currentIndex == before { break }
        }
        pl = players
        pos = c.string("pos") ?? ""
        u = c.string("u") ?? ""
        sid = c.string("sid") ?? ""
        var m: [String: Int] = [:]
        if let raw = try? c.decode([String: Double].self, forKey: PRKey("min")) {
            for (k, v) in raw where v.isFinite { m[k] = Int(v) }
        }
        min = m
        al = (try? c.decode([String: [String]].self, forKey: PRKey("al"))) ?? [:]
        var d: [String: [Int?]] = [:]
        if let raw = try? c.decode([String: [Double?]].self, forKey: PRKey("dvp")) {
            for (k, v) in raw { d[k] = v.map { x in x.flatMap { $0.isFinite ? Int($0) : nil } } }
        }
        dvp = d
        var games: [PRUpGame] = []
        if var up = try? c.nestedUnkeyedContainer(forKey: PRKey("up")) {
            while !up.isAtEnd {
                let before = up.currentIndex
                if let g = try? up.decode(PRUpGame.self) { games.append(g) } else { _ = try? up.decode(PRSkip.self) }
                if up.currentIndex == before { break }
            }
        }
        self.up = games
    }
}

// MARK: Ranges, stats and words

/// The five ranges, in the order the screen shows them.
enum PRRange: String, CaseIterable {
    case l5, l10, l20, s, p

    /// games counted for the last-N ranges
    var games: Int? {
        switch self {
        case .l5: return 5
        case .l10: return 10
        case .l20: return 20
        default: return nil
        }
    }

    /// "L5", or the year the season began ("2026", "2025"); `sid` is the table's season id (20262027)
    func label(sid: String, now: Date = Date()) -> String {
        switch self {
        case .l5: return "L5"
        case .l10: return "L10"
        case .l20: return "L20"
        case .s, .p:
            let back = self == .p ? 1 : 0
            if sid.count == 8, sid.allSatisfy(\.isNumber), let y = Int(sid.prefix(4)) { return String(y - back) }
            // no season id: the season starts in the fall
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: "America/Chicago") ?? .current
            let c = cal.dateComponents([.year, .month], from: now)
            let start = (c.month ?? 1) >= 9 ? (c.year ?? 2026) : (c.year ?? 2026) - 1
            return String(start - back)
        }
    }

    /// "Last 5 games", "This season", "Last season": read out loud for the control
    var spoken: String {
        switch self {
        case .l5, .l10, .l20: return "Last \(games ?? 0) games"
        case .s: return "This season"
        case .p: return "Last season"
        }
    }
}

enum PRStat {
    /// the stats in the order the screen offers them, with the full name and the short label
    static let names: [String: (full: String, short: String)] = [
        "p": ("Points", "Points"), "g": ("Goals", "Goals"), "a": ("Assists", "Assists"),
        "sog": ("Shots On Goal", "SOG"), "ppp": ("Power Play Points", "PP Points"),
        "hit": ("Hits", "Hits"), "blk": ("Blocked Shots", "Blocks"),
        "sv": ("Saves", "Saves"), "ga": ("Goals Against", "Goals Against"), "sa": ("Shots Against", "Shots Against"),
    ]
    static let order = ["p", "g", "a", "sog", "ppp", "hit", "blk", "sv", "ga", "sa"]

    /// the board's own names for a stat, the preferred one first. Goals against and shots against have none. Hits and
    /// blocks have theirs: a sportsbook seldom posts either, but the player's card has a tab for both (OwnLine.swift).
    static let board: [String: [String]] = [
        "sog": ["shots_onGoal"], "g": ["goals"], "a": ["assists"], "p": ["points", "goals+assists"],
        "ppp": ["powerPlay_goals+assists"], "hit": ["hits"], "blk": ["blocks"], "sv": ["goalie_saves"],
    ]
    private static let boardOf: [String: String] = [
        "shots_ongoal": "sog", "goals": "g", "assists": "a", "points": "p", "goals+assists": "p",
        "powerplay_goals+assists": "ppp", "hits": "hit", "blocks": "blk", "goalie_saves": "sv",
    ]

    /// the rank stat a board stat stands for, or nil when there is none (the card gets no tile then)
    static func key(forBoard stat: String) -> String? { boardOf[stat.lowercased()] }

    static func full(_ k: String) -> String { names[k]?.full ?? k.uppercased() }
    static func short(_ k: String) -> String { names[k]?.short ?? k.uppercased() }

    /// the stats a table holds, in screen order
    static func offered(_ t: PRTable) -> [String] { order.filter { t.stats.contains($0) } }
}

enum PRPos {
    /// C, L, R, D, G: the title word, the plural and the singular
    static let words: [String: (title: String, plural: String, single: String)] = [
        "C": ("Center", "centers", "center"), "L": ("Left Wing", "left wings", "left wing"),
        "R": ("Right Wing", "right wings", "right wing"), "D": ("Defenseman", "defensemen", "defenseman"),
        "G": ("Goalie", "goalies", "goalie"),
    ]
    static let order = ["C", "L", "R", "D", "G"]
    /// the letter behind the table's address: api/dvp?sport=nhlr<letter>
    static func key(_ pos: String) -> String? { words[pos] == nil ? nil : pos.lowercased() }
}

// MARK: Folding and text

/// Letters only, accents dropped, lower case: how a name is compared.
func prFold(_ s: String?) -> String {
    var out = String.UnicodeScalarView()
    for u in (s ?? "").decomposedStringWithCanonicalMapping.lowercased().unicodeScalars where u.value >= 97 && u.value <= 122 { out.append(u) }
    return String(out)
}

/// JavaScript's Math.round: halves go up
private func roundHalfUp(_ v: Double) -> Double { (v + 0.5).rounded(.down) }

/// 3.8 -> "3.80", 0.566 -> "0.57", 26.83 -> "26.8": two decimals under ten, one from ten up.
func prAvg(_ v: Double) -> String {
    guard v.isFinite else { return "–" }
    if abs(v) < 9.995 { return String(format: "%.2f", roundHalfUp(v * 100 + 1e-7) / 100) }
    return String(format: "%.1f", roundHalfUp(v * 10 + 1e-7) / 10)
}

/// American odds as what one unit pays back, so prices can be compared.
private func prPay(_ v: Double) -> Double { v > 0 ? 1 + v / 100 : 1 + 100 / abs(v) }

/// The number a piece of text starts with ("+105" -> 105, "-146 " -> -146), or nil; like JavaScript's parseFloat.
private func prLeadingNumber(_ s: String) -> Double? {
    let t = Array(s.trimmingCharacters(in: .whitespaces))
    var i = 0, text = ""
    if i < t.count, t[i] == "+" || t[i] == "-" { text.append(t[i]); i += 1 }
    var digits = 0
    while i < t.count, t[i].isASCII, t[i].isNumber { text.append(t[i]); i += 1; digits += 1 }
    if i < t.count, t[i] == "." {
        var frac = ""
        var j = i + 1
        while j < t.count, t[j].isASCII, t[j].isNumber { frac.append(t[j]); j += 1 }
        if digits > 0 || !frac.isEmpty { text += "." + frac; digits += frac.count }
    }
    return digits > 0 ? Double(text) : nil
}

/// The best Over price among a row's books ("fanduel|-146/+112,draftkings|-150/+120" -> -146), or nil when there is none.
func prBestOdds(_ books: String?) -> Double? {
    var best: Double?
    for b in (books ?? "").split(separator: ",", omittingEmptySubsequences: false) {
        let parts = b.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count > 1 else { continue }
        let over = parts[1].split(separator: "/", omittingEmptySubsequences: false).first.map(String.init) ?? ""
        guard let v = prLeadingNumber(over), v != 0 else { continue }
        if best == nil || prPay(v) > prPay(best!) { best = v }
    }
    return best
}

/// A price written with its sign: "−146", "+105", "–" when there is none.
func prPriceText(_ v: Double?) -> String {
    guard let v, v.isFinite else { return "–" }
    return (v > 0 ? "+" : "\u{2212}") + String(Int(roundHalfUp(abs(v))))
}

/// "Emil Heineman" stays; a name longer than 15 characters becomes first initial and the rest ("D. Sterling-Longname").
func prShortName(_ name: String) -> String {
    guard name.count > 15 else { return name }
    let w = name.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    guard w.count > 1, let f = w[0].first else { return name }
    return "\(f). " + w.dropFirst().joined(separator: " ")
}

// MARK: Ranking

/// A player's games and total in a range, or nil when he has not played enough games for it.
func prCell(_ t: PRTable, _ r: PRPlayer, _ rng: PRRange, _ si: Int) -> (n: Int, tot: Double)? {
    func at(_ a: [Double]?) -> Double? { a.flatMap { si >= 0 && si < $0.count ? $0[si] : nil } }
    switch rng {
    case .l5: return at(r.l5).map { (5, $0) }
    case .l10: return at(r.l10).map { (10, $0) }
    case .l20: return at(r.l20).map { (20, $0) }
    case .s, .p:
        let n = (rng == .s ? r.gp : r.pg) ?? 0
        let need = Swift.max(1, t.min[rng.rawValue] ?? 1)
        guard n >= need, let tot = at(rng == .s ? r.s : r.p) else { return nil }
        return (n, tot)
    }
}

/// One ranked player.
struct PREntry {
    var player: PRPlayer
    var n: Int
    var tot: Double
    var avg: Double
    var rank: Int
}

private func prLocalizedBefore(_ a: String, _ b: String) -> Int {
    switch a.compare(b, options: [], range: nil, locale: Locale(identifier: "en_US")) {
    case .orderedAscending: return -1
    case .orderedDescending: return 1
    case .orderedSame: return 0
    }
}

/// Everyone who qualifies, highest average first. Exactly equal averages share a rank and the next rank
/// is skipped (1st, 1st, 3rd). Averages are compared as fractions, never as rounded numbers.
func prRank(_ t: PRTable?, _ rng: PRRange, _ st: String) -> [PREntry] {
    guard let t, let si = t.stats.firstIndex(of: st) else { return [] }
    var out: [PREntry] = []
    for r in t.pl {
        if let c = prCell(t, r, rng, si) { out.append(PREntry(player: r, n: c.n, tot: c.tot, avg: c.tot / Double(c.n), rank: 0)) }
    }
    out.sort { a, b in
        let d = b.tot * Double(a.n) - a.tot * Double(b.n)
        if d != 0 { return d < 0 }
        let byName = prLocalizedBefore(a.player.n, b.player.n)
        if byName != 0 { return byName < 0 }
        return a.player.id < b.player.id
    }
    for i in out.indices {
        out[i].rank = i > 0 && out[i].tot * Double(out[i - 1].n) == out[i - 1].tot * Double(out[i].n) ? out[i - 1].rank : i + 1
    }
    return out
}

// MARK: Today's lines

/// One row of the board: the fields of it the rank list uses.
struct PRRow {
    var player: String
    var team: String
    var stat: String
    var line: Double?
    var isMain: Bool
    var books: String
    var game: String
    /// Over hit rates, by "h2h", "l5", "l10", "l20", "season"
    var hit: [String: Double]

    init(player: String, team: String = "", stat: String, line: Double?, isMain: Bool = true, books: String = "",
         game: String = "", hit: [String: Double] = [:]) {
        self.player = player; self.team = team; self.stat = stat; self.line = line; self.isMain = isMain
        self.books = books; self.game = game; self.hit = hit
    }
}

/// A row and how much the board's name for its stat is preferred (0 = the first name).
struct PRLine {
    var row: PRRow
    var pri: Int
}

/// The board's main lines for one rank stat, by folded player name (in the order the names first came).
struct PRLineMap {
    private(set) var keys: [String] = []
    private(set) var byKey: [String: [PRLine]] = [:]

    var isEmpty: Bool { keys.isEmpty }
    subscript(key: String) -> [PRLine]? { byKey[key] }

    fileprivate mutating func set(_ k: String, _ list: [PRLine]) {
        if byKey[k] == nil { keys.append(k) }
        byKey[k] = list
    }
}

/// The main lines for one rank stat. `names`: the board's names for the stat, the preferred one first.
/// An alternate line never counts, and neither does a row with no line or no player.
func prLineMap(_ rows: [PRRow], names: [String]) -> PRLineMap {
    let want = names.map { $0.lowercased() }
    var m = PRLineMap()
    for x in rows {
        guard let pri = want.firstIndex(of: x.stat.lowercased()), x.line != nil, x.isMain else { continue }
        let f = prFold(x.player)
        guard !f.isEmpty else { continue }
        var list = m[f] ?? []
        if let at = list.firstIndex(where: { $0.row.team == x.team }) {
            if pri < list[at].pri { list[at] = PRLine(row: x, pri: pri) }
        } else {
            list.append(PRLine(row: x, pri: pri))
        }
        m.set(f, list)
    }
    return m
}

/// Which line belongs to which player of a table: by name, or by one of the board's own spellings the table lists.
/// When the board names a club that `club` knows, it has to be the player's own, so two players who share a name
/// never get each other's line.
func prJoin(_ t: PRTable?, _ lines: PRLineMap?, club: (String) -> String?) -> [Int: PRRow] {
    var out: [Int: PRLine] = [:]
    guard let t, let lines else { return [:] }
    var by: [String: [PRPlayer]] = [:]
    for r in t.pl {
        for f in [prFold(r.n)] + (t.al[String(r.id)] ?? []) { by[f, default: []].append(r) }
    }
    for f in lines.keys {
        guard let rs = by[f], let list = lines[f] else { continue }
        for q in list {
            let ab = q.row.team.isEmpty ? nil : club(q.row.team)
            guard let r = rs.first(where: { ab == nil || ab == $0.t }) else { continue }
            if let had = out[r.id], q.pri >= had.pri { continue }
            out[r.id] = q
        }
    }
    return out.mapValues { $0.row }
}

/// The club a row's player faces: the other club of the board's "Away Name @ Home Name", with the player's own club
/// taken from the table (`own`) or, when that is not one of the two, from the board's team. nil when it cannot be told.
func prOpponent(game: String, boardTeam: String, own: String, club: (String) -> String?) -> String? {
    let parts = game.components(separatedBy: " @ ").map { club($0.trimmingCharacters(in: .whitespaces)) }
    guard parts.count == 2, let a = parts[0], let b = parts[1] else { return nil }
    let mine = [a, b].contains(own) ? own : club(boardTeam)
    return mine == a ? b : mine == b ? a : nil
}

// MARK: Coming games

struct PRGameSlot {
    var key: String
    var away: String
    var home: String
    var time: String
}

struct PRDay {
    var key: String
    var label: String
    var games: [PRGameSlot]
}

private let prIso: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    return f
}()
private let prIsoFraction: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
}()

/// The coming games a table lists, grouped by day. Games that began over four hours ago are gone, and so are
/// games with a start that is not a date or a club that is missing.
func prDays(_ t: PRTable?, now: Date, day: (Date) -> String, time: (Date) -> String) -> [PRDay] {
    var out: [PRDay] = []
    for g in t?.up ?? [] {
        guard let d = prIso.date(from: g.start) ?? prIsoFraction.date(from: g.start), !g.away.isEmpty, !g.home.isEmpty,
              d >= now.addingTimeInterval(-4 * 3600) else { continue }
        let k = day(d)
        let slot = PRGameSlot(key: g.start + "|" + g.away + "|" + g.home, away: g.away, home: g.home, time: time(d))
        if let i = out.firstIndex(where: { $0.key == k }) { out[i].games.append(slot) } else { out.append(PRDay(key: k, label: k, games: [slot])) }
    }
    return out
}

// MARK: The caption

/// The line under the heading: what is averaged and how many players are in it.
func prCaption(pos: String, range: PRRange, min need: Int?, n: Int, shown: Int) -> String {
    let w = PRPos.words[pos] ?? PRPos.words["C"]!
    let who = n == 1 ? w.single : w.plural, min = Swift.max(1, need ?? 1)
    func g(_ k: Int) -> String { k == 1 ? "1 game" : "\(k) games" }
    let t: String
    if let k = range.games {
        t = n > 0 ? "Average over each player's last \(k) games this season. \(n) \(who) \(n == 1 ? "has" : "have") played that many."
                  : "No \(w.single) has played \(k) games yet this season."
    } else if range == .s {
        t = n > 0 ? "Average this season. \(n) \(who) \(n == 1 ? "has" : "have") played at least \(g(min))."
                  : "No \(w.single) has played \(g(min)) yet this season."
    } else {
        t = n > 0 ? "Average last season. \(n) \(who) played at least \(g(min))."
                  : "No \(w.single) listed here played \(g(min)) last season."
    }
    return n > 0 && shown < n ? t + " Showing \(shown)." : t
}
