import Foundation

// MARK: - /api/movers
// The server-made half of Market Movers (props-board-site/tests/movers_contract.md, section 2). Every list is read
// leniently: a missing or odd list is an empty list, a row that cannot be read is skipped.

/// One row of Over Performers, Under Performers, Hot Streaks, Cold Streaks or the Heater Alert.
struct MoverRow: Identifiable, Hashable, Decodable {
    let player: String
    let team: String
    let stat: String
    let line: Double?
    let side: Side
    let game: String
    let gameTime: Date?
    /// the average over the last 5 games (performers, heater) or over the run (streaks)
    let avg: Double?
    let pct: Double?
    /// games in a row (streaks) or games over the line (heater)
    let n: Int?
    /// of how many games (heater)
    let of: Int?
    let price: String
    let book: String

    var id: String { [player, stat, Fmt.num(line), side.rawValue].joined(separator: "|") }
    var name: String { Fmt.playerName(player) }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let player = c.str("player"), let stat = c.str("stat") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "row without a player or stat"))
        }
        self.player = player
        self.stat = stat
        team = c.str("team") ?? ""
        line = c.num("line")
        side = (c.str("side") ?? "over") == "under" ? .under : .over
        game = c.str("game") ?? ""
        gameTime = Fmt.parseISO(c.str("game_time"))
        avg = c.num("avg")
        pct = c.num("pct")
        n = c.num("n").map { Int($0.rounded()) }
        of = c.num("of").map { Int($0.rounded()) }
        price = c.str("price") ?? ""
        book = c.str("book") ?? ""
    }
}

/// One row of Increased Usage: minutes (basketball) or ice time (hockey).
struct UsageRow: Identifiable, Hashable, Decodable {
    let player: String
    let team: String
    let game: String
    let gameTime: Date?
    /// "toi" is hockey ice time in minutes with decimals; anything else (or nothing) is basketball minutes
    let isIceTime: Bool
    let from: Double
    let to: Double
    let jump: Double
    /// only on the card
    let stat: String?
    let line: Double?
    let avg3: Double?

    var id: String { player }
    var name: String { Fmt.playerName(player) }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let player = c.str("player"), let from = c.num("from"), let to = c.num("to") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "usage row without numbers"))
        }
        self.player = player
        self.from = from
        self.to = to
        jump = c.num("jump") ?? (to - from)
        team = c.str("team") ?? ""
        game = c.str("game") ?? ""
        gameTime = Fmt.parseISO(c.str("game_time"))
        isIceTime = c.str("unit") == "toi"
        stat = c.str("stat").flatMap { $0.isEmpty ? nil : $0 }
        line = c.num("line")
        avg3 = c.num("avg3")
    }
}

struct LineMove: Identifiable, Hashable, Decodable {
    let player: String
    let team: String
    let stat: String
    let game: String
    let book: String
    let from: Double
    let to: Double

    var id: String { player + "|" + stat }
    var name: String { Fmt.playerName(player) }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let player = c.str("player"), let stat = c.str("stat"), let from = c.num("from"), let to = c.num("to") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "line move without numbers"))
        }
        self.player = player
        self.stat = stat
        self.from = from
        self.to = to
        team = c.str("team") ?? ""
        game = c.str("game") ?? ""
        book = c.str("book") ?? ""
    }
}

struct OddsPoint: Hashable {
    let date: Date?
    let price: String
}

struct OddsMove: Identifiable, Hashable, Decodable {
    let player: String
    let team: String
    let stat: String
    let line: Double?
    let game: String
    let book: String
    let open: String
    let now: String
    let points: [OddsPoint]

    var id: String { player + "|" + stat }
    var name: String { Fmt.playerName(player) }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let player = c.str("player"), let stat = c.str("stat"), let open = c.str("open"), let now = c.str("now") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "odds move without prices"))
        }
        self.player = player
        self.stat = stat
        self.open = open
        self.now = now
        team = c.str("team") ?? ""
        line = c.num("line")
        game = c.str("game") ?? ""
        book = c.str("book") ?? ""
        let raw: [[String]] = (try? c.decode(Lossy<[String]>.self, forKey: AnyKey("points")))?.items ?? []
        points = raw.compactMap { $0.count >= 2 ? OddsPoint(date: Fmt.parseISO($0[0]), price: $0[1]) : nil }
    }
}

struct ResearchRow: Identifiable, Hashable, Decodable {
    let rank: Int
    /// places gained (positive) or lost (negative) on Trends; nil when it was not ranked before, or on a stat tab
    let move: Int?
    let player: String
    let team: String
    let stat: String
    let line: Double?
    let game: String

    var id: String { "\(rank)|\(player)|\(stat)" }
    var name: String { Fmt.playerName(player) }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let player = c.str("player"), let stat = c.str("stat") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "row without a player or stat"))
        }
        self.player = player
        self.stat = stat
        rank = Int((c.num("rank") ?? 0).rounded())
        move = c.num("move").map { Int($0.rounded()) }
        team = c.str("team") ?? ""
        line = c.num("line")
        game = c.str("game") ?? ""
    }
}

struct ResearchTab: Identifiable, Hashable, Decodable {
    let key: String
    let label: String
    let rows: [ResearchRow]
    var id: String { key }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let key = c.str("key") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "tab without a key"))
        }
        self.key = key
        label = c.str("label") ?? key
        rows = c.arr("rows")
    }
}

struct MoversAnswer: Decodable {
    var heater: MoverRow?
    var over: [MoverRow] = []
    var under: [MoverRow] = []
    var hot: [MoverRow] = []
    var cold: [MoverRow] = []
    var usageCard: UsageRow?
    var usageRows: [UsageRow] = []
    var lines: [LineMove] = []
    var odds: [OddsMove] = []
    var tabs: [ResearchTab] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        heater = c.obj("heater")
        over = c.arr("over")
        under = c.arr("under")
        hot = c.arr("hot")
        cold = c.arr("cold")
        if let u = try? c.nestedContainer(keyedBy: AnyKey.self, forKey: AnyKey("usage")) {
            usageCard = u.obj("card")
            usageRows = u.arr("rows")
        }
        lines = c.arr("lines")
        odds = c.arr("odds")
        if let r = try? c.nestedContainer(keyedBy: AnyKey.self, forKey: AnyKey("researched")) {
            tabs = r.arr("tabs")
        }
    }
}

extension API {
    func movers(sport: String) async throws -> MoversAnswer { try await get("api/movers", [("sport", sport)]) }
}
