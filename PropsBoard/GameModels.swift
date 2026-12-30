import Foundation

// MARK: - The game page: data
// A tap on a bar of the player card's game chart opens one game. The server's answer (GET /api/game)
// is read leniently, like everything else here: a missing or oddly typed value leaves a gap, never
// throws the page away.

/// One of the player's own games, for the strip across the top. Oldest first.
struct GameLogEntry: Hashable {
    let id: String
    let date: String
    /// "10/6"
    let label: String
    let away: String
    let home: String
    let awayScore: Int
    let homeScore: Int
    /// REG, OT or SO
    let end: String

    /// "10/06"
    var mmdd: String {
        let p = label.split(separator: "/").compactMap { Int($0) }
        guard p.count == 2 else { return label }
        return String(format: "%02d/%02d", p[0], p[1])
    }

    var finalText: String { end == "OT" || end == "SO" ? "Final/\(end)" : "Final" }
}

extension GameLogEntry: Decodable {
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        func s() -> String {
            if let v = try? c.decode(String.self) { return v }
            if let d = try? c.decode(Double.self) { return Fmt.num(d) }
            return ""
        }
        func n() -> Int {
            if let d = try? c.decode(Double.self) { return Int(d) }
            if let v = try? c.decode(String.self), let d = Double(v) { return Int(d) }
            return 0
        }
        id = s(); date = s(); label = s(); away = s(); home = s()
        awayScore = n(); homeScore = n()
        end = s()
    }
}

struct GamePlayerTable: Decodable {
    var id = ""
    var name = ""
    var team = ""
    var pos = ""
    var avg: [String: Double] = [:]
    var pace: [String: [Double]] = [:]
    var gp = 0
    var games: [GameLogEntry] = []

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = c.str("id") ?? ""
        name = c.str("n") ?? ""
        team = c.str("t") ?? ""
        pos = c.str("pos") ?? ""
        avg = Self.numbers(c, "avg")
        if let raw = try? c.decode([String: [Num]].self, forKey: AnyKey("pace")) {
            pace = raw.mapValues { $0.map { $0.value ?? 0 } }
        }
        gp = Int(c.num("gp") ?? 0)
        games = c.arr("g")
    }

    static func numbers(_ c: KeyedDecodingContainer<AnyKey>, _ key: String) -> [String: Double] {
        guard let raw = try? c.decode([String: Num].self, forKey: AnyKey(key)) else { return [:] }
        return raw.compactMapValues { $0.value }
    }
}

struct GameSide: Decodable, Hashable {
    var ab = ""
    var name = ""
    var score = 0

    init(ab: String, name: String, score: Int) {
        self.ab = ab
        self.name = name
        self.score = score
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        ab = c.str("ab") ?? ""
        name = c.str("n") ?? ""
        score = Int(c.num("s") ?? 0)
    }
}

/// One line of a box score: [player id, short name, full name, position, one string per column].
struct GameRow: Decodable, Hashable {
    let id: String
    let shortName: String
    let fullName: String
    let pos: String
    let cells: [String]

    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        func s() -> String {
            if let v = try? c.decode(String.self) { return v }
            if let d = try? c.decode(Double.self) { return Fmt.num(d) }
            _ = try? c.decode(Num.self)   // a null or something else: skip it, leave an empty cell
            return ""
        }
        id = s(); shortName = s(); fullName = s(); pos = s()
        var rest: [String] = []
        while !c.isAtEnd { rest.append(s()) }
        cells = rest
    }
}

struct GameTable: Decodable, Hashable {
    let title: String
    let cols: [String]
    let rows: [GameRow]
    let fold: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        title = c.str("t") ?? ""
        cols = (try? c.decode([String].self, forKey: AnyKey("cols"))) ?? []
        rows = c.arr("rows")
        fold = c.flag("fold")
    }
}

struct GameBoxSide: Decodable, Hashable {
    let side: String
    let tables: [GameTable]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        side = c.str("side") ?? ""
        tables = c.arr("tables")
    }
}

/// What one player did in this game.
struct GamePlayerLine: Decodable {
    var side = ""
    var pos = ""
    var st: [String: Double] = [:]
    /// flat pairs: [minute, running total after that minute]
    var ser: [String: [Double]] = [:]
    var head = ""
    var line = ""

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        side = c.str("side") ?? ""
        pos = c.str("pos") ?? ""
        st = GamePlayerTable.numbers(c, "st")
        if let raw = try? c.decode([String: [Num]].self, forKey: AnyKey("ser")) {
            ser = raw.mapValues { $0.map { $0.value ?? 0 } }
        }
        head = c.str("head") ?? ""
        line = c.str("line") ?? ""
    }
}

struct GameInfo: Decodable {
    var id = ""
    var sport = ""
    var date = ""
    var time: Date?
    var away = GameSide.empty
    var home = GameSide.empty
    var end = "REG"
    var mins = 0
    var per: [Int] = []
    var box: [GameBoxSide] = []
    var players: [String: GamePlayerLine] = [:]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = c.str("id") ?? ""
        sport = c.str("sport") ?? ""
        date = c.str("d") ?? ""
        time = Fmt.parseISO(c.str("t"))
        away = c.obj("a") ?? .empty
        home = c.obj("h") ?? .empty
        end = c.str("end") ?? "REG"
        mins = Int(c.num("mins") ?? 0)
        per = c.nums("per").compactMap { $0.map { Int($0) } }
        box = c.arr("box")
        players = (try? c.decode([String: GamePlayerLine].self, forKey: AnyKey("pl"))) ?? [:]
        if mins <= 0 { mins = per.reduce(0, +) }
    }
}

extension GameSide {
    static let empty = GameSide(ab: "", name: "", score: 0)
}

/// The whole answer. `game` is null when no game matches the bar that was tapped.
struct GameResponse: Decodable {
    var player: GamePlayerTable?
    var gid: String?
    var game: GameInfo?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        player = c.obj("player")
        gid = c.str("gid")
        game = c.obj("game")
    }
}

// MARK: - Stats

/// One stat the page can chart or tile.
struct GameStatDef {
    let key: String
    /// the heading of the stat section
    let title: String
    /// the label on the picker and on the tiles
    let label: String
    /// the board stats this one belongs to (for the line, and for opening on the prop's own stat)
    let board: [String]
    /// a sum of other stats, built here by adding series, values, averages and pace
    var parts: [String] = []
    /// minutes, shown with one decimal; never has a line
    var minutes = false

    func has(board stat: String) -> Bool {
        let n = GameStats.norm(stat)
        return board.contains { GameStats.norm($0) == n }
    }
}

enum GameStats {
    /// "points+assists" and "assists+points" are the same stat.
    static func norm(_ stat: String) -> String {
        stat.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }.sorted().joined(separator: "+")
    }

    private static func d(_ key: String, _ title: String, _ label: String, _ board: [String] = [], parts: [String] = [], minutes: Bool = false) -> GameStatDef {
        GameStatDef(key: key, title: board.first.map { Fmt.prettyStat($0) } ?? title, label: label, board: board, parts: parts, minutes: minutes)
    }

    private static let nhl: [GameStatDef] = [
        d("sog", "Shots On Goal", "SOG", ["shots_onGoal"]),
        d("p", "Points", "Points", ["points", "goals+assists"]),
        d("g", "Goals", "Goals", ["goals"]),
        d("a", "Assists", "Assists", ["assists"]),
        d("toi", "Time On Ice", "TOI", minutes: true),
        d("ppp", "Power Play Points", "PPP", ["powerPlayPoints"]),
        d("blk", "Blocked Shots", "Blocks", ["blockedShots", "blocks"]),
        d("sv", "Saves", "Saves", ["goalie_saves"]),
        d("ga", "Goals Against", "GA", ["goalie_goalsAgainst"]),
        d("sa", "Shots Against", "Shots Against", ["goalie_shotsAgainst"]),
    ]

    private static let nba: [GameStatDef] = [
        d("pts", "Points", "Points", ["points"]),
        d("reb", "Rebounds", "Reb", ["rebounds"]),
        d("ast", "Assists", "Ast", ["assists"]),
        d("tpm", "3-Pointers Made", "3PM", ["threePointersMade"]),
        d("stl", "Steals", "Stl", ["steals"]),
        d("blk", "Blocks", "Blk", ["blocks"]),
        d("to", "Turnovers", "TO", ["turnovers"]),
        d("pra", "Points + Rebounds + Assists", "PRA", ["points+rebounds+assists"], parts: ["pts", "reb", "ast"]),
        d("pr", "Points + Rebounds", "P+R", ["points+rebounds"], parts: ["pts", "reb"]),
        d("pa", "Points + Assists", "P+A", ["points+assists"], parts: ["pts", "ast"]),
        d("ra", "Rebounds + Assists", "R+A", ["rebounds+assists"], parts: ["reb", "ast"]),
        d("bs", "Blocks + Steals", "B+S", ["blocks+steals"], parts: ["blk", "stl"]),
    ]

    private static let nfl: [GameStatDef] = [
        d("pass_yds", "Passing Yards", "Pass Yds", ["passing_yards"]),
        d("pass_att", "Pass Attempts", "Att", ["passing_attempts"]),
        d("pass_cmp", "Completions", "Comp", ["passing_completions"]),
        d("pass_td", "Passing TDs", "Pass TD", ["passing_touchdowns"]),
        d("pass_int", "Interceptions", "INT", ["passing_interceptions"]),
        d("pass_lng", "Longest Completion", "Lng Comp", ["passing_longestCompletion"]),
        d("rush_yds", "Rushing Yards", "Rush Yds", ["rushing_yards"]),
        d("rush_att", "Carries", "Carries", ["rushing_attempts"]),
        d("rush_lng", "Longest Rush", "Lng Rush", ["rushing_longestRush"]),
        d("rec_yds", "Receiving Yards", "Rec Yds", ["receiving_yards"]),
        d("rec", "Receptions", "Rec", ["receiving_receptions"]),
        d("rec_lng", "Longest Reception", "Lng Rec", ["receiving_longestReception"]),
        d("td", "Touchdowns", "Any TD", ["touchdowns"]),
        d("pry", "Passing + Rushing Yards", "Pass+Rush Yds", ["passing+rushing_yards"], parts: ["pass_yds", "rush_yds"]),
        d("rry", "Rushing + Receiving Yards", "Rush+Rec Yds", ["rushing+receiving_yards"], parts: ["rush_yds", "rec_yds"]),
    ]

    static func defs(_ sport: String) -> [String: GameStatDef] {
        let list: [GameStatDef]
        switch sport {
        case "NHL": list = nhl
        case "NBA": list = nba
        case "NFL": list = nfl
        default: list = []
        }
        return Dictionary(list.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// Which stat the board's own stat name stands for.
    static func key(sport: String, board stat: String) -> String? {
        let all = defs(sport)
        // the first listed wins when two stats share a board name
        let order: [GameStatDef]
        switch sport {
        case "NHL": order = nhl
        case "NBA": order = nba
        case "NFL": order = nfl
        default: order = []
        }
        return order.first { all[$0.key] != nil && $0.has(board: stat) }?.key
    }

    private static func isQB(_ pos: String) -> Bool { pos == "QB" }
    private static func isRB(_ pos: String) -> Bool { pos == "RB" || pos == "FB" }

    /// The four (or two) stats of the picker, before the opened prop's stat is worked in.
    static func picker(sport: String, pos: String) -> [String] {
        switch sport {
        case "NHL": return pos == "G" ? ["sv", "ga"] : pos == "D" ? ["sog", "p", "g", "toi"] : ["p", "sog", "g", "toi"]
        case "NBA": return ["pts", "reb", "ast", "pra"]
        case "NFL":
            if isQB(pos) { return ["pass_yds", "pass_cmp", "pass_td", "rush_yds"] }
            if isRB(pos) { return ["rush_yds", "rush_att", "rec_yds", "rec"] }
            return ["rec_yds", "rec", "rec_lng", "td"]
        default: return []
        }
    }

    /// The tiles under the summary, in order. For basketball the last five are only listed
    /// when the board has a line for them today or one of them is the prop that was opened.
    static func tiles(sport: String, pos: String, hasLine: (String) -> Bool, opened: String?) -> [String] {
        switch sport {
        case "NHL": return pos == "G" ? ["sv", "ga", "sa", "toi"] : ["sog", "p", "g", "a", "toi", "ppp", "blk"]
        case "NBA":
            let extra = ["tpm", "stl", "blk", "bs", "to"].filter { hasLine($0) || $0 == opened }
            return ["pts", "reb", "ast", "pra", "pr", "pa", "ra"] + extra
        case "NFL":
            if isQB(pos) { return ["pass_yds", "pass_td", "pass_cmp", "pass_att", "pass_int", "rush_yds"] }
            if isRB(pos) { return ["rush_yds", "rush_att", "rush_lng", "rec_yds", "rec", "td"] }
            return ["rec_yds", "rec", "rec_lng", "rush_yds", "td"]
        default: return []
        }
    }

    /// 15.07 minutes -> "15.1"
    static func minutes(_ v: Double) -> String { Fmt.f1(v) }
}

// MARK: - Opening the page

/// What the player card hands to the page: which game, and what the card knew.
struct GamePageArgs: Identifiable, Hashable {
    let id = UUID()
    let sport: String
    /// the name as the board has it
    let player: String
    let displayName: String
    let team: String
    let date: String
    let opp: String
    /// "vs" or "@"
    let ha: String
    /// cur, prev or h2h
    let window: String
    let newer: Int
    /// the stat of the card that was open, and its line (an alternate line included)
    let stat: String
    let line: Double?
    /// board stat (normalized) -> line, for the player's other props today
    let lines: [String: Double]
    let info: InfoRef

    static func == (a: GamePageArgs, b: GamePageArgs) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    static func supports(_ sport: String) -> Bool { ["NHL", "NBA", "NFL"].contains(sport) }

    /// the line for a stat key: the opened prop's own line for its stat, else the board's main line
    func lineFor(_ def: GameStatDef) -> Double? {
        if def.minutes { return nil }
        if def.has(board: stat) { return line }
        for b in def.board { if let v = lines[GameStats.norm(b)] { return v } }
        return nil
    }
}

extension DetailModel {
    /// The page for the game behind bar `i` of the chart, or nil when this bar has none: a sport
    /// without game pages, or a bar without a label (the last-season window).
    func gameArgs(bar i: Int, siblings: [Prop], info: InfoRef) -> GamePageArgs? {
        let list = bars
        guard GamePageArgs.supports(row.sport), window != "Prev", i >= 0, i < list.count else { return nil }
        let bar = list[i]
        let parts = bar.meta.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 3, !parts[0].isEmpty, !parts[2].isEmpty else { return nil }
        // later bars of this window with the same date and opponent (a doubleheader, say)
        let newer = list[(i + 1)...].filter { $0.date == bar.date && $0.opp == bar.opp }.count
        // the player's other props for today: the main line of each stat, else its first line
        var lines: [String: Double] = [:]
        for p in siblings.filter({ $0.isMain }) + siblings {
            let k = GameStats.norm(p.stat)
            if lines[k] == nil, let l = p.line { lines[k] = l }
        }
        return GamePageArgs(sport: row.sport, player: row.player, displayName: displayName, team: row.team,
                            date: parts[0], opp: parts[2], ha: parts[1], window: window == "H2H" ? "h2h" : "cur",
                            newer: newer, stat: row.stat, line: row.line, lines: lines, info: info)
    }
}
