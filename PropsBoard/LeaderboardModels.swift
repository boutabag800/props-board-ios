import Foundation

// MARK: - Leaderboard: shapes and wording
// The server scores every starred prop on one simulated bankroll (1 unit a pick). These are the
// answers of /api/lb, /api/lb/me, /api/lb/profile and /api/search, read leniently like the rest.

enum LB {
    /// Units with a sign and up to two decimals, no trailing zeros: "+1.5", "-2", "0".
    static func units(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "–" }
        let r = (v * 100).rounded() / 100
        if r == 0 { return "0" }
        return (r > 0 ? "+" : "-") + Fmt.num(abs(r))
    }

    /// A signed whole percent: "+12%", "-5%", "0%". "–" when nothing was risked.
    static func roi(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "–" }
        let r = Int(v.rounded())
        return r > 0 ? "+\(r)%" : "\(r)%"
    }

    /// 1 unit, 2 units.
    static func unitCount(_ v: Double) -> String { "\(Fmt.num(v)) \(abs(v) == 1 ? "unit" : "units")" }

    static func plural(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    private static let parser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    private static let shower: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "MMM d"
        return f
    }()

    /// "2026-12-29" -> "Dec 29". The server's days are Central calendar days, so no time zone shifts them.
    static func shortDate(_ day: String?) -> String {
        guard let day, let d = parser.date(from: String(day.prefix(10))) else { return day ?? "" }
        return shower.string(from: d)
    }

    /// "Anthony Edwards · Points" style leg text: "Over 24.5 Points".
    static func legText(side: String, line: Double?, stat: String) -> String {
        let s = side == "under" ? "Under" : "Over"
        return "\(s) \(Fmt.num(line)) \(Fmt.prettyStat(stat))"
    }

    /// The server's error codes as sentences.
    @MainActor static func sentence(_ error: Error, kind: String = "") -> String {
        guard case APIError.http(_, let code?) = error else {
            return (error as? LocalizedError)?.errorDescription ?? "Something went wrong. Try again."
        }
        switch code {
        case "late": return "Locks close an hour before the game."
        case "used": return kind == "w" ? "Your lock for that week is already playing." : "Your lock for that day is already playing."
        case "slip": return "Lock the slip, not one leg."
        case "uncounted": return "That pick is not on the leaderboard."
        case "count": return "A slip takes 2 to 6 picks."
        case "started": return "That game has already started."
        case "inslip": return "One of those picks is already in a slip."
        case "locked": return "Take the lock off first."
        case "price": return "Type a price like 35 for 35¢, or +150."
        case "closed": return "Guesses are closed for this game."
        case "guess": return "Enter a whole number from 0 to 999."
        default: return AdminModel.sentence(error)
        }
    }

    /// Follow: the sentence for a refused or failed request (round 14, contract section 10).
    static func followSentence(_ error: Error) -> String {
        if case APIError.http(_, let code?) = error, code == "full" { return "You are following 500 people, which is the most." }
        return "That did not work. Try again."
    }

    /// Copy: the sentence for a refused or failed request. `slip` is true when a slip was being copied.
    static func copySentence(_ error: Error, slip: Bool) -> String {
        guard case APIError.http(_, let code?) = error else { return "That did not work. Try again." }
        switch code {
        case "started": return "Too late to copy: the game has started."
        case "unlisted": return "This line is no longer on the board."
        case "have": return slip ? "One of these picks is already in your picks in a way that cannot join a slip."
                                 : "You already have this pick in My Picks."
        case "full": return "Your record is full (1,000 picks)."
        default: return "That did not work. Try again."
        }
    }

    /// After these answers the card is asked for again, so a button that should go does.
    static func copyRefreshes(_ error: Error) -> Bool {
        if case APIError.http(_, let code?) = error { return ["started", "unlisted", "have"].contains(code) }
        return false
    }

    /// The sentence for a refused un-star or re-star.
    static let lockedIn = "This pick is locked in. Its game has started."

    static func isLockedIn(_ error: Error) -> Bool {
        if case APIError.http(409, let code?) = error { return code == "locked" }
        return false
    }

    static func notCountedNote(_ why: String?) -> String {
        why == "late" ? "Not on the leaderboard: the game had already started."
                      : "Not on the leaderboard: this line was not on the board."
    }
}

// MARK: - A pick's leaderboard fields

struct PickMeta: Equatable {
    /// nil on a server that does not send it (no leaderboard)
    var counted: Bool?
    var price: String?
    var typed = false
    var pay: Double?
    /// "d", "w" or nil
    var lk: String?
    var slip: String?

    init() {}

    init(_ c: KeyedDecodingContainer<AnyKey>) {
        if (try? c.decode(Bool.self, forKey: AnyKey("counted"))) != nil || c.num("counted") != nil { counted = c.flag("counted") }
        price = c.str("price").flatMap { $0.isEmpty ? nil : $0 }
        typed = c.flag("typed")
        pay = c.num("pay")
        lk = c.str("lk").flatMap { $0.isEmpty ? nil : $0 }
        slip = c.str("slip").flatMap { $0.isEmpty ? nil : $0 }
    }

    var lockName: String? {
        switch lk {
        case "d": return "Lock Of The Day"
        case "w": return "Lock Of The Week"
        default: return nil
        }
    }
}

/// What starring answers: whether the pick is on the leaderboard, and the price kept for it.
struct StarAnswer: Decodable {
    let counted: Bool?
    let why: String?
    let price: String?
    let typed: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        counted = (try? c.decode(Bool.self, forKey: AnyKey("counted")))
        why = c.str("why")
        price = c.str("price")
        typed = c.flag("typed")
    }
}

// MARK: - Boards

struct LBRow: Decodable, Identifiable, Hashable {
    let rank: Int
    let u: String
    let name: String
    let avatar: URL?
    let me: Bool
    let net: Double
    let roi: Double?
    let risked: Double
    let w: Int
    let l: Int
    let v: Int
    let pending: Int
    let best: Double
    let ups: Int
    /// hit, miss, pending, void or nil
    let lock: String?
    let guess: Double?
    var id: String { u }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        rank = Int(c.num("rank") ?? 0)
        u = c.str("u") ?? ""
        name = c.str("name") ?? "Player"
        avatar = Safe.webURL(c.str("avatar"))
        me = c.flag("me")
        net = c.num("net") ?? 0
        roi = c.num("roi")
        risked = c.num("risked") ?? 0
        w = Int(c.num("w") ?? 0)
        l = Int(c.num("l") ?? 0)
        v = Int(c.num("v") ?? 0)
        pending = Int(c.num("pending") ?? 0)
        best = c.num("best") ?? 0
        ups = Int(c.num("ups") ?? 0)
        lock = c.str("lock").flatMap { $0.isEmpty ? nil : $0 }
        guess = c.num("guess")
    }

    var record: String { "\(w)-\(l)-\(v)" }
}

struct LBFinale: Decodable, Equatable {
    let game: String
    let gameTime: Date?
    let sport: String
    let open: Bool
    let mine: Int?
    let total: Int?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        game = c.str("game") ?? ""
        gameTime = Fmt.parseISO(c.str("game_time"))
        sport = c.str("sport") ?? ""
        open = c.flag("open")
        mine = c.num("mine").map { Int($0) }
        total = c.num("total").map { Int($0) }
    }
}

struct LBBoard: Decodable {
    let board: String
    let title: String
    let start: String?
    let end: String?
    let prev: String?
    let next: String?
    let live: Bool
    let rows: [LBRow]
    let finale: LBFinale?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        board = c.str("board") ?? ""
        title = c.str("title") ?? ""
        start = c.str("start")
        end = c.str("end")
        prev = c.str("prev").flatMap { $0.isEmpty ? nil : $0 }
        next = c.str("next").flatMap { $0.isEmpty ? nil : $0 }
        live = c.flag("live")
        rows = c.arr("rows")
        finale = c.obj("finale")
    }

    /// "Dec 29 - Jan 4" under a title that is not already the range.
    var rangeText: String? {
        guard board == "week", title == "This Week", let s = start, let e = end else { return nil }
        return "\(LB.shortDate(s)) - \(LB.shortDate(e))"
    }
}

// MARK: - A person's card

struct LBStats: Decodable, Equatable {
    var net = 0.0
    var roi: Double?
    var risked = 0.0
    var w = 0, l = 0, v = 0, pending = 0
    var best = 0.0
    var ups = 0

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        net = c.num("net") ?? 0
        roi = c.num("roi")
        risked = c.num("risked") ?? 0
        w = Int(c.num("w") ?? 0)
        l = Int(c.num("l") ?? 0)
        v = Int(c.num("v") ?? 0)
        pending = Int(c.num("pending") ?? 0)
        best = c.num("best") ?? 0
        ups = Int(c.num("ups") ?? 0)
    }
}

struct LBPoint: Decodable, Hashable {
    let day: String
    let value: Double

    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        day = try c.decode(String.self)
        value = (try? c.decode(Num.self))?.value ?? 0
    }
}

struct LBSport: Decodable, Identifiable, Hashable {
    let sport: String
    let net: Double
    let w: Int
    let l: Int
    var id: String { sport }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        sport = c.str("sport") ?? ""
        net = c.num("net") ?? 0
        w = Int(c.num("w") ?? 0)
        l = Int(c.num("l") ?? 0)
    }
}

struct LBMilestone: Decodable, Identifiable, Hashable {
    let key: String
    let emoji: String
    let name: String
    let what: String
    let value: Double
    let tiers: [Double]
    let tier: Int
    let next: Double?
    var id: String { key }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        key = c.str("key") ?? UUID().uuidString
        emoji = c.str("emoji") ?? ""
        name = c.str("name") ?? ""
        what = c.str("what") ?? ""
        value = c.num("value") ?? 0
        tiers = c.nums("tiers").compactMap { $0 }
        tier = Int(c.num("tier") ?? 0)
        next = c.num("next")
    }

    /// How full the bar is: 1 when every tier is reached.
    var progress: Double {
        guard let n = next, n > 0 else { return 1 }
        return min(max(value / n, 0), 1)
    }
}

struct LBLeg: Decodable, Hashable {
    let game: String
    let player: String
    let stat: String
    let line: Double?
    let gameTime: String
    let side: String
    let sport: String
    /// hit, miss, push, dnp, pending
    let result: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        game = c.str("game") ?? ""
        player = c.str("player") ?? ""
        stat = c.str("stat") ?? ""
        line = c.num("line")
        gameTime = c.str("game_time") ?? ""
        side = c.str("side") ?? "over"
        sport = c.str("sport") ?? ""
        result = c.str("result") ?? "pending"
    }

    var text: String { "\(Fmt.playerName(player)) · \(LB.legText(side: side, line: line, stat: stat))" }
}

struct LBEntry: Decodable, Identifiable, Hashable {
    let id = UUID()
    /// pick or slip
    let kind: String
    let day: String
    /// pending, hit, miss, void
    let state: String
    let units: Double?
    let lk: String?
    let price: String?
    let typed: Bool
    let legs: [LBLeg]
    /// Top Wins only: the multiple a slip actually paid (nil for a pick, and for every entry under Recent)
    let paid: Double?
    /// Round 14: what to send to copy this entry (a pending entry on someone else's card), nil when it cannot be copied
    let copy: LBCopyRef?
    /// the viewer already holds it (only meaningful while `copy` is set); the card marks it "In My Picks"
    var have: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        kind = c.str("kind") ?? "pick"
        day = c.str("day") ?? ""
        state = c.str("state") ?? "pending"
        units = c.num("units")
        lk = c.str("lk").flatMap { $0.isEmpty ? nil : $0 }
        price = c.str("price").flatMap { $0.isEmpty ? nil : $0 }
        typed = c.flag("typed")
        legs = c.arr("legs")
        paid = c.num("paid")
        copy = c.obj("copy")
        have = copy != nil && c.flag("have")
    }

    static func == (a: LBEntry, b: LBEntry) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

/// What copies an entry: one pick (its prop, as the server named it) or a slip (its id).
struct LBCopyRef: Decodable, Hashable {
    struct Pick: Hashable {
        let game: String
        let player: String
        let stat: String
        let line: Double?
        let gameTime: String
    }
    let pick: Pick?
    let slip: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        if let k = try? c.nestedContainer(keyedBy: AnyKey.self, forKey: AnyKey("pick")) {
            let player = k.str("player") ?? "", stat = k.str("stat") ?? ""
            guard !player.isEmpty, !stat.isEmpty else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no pick")) }
            pick = Pick(game: k.str("game") ?? "", player: player, stat: stat, line: k.num("line"), gameTime: k.str("game_time") ?? "")
            slip = nil
        } else if let id = c.str("slip"), !id.isEmpty {
            pick = nil
            slip = id
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no copy"))
        }
    }

    /// the body of POST /api/lb/copy, besides the owner
    var body: [String: Any] {
        if let slip { return ["slip": slip] }
        guard let p = pick else { return [:] }
        return ["pick": ["game": p.game, "player": p.player, "stat": p.stat, "line": p.line.map { $0 as Any } ?? NSNull(), "game_time": p.gameTime] as [String: Any]]
    }
}

/// Round 14: the three counters on a person's card, and whether the viewer follows them.
struct LBSocial: Decodable, Equatable {
    var followers: Int
    var following: Int
    var copies: Int
    var follows: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        followers = max(Int(c.num("followers") ?? 0), 0)
        following = max(Int(c.num("following") ?? 0), 0)
        copies = max(Int(c.num("copies") ?? 0), 0)
        follows = c.flag("follows")
    }
}

/// One row of a followers or following list.
struct LBFollowPerson: Decodable, Identifiable, Hashable {
    let u: String
    let name: String
    let avatar: URL?
    let me: Bool
    var follows: Bool
    var id: String { u }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        u = c.str("u") ?? ""
        name = c.str("name") ?? "Player"
        avatar = Safe.webURL(c.str("avatar"))
        me = c.flag("me")
        follows = c.flag("follows")
    }

    var person: LBPerson { LBPerson(id: u, name: name, avatar: avatar) }
}

struct LBFollowList: Decodable {
    let people: [LBFollowPerson]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        people = (c.arr("people") as [LBFollowPerson]).filter { !$0.u.isEmpty }
    }
}

/// What following answers: whether the asker now follows that person, and that person's new number of followers.
struct LBFollowAnswer: Decodable {
    let follows: Bool
    let followers: Int

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        follows = c.flag("follows")
        followers = max(Int(c.num("followers") ?? 0), 0)
    }
}

/// What copying answers: the owner's new number of copies.
struct LBCopyAnswer: Decodable {
    let copies: Int?
    let added: Int

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        copies = c.num("copies").map { max(Int($0), 0) }
        added = Int(c.num("added") ?? 0)
    }
}

/// Which list a pushed screen shows: who follows a person, or whom they follow.
struct LBFollowRoute: Hashable {
    let person: LBPerson
    /// "followers" or "following"
    let kind: String
}

/// A player in Top Winning Players (`count` is his wins) or Most Picked Players (`count` is his picks).
struct LBTopPlayer: Decodable, Identifiable, Hashable {
    let player: String
    let sport: String
    /// can be empty
    let team: String
    let count: Int
    var id: String { sport + "|" + player }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        player = c.str("player") ?? ""
        sport = c.str("sport") ?? ""
        team = c.str("team") ?? ""
        count = Int(c.num("wins") ?? c.num("picks") ?? 0)
    }
}

/// A league in Top Winning Leagues.
struct LBTopLeague: Decodable, Identifiable, Hashable {
    let sport: String
    let wins: Int
    var id: String { sport }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        sport = c.str("sport") ?? ""
        wins = Int(c.num("wins") ?? 0)
    }
}

/// A team in Most Picked Teams. The same letters in two sports are two teams.
struct LBTopTeam: Decodable, Identifiable, Hashable {
    let team: String
    let sport: String
    let picks: Int
    var id: String { sport + "|" + team }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        team = c.str("team") ?? ""
        sport = c.str("sport") ?? ""
        picks = Int(c.num("picks") ?? 0)
    }
}

/// Round 13: what the top of a person's card shows beyond `all`. All time, three at most in each list.
struct LBTop: Decodable {
    /// every win added up, losses not taken off
    let won: Double
    let wins: [LBEntry]
    let players: [LBTopPlayer]
    let picked: [LBTopPlayer]
    let leagues: [LBTopLeague]
    let teams: [LBTopTeam]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        won = c.num("won") ?? 0
        wins = c.arr("wins")
        players = c.arr("players")
        picked = c.arr("picked")
        leagues = c.arr("leagues")
        teams = c.arr("teams")
    }
}

struct LBProfile: Decodable {
    let u: String
    let name: String
    let handle: String?
    let avatar: URL?
    let me: Bool
    let all: LBStats
    let week: LBStats
    let day: LBStats
    let streakNow: Int
    let streakBest: Int
    let series: [LBPoint]
    let sports: [LBSport]
    let milestones: [LBMilestone]
    var recent: [LBEntry]
    /// nil from a server that does not send it (before round 14): then neither the Follow button nor the counters show
    var social: LBSocial?
    /// nil from a server that does not send it: the card is then drawn as it was
    let top: LBTop?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        u = c.str("u") ?? ""
        name = c.str("name") ?? "Player"
        handle = c.str("handle").flatMap { $0.isEmpty ? nil : $0 }
        avatar = Safe.webURL(c.str("avatar"))
        me = c.flag("me")
        all = c.obj("all") ?? LBStats()
        week = c.obj("week") ?? LBStats()
        day = c.obj("day") ?? LBStats()
        let streak = try? c.nestedContainer(keyedBy: AnyKey.self, forKey: AnyKey("streak"))
        streakNow = Int(streak?.num("now") ?? 0)
        streakBest = Int(streak?.num("best") ?? 0)
        series = c.arr("series")
        sports = c.arr("sports")
        milestones = c.arr("milestones")
        recent = c.arr("recent")
        social = c.obj("social")
        top = c.obj("top")
    }
}

/// Who a tapped row opens.
struct LBPerson: Hashable, Identifiable {
    let id: String
    let name: String
    let avatar: URL?
}

// MARK: - My Picks: slips and locks

struct LBSlip: Decodable, Identifiable, Hashable {
    let id: String
    let legs: [LBLeg]
    let mult: Double
    let lk: String?
    let start: Date?
    let day: String
    /// pending, hit, miss, void
    let state: String
    let units: Double?
    let canBreak: Bool
    let canLock: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = c.str("id") ?? UUID().uuidString
        legs = c.arr("legs")
        mult = c.num("mult") ?? 0
        lk = c.str("lk").flatMap { $0.isEmpty ? nil : $0 }
        start = Fmt.parseISO(c.str("start"))
        day = c.str("day") ?? ""
        state = c.str("state") ?? "pending"
        units = c.num("units")
        canBreak = c.flag("canBreak")
        canLock = c.flag("canLock")
    }

    var lockName: String? { lk == "d" ? "Lock Of The Day" : lk == "w" ? "Lock Of The Week" : nil }

    /// "Pending", "Won +19", "Lost -1", "Void"
    var stateText: String {
        switch state {
        case "hit": return "Won \(LB.units(units))"
        case "miss": return "Lost \(LB.units(units))"
        case "void": return "Void"
        default: return "Pending"
        }
    }
}

struct LBMe: Decodable {
    var day = ""
    var week = ""
    var mults: [String: Double] = [:]
    var slips: [LBSlip] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        day = c.str("day") ?? ""
        week = c.str("week") ?? ""
        let raw: [String: Num] = c.obj("mults") ?? [:]
        mults = raw.compactMapValues(\.value)
        slips = c.arr("slips")
    }

    func mult(for count: Int) -> Double? { mults[String(count)] }
}

// MARK: - Search across every sport

struct SearchPlayer: Decodable, Identifiable, Hashable {
    let player: String
    let team: String
    let props: Int
    var sport = ""
    var id: String { sport + "|" + player + "|" + team }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        player = c.str("player") ?? ""
        team = c.str("team") ?? ""
        props = Int(c.num("props") ?? 0)
    }
}

struct SearchSport: Decodable, Identifiable, Hashable {
    let sport: String
    let n: Int
    var players: [SearchPlayer]
    var id: String { sport }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        let name = c.str("sport") ?? ""
        sport = name
        n = Int(c.num("n") ?? 0)
        let list: [SearchPlayer] = c.arr("players")
        players = list.map { var p = $0; p.sport = name; return p }
    }
}

struct SearchGame: Decodable, Identifiable, Hashable {
    let sport: String
    let game: String
    let gameTime: Date?
    let props: Int
    var id: String { sport + "|" + game + "|" + (gameTime.map { String($0.timeIntervalSince1970) } ?? "") }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        sport = c.str("sport") ?? ""
        game = c.str("game") ?? ""
        gameTime = Fmt.parseISO(c.str("game_time"))
        props = Int(c.num("props") ?? 0)
    }
}

struct SearchResponse: Decodable {
    let q: String
    let total: Int
    let sports: [SearchSport]
    let games: [SearchGame]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        q = c.str("q") ?? ""
        total = Int(c.num("total") ?? 0)
        sports = c.arr("sports")
        games = c.arr("games")
    }
}

/// `GET /api/admin/lb`
struct SlipPayouts: Decodable {
    var mults: [String: Double] = [:]
    init() {}
    init(from decoder: Decoder) throws {
        let raw: [String: Num] = (try? decoder.container(keyedBy: AnyKey.self))?.obj("mults") ?? [:]
        mults = raw.compactMapValues(\.value)
    }
}
