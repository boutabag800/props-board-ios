import Foundation

// MARK: - Soccer data
// The two kinds of table the daily soccer job posts: the small index ("scx") and one table per board
// player ("scp<sport><name>"). Like the college tables they are positional arrays, read piece by piece:
// a missing or odd piece hides the one thing that needs it, never the whole card. Every rule that turns
// a table into what the card shows (the stat of a game, the bars a filter keeps, the tags that tie a bar
// to a game, the adapter the Recent Trends and Games Played cards read) is a plain function in `Soccer`,
// so it can be read and checked on its own.
// The contract is props-board-site/tests/soccer_contract.md.

// MARK: Index

/// A club as the tables spell it: ESPN id, abbreviation, name and color.
struct SoccerClub: Hashable {
    let id: String
    let ab: String
    let name: String
    let color: String

    init(id: String, ab: String = "", name: String = "", color: String = "") {
        self.id = id
        self.ab = ab
        self.name = name
        self.color = color
    }

    init?(_ cell: CJ) {
        guard !cell[0].string.isEmpty else { return nil }
        self.init(id: cell[0].string, ab: cell[1].string, name: cell[2].string, color: cell[3].string)
    }

    var logoURL: URL? { Soccer.logoURL(id: id) }
}

/// The index: for each sport, the club behind each of the board's team strings.
struct SoccerIndex: Decodable {
    /// sport -> folded team string -> club
    let teams: [String: [String: SoccerClub]]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        let raw: [String: [String: CJ]] = c.obj("teams") ?? [:]
        teams = raw.mapValues { $0.compactMapValues { SoccerClub($0) } }
    }

    /// The club of a board team string ("ARS", "Atlanta Utd"), when the job learned it.
    func club(sport: String, team: String?) -> SoccerClub? {
        let key = Soccer.fold(team, digits: true)
        return key.isEmpty ? nil : teams[sport]?[key]
    }
}

// MARK: Player table

/// One game line: started, minutes (nil when the feed gave no minute), shots, shots on target, goals,
/// assists, yellow cards, red cards, fouls committed, fouls suffered, offsides, saves.
struct SoccerLine: Hashable {
    let started: Bool
    let minutes: Double?
    let shots: Double
    let onTarget: Double
    let goals: Double
    let assists: Double
    let yellow: Double
    let red: Double
    let fouls: Double
    let fouled: Double
    let offsides: Double
    let saves: Double

    /// The value of a stat key: the board's stat ids and the filter's own ("minutes", "fouls"). nil when the line
    /// has no number for it: the minutes of a game the feed gave none for. nil too for a stat a line does not carry.
    func value(_ key: String) -> Double? {
        switch key {
        case "minutes": return minutes
        case "shots": return shots
        case "shots_onTarget": return onTarget
        case "goals": return goals
        case "assists": return assists
        case "goals+assists": return goals + assists
        case "cards": return yellow + red
        case "fouls": return fouls
        case "saves": return saves
        case "offsides": return offsides
        default: return nil
        }
    }
}

/// His entry for one game of his club: not in the squad (null), on the bench all game (0) or a line.
enum SoccerEntry: Hashable {
    case absent
    case bench
    case played(SoccerLine)

    var line: SoccerLine? { if case .played(let l) = self { return l } else { return nil } }
    var played: Bool { line != nil }

    init(_ cell: CJ) {
        let a = cell.items
        if !a.isEmpty {
            func n(_ i: Int) -> Double { cell[i].double ?? 0 }
            self = .played(SoccerLine(started: n(0) != 0, minutes: cell[1].double, shots: n(2), onTarget: n(3), goals: n(4), assists: n(5),
                                      yellow: n(6), red: n(7), fouls: n(8), fouled: n(9), offsides: n(10), saves: n(11)))
        } else if cell.isNull {
            self = .absent
        } else {
            self = .bench
        }
    }
}

struct SoccerComp: Hashable {
    let slug: String
    let name: String
}

struct SoccerGame: Hashable {
    let id: String
    /// "2026-12-09"
    let date: String
    /// "12/9"
    let label: String
    /// h, a or n
    let venue: String
    let oppAb: String
    let oppName: String
    /// index into the table's competitions; -1 when it has none
    let comp: Int
    let own: Int
    let theirs: Int
    let entry: SoccerEntry

    var played: Bool { entry.played }
}

struct SoccerNext: Hashable {
    let id: String
    /// ISO, UTC
    let start: String
    /// h, a or n
    let venue: String
    let oppId: String
    let oppAb: String
    let oppName: String
    /// index into the table's competitions: -1 when he has no game in the sport's own competition yet
    let comp: Int
}

struct SoccerPlayer: Decodable {
    let key: String
    let sport: String
    let name: String
    /// G, D, M, F or ""
    let pos: String
    let club: SoccerClub?
    /// the labels of this season and the one before: "26/27", "25/26"
    let sn: String
    let pn: String
    let comps: [SoccerComp]
    /// his club's competitive games this season, oldest first
    let games: [SoccerGame]
    /// competitive fixtures still to come this season
    let left: Int
    let next: SoccerNext?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let k = c.str("k"), !k.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "player table without a key"))
        }
        key = k
        sport = c.str("sp") ?? ""
        name = c.str("n") ?? ""
        pos = Soccer.fold(c.str("pos")).uppercased()
        let t: CJ? = c.obj("t")
        club = t.flatMap { SoccerClub($0) }
        sn = c.str("sn") ?? ""
        pn = c.str("pn") ?? ""
        let cs: [CJ] = c.arr("c")
        comps = cs.map { SoccerComp(slug: $0[0].string, name: $0[1].string.isEmpty ? $0[0].string : $0[1].string) }
        let g: [CJ] = c.arr("g")
        games = g.compactMap { r in
            guard !r[1].string.isEmpty else { return nil }
            return SoccerGame(id: r[0].string, date: r[1].string, label: r[2].string.isEmpty ? Hockey.md(r[1].string) : r[2].string,
                              venue: r[3].string, oppAb: r[4].string, oppName: r[5].string, comp: r[6].int ?? -1,
                              own: r[7].int ?? 0, theirs: r[8].int ?? 0, entry: SoccerEntry(r[9]))
        }
        left = max(Int(c.num("left") ?? 0), 0)
        let nx: CJ? = c.obj("next")
        if let nx, !nx[1].string.isEmpty {
            next = SoccerNext(id: nx[0].string, start: nx[1].string, venue: nx[2].string, oppId: nx[3].string, oppAb: nx[4].string,
                              oppName: nx[5].string, comp: nx[6].int ?? -1)
        } else {
            next = nil
        }
    }

    /// The games he played in, oldest first.
    var playedGames: [SoccerGame] { games.filter(\.played) }

    func competition(_ index: Int) -> SoccerComp? { index >= 0 && index < comps.count ? comps[index] : nil }
}

// MARK: - The filter

/// The three soccer game filters. `venue` is "Home" or "Away" (the card's own home/away setting), `comp` the
/// slug of a competition, `stat` one of `Soccer.filterStats` with a whole-number range. A bound that is nil
/// is the smallest (From) or largest (To) number he has, which filters nothing.
struct SoccerFilter: Equatable {
    var venue = ""
    var comp = ""
    var stat = ""
    var from: Int?
    var to: Int?

    /// the stat filter narrows the range
    var rangeOn: Bool { !stat.isEmpty && (from != nil || to != nil) }
    var active: Bool { !venue.isEmpty || !comp.isEmpty || rangeOn }
    /// how many of the three are on
    var count: Int { [!venue.isEmpty, !comp.isEmpty, rangeOn].filter { $0 }.count }
}

// MARK: - The rules

enum Soccer {
    static let sports: Set<String> = ["UCL", "MLS"]
    static func isSport(_ sport: String) -> Bool { sports.contains(sport) }

    /// the stats of the board in the contract's order, with their short names
    static let boardStats: [(id: String, short: String)] = [
        ("shots_onTarget", "SOT"), ("shots", "SH"), ("goals", "G"), ("assists", "AST"), ("goals+assists", "G+A"),
        ("cards", "CARD"), ("fouls", "FOUL"), ("saves", "SV"), ("offsides", "OFF"), ("passes", "PASS"), ("tackles", "TKL"),
    ]

    /// the short name on a prop tab of the card; nil for a stat that is not a soccer stat
    static func shortName(_ stat: String) -> String? { boardStats.first { $0.id == stat }?.short }

    /// where a stat stands in the contract's order (after all of them for any other stat)
    static func order(_ stat: String) -> Int { boardStats.firstIndex { $0.id == stat } ?? boardStats.count }

    /// the stats the Stat Filter offers, in order
    static let filterStats: [(key: String, title: String)] = [
        ("minutes", "Minutes"), ("shots", "Shots"), ("shots_onTarget", "Shots On Target"), ("goals", "Goals"),
        ("assists", "Assists"), ("goals+assists", "Goals + Assists"), ("cards", "Cards"), ("fouls", "Fouls"),
    ]

    static func filterTitle(_ key: String) -> String { filterStats.first { $0.key == key }?.title ?? key }

    /// the tabs of the Recent Trends card: the series' key (the adapter's), the tab, the unit in the sentence
    static let trendLabels: [(key: String, tab: String, unit: String)] = [
        ("minutes", "Minutes", "minutes"), ("shots", "Shots", "shots"), ("shots_onTarget", "SOT", "shots on target"),
        ("assists", "Assists", "assists"),
    ]

    static func logoURL(id: String) -> URL? {
        id.isEmpty ? nil : URL(string: "https://a.espncdn.com/i/teamlogos/soccer/500/\(id).png")
    }

    // MARK: names

    /// Lower case, accents dropped (a letter with an accent loses it, a letter like "ø" is dropped, as the job does),
    /// then only a-z, and the digits when `digits` is on.
    static func fold(_ s: String?, digits: Bool = false) -> String {
        String(String.UnicodeScalarView((s ?? "").decomposedStringWithCanonicalMapping.lowercased().unicodeScalars.filter {
            ($0.value >= 97 && $0.value <= 122) || (digits && $0.value >= 48 && $0.value <= 57)
        }))
    }

    /// "scp" + the sport in lower case + the player's name folded, at most 54 letters: the key of his table.
    static func tableKey(sport: String, name: String) -> String {
        "scp" + sport.lowercased() + String(fold(name).prefix(54))
    }

    // MARK: ranges

    /// The smallest and largest number he has in a stat over the games he played. nil without any.
    static func bounds(_ player: SoccerPlayer, stat: String) -> (lo: Int, hi: Int)? {
        let v = player.playedGames.compactMap { $0.entry.line?.value(stat) }.map { Int($0.rounded()) }
        guard let lo = v.min(), let hi = v.max() else { return nil }
        return (lo, hi)
    }

    /// The range after the defaults are filled in. nil when the stat has no numbers.
    static func range(_ player: SoccerPlayer, _ f: SoccerFilter) -> (from: Int, to: Int)? {
        guard !f.stat.isEmpty, let b = bounds(player, stat: f.stat) else { return nil }
        return (f.from ?? b.lo, f.to ?? b.hi)
    }

    /// Is the range narrower than the whole? A game without a number (minutes) only passes a range that is not.
    static func narrower(_ player: SoccerPlayer, _ f: SoccerFilter) -> Bool {
        guard let r = range(player, f), let b = bounds(player, stat: f.stat) else { return false }
        return r.from > b.lo || r.to < b.hi
    }

    // MARK: tying a bar to a game

    /// The tags the cards compare as whole strings ("12/9|vs|MAN"), one per game of the table. A game he played
    /// takes the tag of his own log with the same date label (the log is newest first, so a day with two games is
    /// matched in order); any other game gets a tag built from the table: "vs" at home or on neutral ground.
    static func tags(player: SoccerPlayer, ownTags: [String]) -> [String] {
        var byDate: [String: [String]] = [:]
        for t in ownTags.reversed() {
            let date = t.split(separator: "|", omittingEmptySubsequences: false).first.map(String.init) ?? ""
            if !date.isEmpty { byDate[date, default: []].append(t) }
        }
        return player.games.map { g in
            if g.played, var mine = byDate[g.label], !mine.isEmpty {
                let t = mine.removeFirst()
                byDate[g.label] = mine
                return t
            }
            return "\(g.label)|\(g.venue == "a" ? "@" : "vs")|\(g.oppAb)"
        }
    }

    /// The game of the table behind a bar: the one whose tag it is, else the one he played on that date. A bar
    /// that matches no game he played has none.
    static func game(forMeta meta: String, player: SoccerPlayer, tags: [String]) -> SoccerGame? {
        if let i = tags.firstIndex(of: meta), i < player.games.count, player.games[i].played { return player.games[i] }
        let date = meta.split(separator: "|", omittingEmptySubsequences: false).first.map(String.init) ?? ""
        guard !date.isEmpty else { return nil }
        return player.games.first { $0.played && $0.label == date }
    }

    // MARK: the filter

    /// Does the game behind one bar pass the filters that are on? A bar with no game passes none of them.
    static func passes(_ bar: GameVal, player: SoccerPlayer, tags: [String], filter f: SoccerFilter) -> Bool {
        guard f.active else { return true }
        guard let g = game(forMeta: bar.meta, player: player, tags: tags) else { return false }
        return passes(game: g, player: player, filter: f)
    }

    static func passes(game g: SoccerGame, player: SoccerPlayer, filter f: SoccerFilter) -> Bool {
        if !f.venue.isEmpty, g.venue != (f.venue == "Home" ? "h" : "a") { return false }
        if !f.comp.isEmpty, player.competition(g.comp)?.slug != f.comp { return false }
        if f.rangeOn, let r = range(player, f) {
            guard let line = g.entry.line else { return false }
            if let v = line.value(f.stat) {
                let n = Int(v.rounded())
                if n < r.from || n > r.to { return false }
            } else if narrower(player, f) {
                return false
            }
        }
        return true
    }

    // MARK: the chips (contract 5b)

    /// "Home" or "Away" for his club's next game; nil when it is not known or on neutral ground.
    static func venueChip(_ player: SoccerPlayer) -> String? {
        switch player.next?.venue {
        case "h": return "Home"
        case "a": return "Away"
        default: return nil
        }
    }

    /// The competition of the next game, when the table lists more than one and he has played in it.
    static func competitionChip(_ player: SoccerPlayer) -> SoccerComp? {
        guard player.comps.count > 1, let n = player.next else { return nil }
        return player.competition(n.comp)
    }

    // MARK: the chart of the Stat Filter

    struct ChartBar: Identifiable {
        let id: Int
        let label: String
        /// nil: the feed gave no number (minutes of a game with no minute)
        let value: Double?
        let inRange: Bool
    }

    /// His games this season oldest to newest, each with its number in a stat and whether the range keeps it.
    static func chart(_ player: SoccerPlayer, _ f: SoccerFilter) -> [ChartBar] {
        player.playedGames.enumerated().map { i, g in
            ChartBar(id: i, label: g.label, value: g.entry.line?.value(f.stat),
                     inRange: passes(game: g, player: player, filter: SoccerFilter(venue: "", comp: "", stat: f.stat, from: f.from, to: f.to)))
        }
    }

    // MARK: the adapter (contract 5a)

    /// The object the Recent Trends card reads, built from his table: minutes, shots, shots on target and assists
    /// over the games he played, newest first, tagged like the bars. A game without minutes is left out of the
    /// Minutes series only. There are no teammates for soccer.
    static func adapter(player: SoccerPlayer, ownTags: [String]) -> NBACard {
        let tags = tags(player: player, ownTags: ownTags)
        func series(_ key: String) -> Series {
            var out: [GameVal] = []
            for i in stride(from: player.games.count - 1, through: 0, by: -1) {
                if let v = player.games[i].entry.line?.value(key), i < tags.count { out.append(GameVal(value: v, meta: tags[i])) }
            }
            return Series(games: out)
        }
        var extra: [String: Series] = [:]
        for t in trendLabels { extra[t.key] = series(t.key) }
        return NBACard(pos: player.pos, extra: extra, mates: [])
    }

    // MARK: Games Played

    /// One entry per game of his club this season, oldest first: the date label and whether he played.
    static func teamGames(_ player: SoccerPlayer) -> [(date: String, played: Bool)] {
        player.games.map { ($0.label, $0.played) }
    }

    /// How many of his club's latest games in a row he has missed.
    static func missedInARow(_ player: SoccerPlayer) -> Int {
        var k = 0
        for g in player.games.reversed() { if g.played { break } else { k += 1 } }
        return k
    }
}

extension Fmt {
    /// The short name on a prop tab: the soccer sports have their own ("SH" for Shots, not hockey's "SOG").
    static func shortStat(_ raw: String, sport: String) -> String {
        if Soccer.isSport(sport), let s = Soccer.shortName(raw) { return s }
        return shortStat(raw)
    }

    /// The order of the stat tabs of a sport: the contract's for soccer, the usual for every other sport.
    static func statSortKey(_ raw: String, sport: String) -> Int {
        Soccer.isSport(sport) ? Soccer.order(raw) : statRank(raw)
    }
}

// MARK: - Loading

extension API {
    /// One soccer table: "scx", or "scp<sport><name>". nil when the job has not posted it.
    func soccerTable<T: Decodable>(_ key: String) async throws -> T? {
        let r: DvPEnvelope<T> = try await get("api/dvp", [("sport", key)])
        return r.dvp
    }
}
