import Foundation

// MARK: - Game Log and Also Trending: the math
// Every rule of props-board-site/tests/gamelog_contract.md that is not drawing: the columns file, the color
// tier of a cell, number text, the opponent text, the table built from an /api/gamelog answer, the best price of
// a side, the streak rule for one prop and side, and the Also Trending list. It imports Foundation only and
// knows no type of the rest of the app, so Checks/gamelog_math_check.swift builds it on its own and runs it
// against tests/gamelog_cases.json (the website's own page test runs the same cases).

// MARK: The columns file

/// How big a number is for its column: the color of its cell. `none` has no number and no color.
enum GLTier: String {
    case none, high, mid, low
}

/// One column of a sport's set (PropsBag/GameLogColumns.json).
struct GLColumn: Decodable, Equatable {
    let stat: String
    let also: [String]
    let label: String
    let mid: Double
    let hi: Double
    /// less is better (turnovers, interceptions thrown, fouls, cards, penalty minutes)
    let flip: Bool
    /// the number is minutes and is written as minutes and seconds (hockey's time on ice: 17.5 is "17:30")
    let clock: Bool

    private enum Keys: String, CodingKey { case stat, also, label, mid, hi, flip, clock }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        stat = try c.decode(String.self, forKey: .stat)
        also = try c.decodeIfPresent([String].self, forKey: .also) ?? []
        label = try c.decode(String.self, forKey: .label)
        mid = try c.decode(Double.self, forKey: .mid)
        hi = try c.decode(Double.self, forKey: .hi)
        flip = try c.decodeIfPresent(Bool.self, forKey: .flip) ?? false
        clock = try c.decodeIfPresent(Bool.self, forKey: .clock) ?? false
    }

    /// The stat names this column answers to, the main one first.
    var names: [String] { [stat] + also }
}

/// The colors of the three tiers and of the text on a colored cell, as "#RRGGBB".
struct GLColors: Decodable, Equatable {
    let high: String
    let mid: String
    let low: String
    let ink: String
}

/// The whole columns file: the colors, which set each sport uses, and the sets.
struct GLColumns: Decodable {
    let colors: GLColors
    let sports: [String: String]
    let sets: [String: [GLColumn]]

    static func parse(_ data: Data) -> GLColumns? {
        try? JSONDecoder().decode(GLColumns.self, from: data)
    }

    static func load(path: String) -> GLColumns? {
        FileManager.default.contents(atPath: path).flatMap(parse)
    }

    /// The file the app carries (PropsBag/GameLogColumns.json).
    static let bundled: GLColumns? = {
        guard let url = Bundle.main.url(forResource: "GameLogColumns", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return parse(data)
    }()

    /// The columns of a sport, or nil for a sport with no Game Log card.
    func set(forSport sport: String) -> [GLColumn]? {
        sports[sport].flatMap { sets[$0] }
    }
}

// MARK: The server's answer

/// The answer of GET /api/gamelog: games newest first ("12/27|vs|WSH") and one list per stat, as long as `games`,
/// with nil where that stat has no number for that game.
struct GLAnswer: Decodable, Equatable {
    var games: [String] = []
    var stats: [String: [Double?]] = [:]

    init() {}

    init(games: [String], stats: [String: [Double?]]) {
        self.games = games
        self.stats = stats
    }

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    /// One entry of a list: a number, or nothing (null, text, anything else).
    private struct Entry: Decodable {
        let value: Double?
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let d = try? c.decode(Double.self), d.isFinite { value = d } else { value = nil }
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        games = (try? c.decode([String].self, forKey: Key(stringValue: "games")!)) ?? []
        if let s = try? c.nestedContainer(keyedBy: Key.self, forKey: Key(stringValue: "stats")!) {
            for k in s.allKeys {
                if let list = try? s.decode([Entry].self, forKey: k) { stats[k.stringValue] = list.map(\.value) }
            }
        }
    }

    var isEmpty: Bool { games.isEmpty || stats.isEmpty }
}

// MARK: The table

struct GLRow: Equatable {
    /// "12/27", as sent
    let date: String
    /// "vs WSH" at home, "@ PHI" away, "" when the game has no opponent
    let opp: String
    /// one number (or none) for each column
    let values: [Double?]
    let cells: [String]
    let tiers: [GLTier]
    /// the game's tag as sent ("12/27|vs|WSH"): which game the row is
    let tag: String
    /// how many games of the log before this one (newer ones) have the same date and opponent
    let newer: Int
}

struct GLTable: Equatable {
    let columns: [GLColumn]
    /// the stat name each column was read under (a column's `stat` or one of its `also` names)
    let keys: [String]
    let rows: [GLRow]
    /// the label of the column of the stat on screen, nil when there is none
    let marked: String?
    let caption: String
    /// how many rows show before Show More
    let shown: Int
    let more: Bool

    var labels: [String] { columns.map(\.label) }

    /// The rows on screen: the first `shown`, or all of them once the user has asked for more.
    func visibleRows(expanded: Bool) -> ArraySlice<GLRow> {
        rows.prefix(expanded ? rows.count : shown)
    }
}

enum GameLogMath {
    static let firstRows = 10

    // MARK: A cell

    /// The color tier of a number for its column; `none` with no number.
    static func tier(_ col: GLColumn, _ v: Double?) -> GLTier {
        guard let v else { return .none }
        if col.flip { return v <= col.hi ? .high : v <= col.mid ? .mid : .low }
        return v >= col.hi ? .high : v >= col.mid ? .mid : .low
    }

    /// "24" for a whole number, "0.5" for anything else, "-" with no number.
    static func text(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "-" }
        if v == v.rounded(), abs(v) < 1e15 { return String(Int(v)) }
        return String(format: "%.1f", v)
    }

    /// A clock column's number: minutes written as minutes and seconds ("17:30" for 17.5), "-" with no number.
    static func clock(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "-" }
        let s = max(0, Int((v * 60).rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// A cell's text for its column.
    static func text(_ col: GLColumn, _ v: Double?) -> String { col.clock ? clock(v) : text(v) }

    /// "vs WSH" for a home game, "@ PHI" for an away game, from the game's tag "12/27|vs|WSH".
    static func oppText(_ tag: String) -> String {
        let p = tag.components(separatedBy: "|")
        let opp = p.count > 2 ? p[2] : ""
        if opp.isEmpty { return "" }
        return (p.count > 1 && p[1] == "@" ? "@ " : "vs ") + opp
    }

    /// Two game tags with the same date and opponent (a doubleheader, say).
    static func sameGame(_ a: String, _ b: String) -> Bool {
        let x = a.components(separatedBy: "|"), y = b.components(separatedBy: "|")
        return x.count > 2 && y.count > 2 && x[0] == y[0] && x[2] == y[2]
    }

    // MARK: The table

    /// The card's table for an answer, or nil when there is no card: a sport with no set, or no column with a
    /// number, or no game with a number in a shown column.
    static func table(_ cols: GLColumns, sport: String, answer: GLAnswer, current: String) -> GLTable? {
        guard let set = cols.set(forSport: sport) else { return nil }
        let games = answer.games
        var used: [(col: GLColumn, key: String)] = []
        for c in set {
            for key in c.names {
                guard let vals = answer.stats[key], !vals.isEmpty, vals.prefix(games.count).contains(where: { $0 != nil }) else { continue }
                used.append((c, key))
                break
            }
        }
        guard !used.isEmpty else { return nil }
        var rows: [GLRow] = []
        for (i, g) in games.enumerated() {
            let values: [Double?] = used.map { u in
                let list = answer.stats[u.key] ?? []
                return i < list.count ? list[i] : nil
            }
            if values.allSatisfy({ $0 == nil }) { continue }
            let same = games[..<i].filter { sameGame($0, g) }.count
            rows.append(GLRow(date: g.components(separatedBy: "|")[0], opp: oppText(g), values: values,
                              cells: zip(used, values).map { text($0.col, $1) }, tiers: zip(used, values).map { tier($0.col, $1) }, tag: g, newer: same))
        }
        guard !rows.isEmpty else { return nil }
        let n = rows.count
        return GLTable(columns: used.map(\.col), keys: used.map(\.key), rows: rows,
                       marked: used.first { $0.col.names.contains(current) }?.col.label,
                       caption: n == 1 ? "1 game this season." : "\(n) games this season, newest first.",
                       shown: min(n, firstRows), more: n > firstRows)
    }

    // MARK: Prices

    /// 0...1 for an American price ("-110", "+138"); nil for text that is not a price.
    static func implied(_ american: String?) -> Double? {
        guard let american, let n = Double(american.trimmingCharacters(in: .whitespaces)), n.isFinite, n != 0 else { return nil }
        return n < 0 ? (-n) / ((-n) + 100) : 100 / (n + 100)
    }

    struct Price: Equatable {
        let implied: Double
        let book: String
        let odds: String
    }

    /// The price the board shows for a side: the lowest implied chance among the books. `books` reads
    /// "fanduel|-114/-114,caesars|+138"; the first price of a book is the Over, the second the Under. The first
    /// book wins a tie.
    static func bestPrice(_ books: String, side: GLSide) -> Price? {
        var best: Price?
        for item in books.components(separatedBy: ",") where !item.isEmpty {
            let parts = item.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            guard let book = parts.first, !book.isEmpty else { continue }
            let odds = parts.count > 1 ? parts[1].split(separator: "/", omittingEmptySubsequences: false).map(String.init) : []
            let o = side == .over ? (odds.first ?? "") : (odds.count > 1 ? odds[1] : "")
            guard !o.isEmpty, let ip = implied(o) else { continue }
            if best == nil || ip < best!.implied { best = Price(implied: ip, book: String(book), odds: o) }
        }
        return best
    }

    // MARK: Streaks

    /// What the streak rules read of a prop.
    struct Prop {
        let stat: String
        let line: Double?
        let isMain: Bool
        /// the last games, newest first; nil entries are not numbers
        let spark: [Double?]
        /// "fanduel|-114/-114,caesars|+138"
        let books: String

        init(stat: String, line: Double?, isMain: Bool = true, spark: [Double?], books: String) {
            self.stat = stat
            self.line = line
            self.isMain = isMain
            self.spark = spark
            self.books = books
        }
    }

    struct Streak: Equatable {
        let stat: String
        let line: Double
        let side: GLSide
        let hits: Int
        let games: Int
        let book: String
        let odds: String
        /// implied chance of the best price
        let implied: Double
        /// hit share first, then the longer price: a run at -120 says more than one at -400
        var score: Double { Double(hits) / Double(games) * 100 + Double(games) - implied * 10 }
    }

    static let minGames = 5
    static let recentGames = 10
    static let minShare = 0.8
    /// about -350: shorter prices are left out
    static let maxImplied = 0.78

    /// The run of one prop on one side, or nil when it is not on one: a line, at least 5 numbers in `spark`, the
    /// first 10 of them with at least 80% above the line (Over) or below it (Under), and a best price no shorter
    /// than about -350. A game on the line is a hit on neither side. This is the Hot Streaks rule too.
    static func streak(_ p: Prop, side: GLSide) -> Streak? {
        let spark = p.spark.compactMap { $0 }
        guard let line = p.line, spark.count >= minGames else { return nil }
        let recent = spark.prefix(recentGames)
        let hits = recent.filter { side == .under ? $0 < line : $0 > line }.count
        guard Double(hits) / Double(recent.count) >= minShare,
              let price = bestPrice(p.books, side: side), price.implied <= maxImplied else { return nil }
        return Streak(stat: p.stat, line: line, side: side, hits: hits, games: recent.count,
                      book: price.book, odds: price.odds, implied: price.implied)
    }

    /// Also Trending: the player's main lines whose stat is not the one on screen and that are on a run, one per
    /// stat (the better side, Over when equal; the better line when a stat has two), best score first, equal scores
    /// by the stat's key.
    static func trending(_ props: [Prop], current: String) -> [Streak] {
        var best: [String: Streak] = [:]
        for p in props where p.isMain && p.stat != current {
            for side in GLSide.allCases {
                guard let s = streak(p, side: side) else { continue }
                if let have = best[p.stat], s.score <= have.score { continue }
                best[p.stat] = s
            }
        }
        return best.values.sorted { $0.score != $1.score ? $0.score > $1.score : $0.stat < $1.stat }
    }
}

enum GLSide: String, CaseIterable {
    case over, under
}
