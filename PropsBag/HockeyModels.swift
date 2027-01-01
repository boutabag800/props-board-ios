import Foundation

// MARK: - Hockey data
// The NHL shot tables behind the Shot Chart, Shot Outcomes and Matchup pages. The game rows come as
// JSON arrays that mix strings, numbers and nested arrays, so they are read by position. Every piece
// is read on its own: a missing or odd piece hides the one card that needs it, not all of them.

enum Hockey {
    /// Lower case, accents dropped, letters a-z only.
    static func fold(_ s: String?) -> String {
        String((s ?? "").folding(options: .diacriticInsensitive, locale: nil).lowercased().unicodeScalars
            .filter { $0.value >= 97 && $0.value <= 122 })
    }

    static let zoneLabels = ["LOW LEFT", "LOW", "LOW RIGHT", "BOARDS", "SLOT", "BOARDS", "LEFT", "POINT", "RIGHT"]
    static let zoneSpoken = ["Low left", "Low", "Low right", "Left boards", "Slot", "Right boards", "Left", "Point", "Right"]

    static func group(of pos: String) -> String { HockeyRank.group(of: pos) }

    static func groupName(_ g: String) -> String {
        ["D": "Defensemen", "C": "Centers", "W": "Wingers", "F": "Forwards"][g] ?? g
    }

    /// "2026-12-27" -> "12/27"
    static func md(_ iso: String) -> String {
        let p = iso.split(separator: "-")
        guard p.count == 3, let m = Int(p[1]), let d = Int(p[2]) else { return iso }
        return "\(m)/\(d)"
    }

    /// One decimal, halves rounded up (1.45 -> 1.5).
    static func h1(_ v: Double) -> String { String(format: "%.1f", (v * 10 + 0.0000001).rounded() / 10) }

    static func signed1(_ v: Double) -> String {
        let r = (v * 10 + 0.0000001).rounded() / 10
        return (r > 0 ? "+" : "") + String(format: "%.1f", r)
    }

    private static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// Whole days since a fixed day, for "2026-12-27".
    static func dayNumber(_ iso: String) -> Int? {
        let p = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        guard let d = utc.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return nil }
        return Int((d.timeIntervalSince1970 / 86400).rounded())
    }
}

/// One cell of a game row: a string, a number or a list of numbers.
private struct HCell: Decodable {
    var str: String?
    var num: Double?
    var list: [Double] = []

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.singleValueContainer(), !c.decodeNil() else { return }
        if let s = try? c.decode(String.self) { str = s; num = Double(s); return }
        if let n = try? c.decode(Double.self) { num = n; return }
        if let a = try? c.decode([Num].self) { list = a.map { $0.value ?? 0 } }
    }
}

private struct HRow: Decodable {
    let cells: [HCell]
    init(from decoder: Decoder) throws {
        cells = (try? decoder.singleValueContainer().decode([HCell].self)) ?? []
    }
    func s(_ i: Int) -> String { i < cells.count ? (cells[i].str ?? cells[i].num.map { Fmt.num($0) } ?? "") : "" }
    func n(_ i: Int) -> Double { i < cells.count ? (cells[i].num ?? 0) : 0 }
    func l(_ i: Int) -> [Double] { i < cells.count ? cells[i].list : [] }
}

// MARK: League

struct HockeyTeamName {
    let name: String
    let nick: String
    let keys: [String]

    init(from c: KeyedDecodingContainer<AnyKey>) {
        name = c.str("n") ?? ""
        nick = c.str("c") ?? ""
        keys = (c.arr("k") as [String]).map { Hockey.fold($0) }
    }
}

private struct HockeyTeamBox: Decodable {
    let team: HockeyTeamName
    init(from decoder: Decoder) throws {
        team = HockeyTeamName(from: try decoder.container(keyedBy: AnyKey.self))
    }
}

/// Power play (goals, chances, percent, chances per game, rank) or penalty kill.
struct HockeySpecial: Decodable {
    let pct: Double?
    let perGame: Double?
    let rank: Int?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        pct = c.num("pct")
        perGame = c.num("pg")
        rank = c.num("rk").map { Int($0) }
    }
}

struct HockeyShotMix {
    let onGoal: Double
    let blocked: Double
    let missed: Double
}

private struct HockeyMixBox: Decodable {
    let mix: HockeyShotMix?
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        if let on = c.num("on"), let bl = c.num("bl"), let mi = c.num("mi") {
            mix = HockeyShotMix(onGoal: on, blocked: bl, missed: mi)
        } else {
            mix = nil
        }
    }
}

struct HockeyLeague: Decodable {
    let through: String
    let season: String
    let pos: [String: HockeyShotMix]
    let teams: [String: HockeyTeamName]
    let pp: [String: HockeySpecial]
    let pk: [String: HockeySpecial]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        through = c.str("u") ?? ""
        season = c.str("season") ?? ""
        let rawPos: [String: HockeyMixBox] = c.obj("pos") ?? [:]
        pos = rawPos.compactMapValues { $0.mix }
        let rawTeams: [String: HockeyTeamBox] = c.obj("teams") ?? [:]
        teams = rawTeams.mapValues { $0.team }
        pp = c.obj("pp") ?? [:]
        pk = c.obj("pk") ?? [:]
    }

    /// The club whose name, nickname or abbreviation is `name`.
    func code(matching name: String) -> String? {
        let f = Hockey.fold(name)
        guard !f.isEmpty else { return nil }
        let sorted = teams.sorted { $0.key < $1.key }
        if let hit = sorted.first(where: { $0.value.keys.contains(f) || Hockey.fold($0.value.name) == f || Hockey.fold($0.key) == f }) { return hit.key }
        return sorted.first { !$0.value.nick.isEmpty && f.hasSuffix(Hockey.fold($0.value.nick)) }?.key
    }
}

// MARK: Skater

struct HockeyGame {
    let date: String
    let opp: String
    let home: Bool
    let toi: Double
    let goals: Double
    let assists: Double
    let sog: Double
    let blocks: Double
    let hits: Double
    let zones: [Double]
    let onGoal: Double
    let blocked: Double
    let missed: Double
    /// goals by zone, nine numbers in the usual zone order; empty when the row has none
    let goalZones: [Double]
}

struct HockeyPriorGame {
    let date: String
    let opp: String
    let zones: [Double]
    let onGoal: Double
    let blocked: Double
    let missed: Double
    let goalZones: [Double]
}

struct HockeySkater: Decodable {
    /// the league's id for him: the key into the position tables (Pos Rank); nil when the table has none
    let id: Int?
    let name: String
    let team: String
    let pos: String
    let headshot: URL?
    let through: String
    let season: String
    let games: [HockeyGame]
    let prior: [HockeyPriorGame]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let n = c.str("n"), !n.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "skater without a name"))
        }
        name = n
        id = c.num("id").flatMap { Int(exactly: $0) }
        team = c.str("t") ?? ""
        pos = c.str("pos") ?? ""
        headshot = (c.str("hs")).flatMap { $0.isEmpty ? nil : URL(string: $0) }
        through = c.str("u") ?? ""
        season = c.str("season") ?? ""
        let g: [HRow] = c.arr("g")
        games = g.compactMap { r in
            let z = r.l(9)
            guard !r.s(0).isEmpty, z.count == 9 else { return nil }
            return HockeyGame(date: r.s(0), opp: r.s(1), home: r.n(2) != 0, toi: r.n(3), goals: r.n(4), assists: r.n(5),
                              sog: r.n(6), blocks: r.n(7), hits: r.n(8), zones: z, onGoal: r.n(10), blocked: r.n(11), missed: r.n(12),
                              goalZones: r.l(13).count == 9 ? r.l(13) : [])
        }
        let p: [HRow] = c.arr("p")
        prior = p.compactMap { r in
            let z = r.l(2)
            guard !r.s(0).isEmpty, z.count == 9 else { return nil }
            return HockeyPriorGame(date: r.s(0), opp: r.s(1), zones: z, onGoal: r.n(3), blocked: r.n(4), missed: r.n(5),
                                   goalZones: r.l(6).count == 9 ? r.l(6) : [])
        }
    }
}

// MARK: Club

struct HockeyPastGame {
    let date: String
    let opp: String
    let home: Bool
    let goalsFor: Int
    let goalsAgainst: Int
    let kind: String
    /// the game's id for its page (a seventh item of the row); nil in an older table, whose chip stays plain
    var id: String? = nil
}

struct HockeyZoneWindow {
    let values: [Double]
    let ranks: [Int]
    let games: Int
}

private struct HockeyZoneBox: Decodable {
    let win: HockeyZoneWindow?
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        let v = c.nums("v").map { $0 ?? 0 }
        let r = c.nums("r").map { Int($0 ?? 0) }
        win = v.count == 9 && r.count == 9 ? HockeyZoneWindow(values: v, ranks: r, games: Int(c.num("n") ?? 0)) : nil
    }
}

/// What a club allows per game, and where that ranks: [perGame, rank].
struct HockeyAllowed {
    let value: Double
    let rank: Int
}

struct HockeyRecentSkater {
    let name: String
    let group: String
    let opp: String
    let date: String
    let goals: Double
    let assists: Double
    let sog: Double
    let blocks: Double
    let hits: Double
}

struct HockeyClub: Decodable {
    let code: String
    let name: String
    let conference: String
    let confRank: Int?
    let past: [HockeyPastGame]
    let dates: [String]
    let upcoming: [String]
    let pp: HockeySpecial?
    let pk: HockeySpecial?
    let zones: [String: HockeyZoneWindow]
    /// the goals it allows per game by zone, shaped like `zones`; empty when the table has none
    let goalZones: [String: HockeyZoneWindow]
    /// venue (all, home, away) -> group (ALL, D, F, C, W) -> stat -> value and rank
    let allowed: [String: [String: [String: HockeyAllowed]]]
    let recent: [HockeyRecentSkater]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        code = c.str("t") ?? ""
        name = c.str("n") ?? ""
        conference = c.str("conf") ?? ""
        confRank = c.num("confRank").map { Int($0) }
        let pastRows: [HRow] = c.arr("past")
        past = pastRows.compactMap { r in
            guard !r.s(0).isEmpty, !r.s(1).isEmpty else { return nil }
            return HockeyPastGame(date: r.s(0), opp: r.s(1), home: r.n(2) != 0, goalsFor: Int(r.n(3)), goalsAgainst: Int(r.n(4)), kind: r.s(5),
                                   id: r.s(6).isEmpty ? nil : r.s(6))
        }
        dates = c.arr("dates")
        let up: [HRow] = c.arr("up")
        upcoming = up.map { $0.s(0) }.filter { !$0.isEmpty }
        pp = c.obj("pp")
        pk = c.obj("pk")
        let zoneBoxes: [String: HockeyZoneBox] = c.obj("z") ?? [:]
        zones = zoneBoxes.compactMapValues { $0.win }
        let goalBoxes: [String: HockeyZoneBox] = c.obj("zg") ?? [:]
        goalZones = goalBoxes.compactMapValues { $0.win }
        var alw: [String: [String: [String: HockeyAllowed]]] = [:]
        if let box = try? c.nestedContainer(keyedBy: AnyKey.self, forKey: AnyKey("alw")) {
            for venue in box.allKeys {
                guard let groups = try? box.nestedContainer(keyedBy: AnyKey.self, forKey: venue) else { continue }
                var byGroup: [String: [String: HockeyAllowed]] = [:]
                for group in groups.allKeys {
                    guard let stats = try? groups.nestedContainer(keyedBy: AnyKey.self, forKey: group) else { continue }
                    var byStat: [String: HockeyAllowed] = [:]
                    for stat in stats.allKeys {
                        let pair = stats.nums(stat.stringValue)
                        if pair.count >= 2, let v = pair[0], let r = pair[1] { byStat[stat.stringValue] = HockeyAllowed(value: v, rank: Int(r)) }
                    }
                    byGroup[group.stringValue] = byStat
                }
                alw[venue.stringValue] = byGroup
            }
        }
        allowed = alw
        let rec: [HRow] = c.arr("rec3")
        recent = rec.compactMap { r in
            guard !r.s(0).isEmpty else { return nil }
            return HockeyRecentSkater(name: r.s(0), group: r.s(1), opp: r.s(2), date: r.s(3), goals: r.n(4), assists: r.n(5),
                                      sog: r.n(6), blocks: r.n(7), hits: r.n(8))
        }
    }
}

struct HockeyZonesResponse: Decodable {
    let skater: HockeySkater?
    let club: HockeyClub?
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        skater = c.obj("pz")
        club = c.obj("tdz")
    }
}

// MARK: - What the cards need

enum HockeyWindow: String, CaseIterable, Hashable {
    case szn = "SZN", l5 = "L5", l10 = "L10", l20 = "L20", h2h = "H2H"

    /// the key of the club's zone table
    var key: String {
        switch self {
        case .szn: return "szn"
        case .l5: return "l5"
        case .l10: return "l10"
        case .l20: return "l20"
        case .h2h: return "two"
        }
    }
}

/// The stats the matchup page talks about.
enum HockeyStat: String, CaseIterable {
    case sog, p, a, g, blk, hit

    var title: String {
        switch self {
        case .sog: return "Shots on Goal"
        case .p: return "Points"
        case .a: return "Assists"
        case .g: return "Goals"
        case .blk: return "Blocked Shots"
        case .hit: return "Hits"
        }
    }

    var short: String {
        switch self {
        case .sog: return "SOG"
        case .p: return "Pts"
        case .a: return "Ast"
        case .g: return "Goals"
        case .blk: return "Blk"
        case .hit: return "Hits"
        }
    }

    var column: String {
        switch self {
        case .sog: return "SOG"
        case .g: return "GOAL"
        case .p: return "PTS"
        case .a: return "AST"
        case .blk: return "BLK"
        case .hit: return "HIT"
        }
    }

    static func of(prop stat: String) -> HockeyStat? {
        switch stat {
        case "shots_onGoal": return .sog
        case "points", "goals+assists": return .p
        case "assists": return .a
        case "goals": return .g
        // hits and blocked shots: the club tables have what each club allows of both (face-off wins are in no table)
        case "hits": return .hit
        case "blocks": return .blk
        default: return nil
        }
    }

    func value(_ g: HockeyGame) -> Double {
        switch self {
        case .sog: return g.sog
        case .p: return g.goals + g.assists
        case .a: return g.assists
        case .g: return g.goals
        case .blk: return g.blocks
        case .hit: return g.hits
        }
    }

    func value(_ r: HockeyRecentSkater) -> Double {
        switch self {
        case .sog: return r.sog
        case .p: return r.goals + r.assists
        case .a: return r.assists
        case .g: return r.goals
        case .blk: return r.blocks
        case .hit: return r.hits
        }
    }
}

/// Everything the three hockey cards share for one skater in one game.
struct HockeyContext {
    let skater: HockeySkater
    let club: HockeyClub?
    let league: HockeyLeague
    /// abbreviations as the league table has them
    let own: String
    let opp: String

    var group: String { Hockey.group(of: skater.pos) }
    var oppName: String { club?.name.isEmpty == false ? club!.name : (league.teams[opp]?.name ?? opp) }
    var ownName: String { league.teams[own]?.name ?? own }

    // shot chart and scoring chart

    /// the zone rows of the games in a window: shot attempts, or goals
    private func zoneRows(_ w: HockeyWindow, goals: Bool) -> [[Double]] {
        let g = skater.games
        func pick(_ x: HockeyGame) -> [Double] { goals ? x.goalZones : x.zones }
        func pickPrior(_ x: HockeyPriorGame) -> [Double] { goals ? x.goalZones : x.zones }
        let rows: [[Double]]
        switch w {
        case .szn: rows = g.map(pick)
        case .l5: rows = g.prefix(5).map(pick)
        case .l10: rows = g.prefix(10).map(pick)
        case .l20: rows = g.prefix(20).map(pick)
        case .h2h:
            let names = Set([Hockey.fold(opp)] + (league.teams[opp]?.keys ?? []))
            rows = g.filter { names.contains(Hockey.fold($0.opp)) }.map(pick)
                + skater.prior.filter { names.contains(Hockey.fold($0.opp)) }.map(pickPrior)
        }
        // a game row with no goal zones counts as no goals
        return rows.map { $0.count == 9 ? $0 : [Double](repeating: 0, count: 9) }
    }

    /// The Scoring Chart is offered when the skater's rows and the club's table both carry goals by zone.
    var hasGoalChart: Bool {
        guard let club, !club.goalZones.isEmpty else { return false }
        return skater.games.contains { $0.goalZones.count == 9 } || skater.prior.contains { $0.goalZones.count == 9 }
    }

    func zoneTotals(_ w: HockeyWindow, goals: Bool = false) -> [Double] {
        var t = [Double](repeating: 0, count: 9)
        for z in zoneRows(w, goals: goals) { for i in 0..<9 { t[i] += z[i] } }
        return t
    }

    func attempts(_ w: HockeyWindow, goals: Bool = false) -> Double { zoneTotals(w, goals: goals).reduce(0, +) }

    func share(_ w: HockeyWindow, _ i: Int, goals: Bool = false) -> Double? {
        let t = zoneTotals(w, goals: goals), all = t.reduce(0, +)
        return all > 0 ? t[i] / all : nil
    }

    /// the share as the Player view shows it: a whole percent
    func sharePercent(_ w: HockeyWindow, _ i: Int, goals: Bool = false) -> Int? {
        share(w, i, goals: goals).map { Int(($0 * 100).rounded()) }
    }

    func rank(_ w: HockeyWindow, _ i: Int, goals: Bool = false) -> Int? {
        (goals ? club?.goalZones : club?.zones)?[w.key]?.ranks[i]
    }

    /// 0.4 x how weak the defense is in the zone, plus 1.2 x the shown whole-percent share (at most 0.6 of it).
    func edge(_ w: HockeyWindow, _ i: Int, goals: Bool = false) -> Double? {
        guard let p = sharePercent(w, i, goals: goals), let r = rank(w, i, goals: goals) else { return nil }
        let e = 0.4 * Double(r - 1) / 31 + min(0.6, 1.2 * Double(p) / 100)
        return (e * 1_000_000).rounded() / 1_000_000   // no float dust on the .400 and .600 lines
    }

    /// points per game and minutes per game over the last ten games
    var lastTen: (pts: Double, toi: Double)? {
        let g = Array(skater.games.prefix(10))
        guard !g.isEmpty else { return nil }
        let n = Double(g.count)
        return (g.reduce(0) { $0 + $1.goals + $1.assists } / n, g.reduce(0) { $0 + $1.toi } / n / 60)
    }

    var ptsAllowed: Double? { club?.allowed["all"]?["ALL"]?["p"]?.value }

    // shot outcomes

    var outcomes: (games: Int, onGoal: Double, blocked: Double, missed: Double) {
        (skater.games.count, skater.games.reduce(0) { $0 + $1.onGoal }, skater.games.reduce(0) { $0 + $1.blocked }, skater.games.reduce(0) { $0 + $1.missed })
    }

    var positionAverage: HockeyShotMix? { league.pos[group] ?? league.pos["F"] }

    // matchup

    /// The day of the game being viewed (US Central, like every time in the app); the club's next
    /// game when the prop has no time.
    func gameDay(_ prop: Prop) -> String? {
        guard let t = prop.gameTime else { return club?.upcoming.first { Hockey.dayNumber($0) != nil } }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = Fmt.central
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: t)
    }

    /// days of rest and games over the last 8 days for the opponent, with the battery bars
    func health(_ prop: Prop) -> (rest: Int, games: Int, bars: Int)? {
        guard let club, !club.dates.isEmpty, let day = gameDay(prop), let today = Hockey.dayNumber(day) else { return nil }
        // a game the club still had on its schedule before that day counts as played: the table is a day old by the evening
        let nums = (club.dates + club.upcoming).compactMap { Hockey.dayNumber($0) }
        guard let newest = nums.filter({ $0 < today }).max() else { return nil }
        let rest = max(today - newest - 1, 0)
        let games = nums.filter { $0 < today && $0 >= today - 8 }.count
        var bars = 4
        if games >= 3 { bars -= 1 }
        if games >= 4 { bars -= 1 }
        if rest == 0 { bars -= 1 }
        return (rest, games, max(bars, 1))
    }

    /// 1 = the most chances per game (power plays drawn)
    func drawnRank(_ code: String) -> Int? {
        guard let mine = league.pp[code]?.perGame else { return nil }
        return 1 + league.pp.values.compactMap(\.perGame).filter { $0 > mine }.count
    }

    /// 1 = the fewest times short-handed per game
    func takenRank(_ code: String) -> Int? {
        guard let mine = league.pk[code]?.perGame else { return nil }
        return 1 + league.pk.values.compactMap(\.perGame).filter { $0 < mine }.count
    }

    // loading

    static func build(prop p: Prop, league: HockeyLeague) async -> HockeyContext? {
        let names = p.game.components(separatedBy: " @ ").map { $0.trimmingCharacters(in: .whitespaces) }
        guard names.count == 2, let a = league.code(matching: names[0]), let b = league.code(matching: names[1]), a != b else { return nil }
        var own: String?
        if let t = league.code(matching: p.team), t == a || t == b { own = t }
        var first: HockeyZonesResponse?
        if own == nil {
            first = try? await API.shared.hockeyZones(player: p.player, opp: "nhl")
            if let t = first?.skater?.team, let c = league.code(matching: t), c == a || c == b { own = c }
        }
        guard let own else { return nil }
        let opp = own == a ? b : a
        guard let r = try? await API.shared.hockeyZones(player: p.player, opp: "nhl " + opp), let skater = r.skater else { return nil }
        return HockeyContext(skater: skater, club: r.club, league: league, own: own, opp: opp)
    }
}
