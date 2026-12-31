import Foundation

/// The best price for one side of a prop and how it compares with the rest of the market.
struct PriceInfo {
    let book: String
    let odds: String
    /// Implied probability of the best price, 0...1.
    let implied: Double
    /// How many books quote this side.
    let count: Int
    /// How far the best price beats the median book, in probability points (0 with fewer than 3 books).
    let gap: Double
}

extension Prop {
    func priceInfo(_ side: Side) -> PriceInfo? {
        let rows = prices.compactMap { p -> (book: String, odds: String, ip: Double)? in
            guard let o = p.odds(side), let ip = Odds.implied(o) else { return nil }
            return (p.book, o, ip)
        }.sorted { $0.ip < $1.ip }
        guard let best = rows.first else { return nil }
        let median = rows[rows.count / 2]
        return PriceInfo(book: best.book, odds: best.odds, implied: best.ip, count: rows.count,
                         gap: rows.count >= 3 ? median.ip - best.ip : 0)
    }

    /// Last-10 average minus the line. Flipped for Unders, so a positive edge always favours the side shown.
    func edge(_ side: Side) -> Double? {
        guard let ln = line, let avg = avgL10 ?? avgL5 else { return nil }
        return side == .under ? ln - avg : avg - ln
    }

    /// How far the last-5 average sits past the line, in standard deviations of the player's own
    /// recent games. Lines under 6 are skipped: books move the price there, not the line.
    func formZ(_ side: Side) -> Double? {
        guard spark.count >= 6, let avg = avgL5, let ln = line, abs(ln) >= 6 else { return nil }
        let m = Fmt.mean(spark)
        let sd = (spark.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(spark.count)).squareRoot()
        guard sd > 0 else { return nil }
        let z = (avg - ln) / sd
        return side == .under ? -z : z
    }

    /// Games in the recent log that beat the line on this side, and how many games that covers.
    func recentHits(_ side: Side) -> (hits: Int, games: Int)? {
        guard let ln = line, !spark.isEmpty else { return nil }
        let recent = spark.prefix(10)
        let hits = recent.filter { side == .under ? $0 < ln : $0 > ln }.count
        return (hits, recent.count)
    }

    private var sides: (away: String, home: String) {
        let parts = game.components(separatedBy: " @ ")
        return (parts.first ?? "", parts.count > 1 ? parts[1] : "")
    }

    /// True when this player's team is the visitor.
    var isAway: Bool {
        let home = sides.home
        guard !home.isEmpty, !opp.isEmpty else { return false }
        return Fmt.lastToken(home) == opp.lowercased()
    }

    /// This player's own team as written in the game title ("Washington"), or "" if it can't be told apart.
    var teamName: String {
        let s = sides
        guard !opp.isEmpty else { return "" }
        if Fmt.lastToken(s.home) == opp.lowercased() { return s.away }
        if Fmt.lastToken(s.away) == opp.lowercased() { return s.home }
        return ""
    }

    var opponentName: String {
        let s = sides
        if Fmt.lastToken(s.home) == opp.lowercased() { return s.home }
        if Fmt.lastToken(s.away) == opp.lowercased() { return s.away }
        return opp.capitalized
    }

    /// The opponent as the defence tables key it (NBA only): "nuggets" -> "DEN".
    var oppKey: String? {
        if sport == "NFL" { return footballOppKey }
        guard sport == "NBA" else { return nil }
        if let k = Teams.nbaNick[opp.lowercased()] { return k }
        let s = sides, mine = Teams.dataKey(team)
        let keys = [s.away, s.home].compactMap { Teams.nbaNick[Fmt.lastToken($0)] }
        return keys.first { $0 != mine }
    }

    /// Football: the opponent's key through the defense table's `names` map (nil until the table has loaded). The
    /// opponent's side of the game title is matched by its full name first and its nickname second, never by the
    /// city alone (two clubs share Los Angeles and two share New York).
    private var footballOppKey: String? {
        let d = DefenseNames.shared, s = sides
        let me = opp.lowercased()
        let oppSide = Fmt.lastToken(s.home) == me ? s.home : Fmt.lastToken(s.away) == me ? s.away : nil
        if let side = oppSide, let k = d.key("nfl", side) ?? d.key("nfl", Fmt.lastToken(side)) { return k }
        if !me.isEmpty, let k = d.key("nfl", me) { return k }
        let mine = Teams.dataKey(team)
        let keys = [s.away, s.home].compactMap { d.key("nfl", $0) ?? d.key("nfl", Fmt.lastToken($0)) }
        return keys.first { $0 != mine }
    }

    /// "@ DEN", "vs Lions", "vs Cornell Big Red"
    var matchupText: String {
        let who: String
        if let k = oppKey {
            who = Teams.display(k, sport: sport)
        } else if sport == "NCAAB" || sport == "WNCAAB" {
            who = opponentName
        } else {
            who = opp.capitalized
        }
        guard !who.isEmpty else { return "" }
        return (isAway ? "@ " : "vs ") + who
    }
}

/// Letter grade for a matchup from a defence rank, where a higher rank number means the defence
/// allows more (the same scale as the web board: 26th or worse of 30 is an A+).
enum Grade {
    static func letter(rank: Double, of count: Int) -> String {
        let a = count > 0 ? rank / Double(count) * 30 : rank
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
}

// MARK: - Filters

/// Every filter on the board. Field names map one-to-one onto the web board's filters, so saved
/// filter sets work in both places.
struct FilterState: Equatable {
    var sport = ""
    var stat = ""
    var search = ""
    /// yyyy-MM-dd in the device's own time zone, "" for every day
    var day = ""
    var book = ""
    var team = ""
    var pos = ""
    /// "", "main" or "alt"
    var lines = ""
    var watchOnly = false
    /// a game picked from the games strip
    var game = ""
    var minLine = ""
    var maxLine = ""
    var minL5 = ""
    var minL10 = ""
    var minL20 = ""
    var minSeason = ""
    /// the hit-rate window that `windowMin`, `windowMax` and "stronger side" work on
    var window = "l10"
    var windowMin = ""
    var windowMax = ""
    /// over, under, both (whichever side is stronger for each prop) or ou (the Over and the Under shown together)
    var sideMode = "over"
    var showsBothSides: Bool { sideMode == "ou" }
    var oddsMin = ""
    var oddsMax = ""
    var formMin = ""

    static let windows = ["l5", "l10", "l20", "l30", "season"]
    static let windowLabels = ["l5": "L5", "l10": "L10", "l20": "L20", "l30": "L30", "season": "Season", "h2h": "H2H"]
    /// windows the server can apply an Over minimum to itself
    private static let serverWindows: Set<String> = ["l5", "l10", "l20", "season"]

    /// How many filters are set, not counting sport, stat, search and the picked game (those have their own controls).
    var activeCount: Int {
        var n = [day, book, team, pos, lines, minLine, maxLine, minL5, minL10, minL20, minSeason, windowMin, windowMax, oddsMin, oddsMax, formMin]
            .filter { !$0.isEmpty }.count
        if watchOnly { n += 1 }
        if sideMode != "over" { n += 1 }
        return n
    }

    /// True when a filter, a prop tab or a picked game is cutting the list down. The sport tab is
    /// left out because a reset keeps it, and the side on show because it changes which rate is
    /// shown, not which props are listed.
    var narrowsBesidesSearch: Bool {
        watchOnly || !game.isEmpty || !stat.isEmpty
            || [day, book, team, pos, lines, minLine, maxLine, minL5, minL10, minL20, minSeason, windowMin, windowMax, oddsMin, oddsMax, formMin]
                .contains { !$0.isEmpty }
    }

    /// The same, counting what is typed in the search box.
    var narrows: Bool {
        narrowsBesidesSearch || !search.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Clears everything except the sport tab.
    mutating func reset() {
        let keep = sport
        self = FilterState()
        sport = keep
    }

    /// The side a prop is shown on: fixed, or whichever is stronger in the chosen window.
    func side(for p: Prop) -> Side {
        switch sideMode {
        case "under":
            return .under
        case "both", "ou":
            if let u = p.und[window], let h = p.hit[window], u > h { return .under }
            return .over
        default:
            return .over
        }
    }

    private var dayRange: (from: Date, to: Date)? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let cal = Calendar.current
        guard let start = cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              let end = cal.date(byAdding: .day, value: 1, to: start) else { return nil }
        return (start, end)
    }

    /// Query for /api/props, built the way the web board builds it.
    func query(sort: String, dir: String) -> [(String, String)] {
        var q: [(String, String)] = []
        func add(_ k: String, _ v: String) { if !v.isEmpty { q.append((k, v)) } }

        add("search", search.trimmingCharacters(in: .whitespaces))
        add("sport", sport)
        add("book", book)
        add("stat", stat)
        add("min_line", minLine)
        add("max_line", maxLine)

        var mins = ["l5": minL5, "l10": minL10, "l20": minL20, "season": minSeason]
        if sideMode == "over", let wanted = Double(windowMin), FilterState.serverWindows.contains(window) {
            let existing = Double(mins[window] ?? "") ?? 0
            mins[window] = Fmt.num(max(existing, wanted))
        }
        for w in ["l5", "l10", "l20", "season"] { add("min_" + w, mins[w] ?? "") }

        if !team.isEmpty { q.append(("team", Teams.teamAliases(team, sport: sport).joined(separator: ","))) }
        add("pos", pos)
        if watchOnly { q.append(("wl", "1")) }
        add("alt", lines)
        if let r = dayRange {
            q.append(("from", Fmt.iso(r.from)))
            q.append(("to", Fmt.iso(r.to)))
        }
        q.append(("side", sideMode == "ou" ? "both" : sideMode))
        if sideMode == "under" { add("minu_" + window, windowMin) }
        if sideMode == "both" || sideMode == "ou" { add("either_" + window, windowMin) }
        add("game", game)
        q.append(("sort", sort))
        q.append(("dir", dir))
        q.append(("limit", "500"))
        return q
    }

    /// Filters the server doesn't apply: the window maximum, odds range, recent form, and the
    /// window minimum in the cases the server has no parameter for.
    func passes(_ p: Prop) -> Bool {
        let s = side(for: p)
        let rate = p.rate(window, side: s)
        if let mn = Double(windowMin), sideMode != "over" || !FilterState.serverWindows.contains(window) {
            guard let r = rate, r >= mn else { return false }
        }
        if let mx = Double(windowMax) {
            guard let r = rate, r <= mx else { return false }
        }
        let lo = Double(oddsMin), hi = Double(oddsMax)
        if lo != nil || hi != nil {
            let odds = p.prices.compactMap { Odds.parse($0.odds(s)) }
            let ok = odds.contains { o in (lo.map { o >= $0 } ?? true) && (hi.map { o <= $0 } ?? true) }
            if !ok { return false }
        }
        if let fm = Double(formMin) {
            guard let z = p.formZ(s), z >= fm else { return false }
        }
        return true
    }

    // MARK: Saved filter sets (same JSON shape as the web board)

    func presetData(sort: String, dir: String) -> [String: Any] {
        var f: [String: String] = [:]
        func put(_ k: String, _ v: String) { if !v.isEmpty { f[k] = v } }
        put("sport", sport); put("book", book); put("stat", stat)
        put("min_line", minLine); put("max_line", maxLine)
        put("min_l5", minL5); put("min_l10", minL10); put("min_l20", minL20); put("min_season", minSeason)
        put("team", team); put("pos", pos); put("alt", lines)
        let fs: [String: Any] = [
            "win": window, "min": windowMin, "max": windowMax, "side": sideMode,
            "omin": oddsMin, "omax": oddsMax, "alt": lines != "main", "lmin": "", "lmax": "", "fmin": formMin,
        ]
        return ["f": f, "fs": fs, "sort": sort, "dir": dir]
    }

    /// Replaces the filters with a saved set. Search, day and watchlist-only are never saved, so they stay.
    mutating func apply(preset json: String) -> (sort: String, dir: String)? {
        guard let data = json.data(using: .utf8),
              let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let f = d["f"] as? [String: Any] ?? [:]
        let fs = d["fs"] as? [String: Any] ?? [:]
        func s(_ dict: [String: Any], _ k: String) -> String {
            if let v = dict[k] as? String { return v }
            // JSON true/false also arrives as an NSNumber; only real numbers count here
            if let n = dict[k] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return n.stringValue }
            return ""
        }
        var n = FilterState()
        n.search = search; n.day = day; n.watchOnly = watchOnly
        n.sport = s(f, "sport"); n.book = s(f, "book"); n.stat = s(f, "stat")
        n.minLine = s(f, "min_line"); n.maxLine = s(f, "max_line")
        n.minL5 = s(f, "min_l5"); n.minL10 = s(f, "min_l10"); n.minL20 = s(f, "min_l20"); n.minSeason = s(f, "min_season")
        n.team = s(f, "team"); n.pos = s(f, "pos"); n.lines = s(f, "alt")
        let win = s(fs, "win"), side = s(fs, "side")
        n.window = FilterState.windows.contains(win) ? win : "l10"
        n.sideMode = ["over", "under", "both", "ou"].contains(side) ? side : "over"
        n.windowMin = s(fs, "min"); n.windowMax = s(fs, "max")
        n.oddsMin = s(fs, "omin"); n.oddsMax = s(fs, "omax"); n.formMin = s(fs, "fmin")
        if let alt = fs["alt"] as? Bool, !alt, n.lines.isEmpty { n.lines = "main" }
        if n.minLine.isEmpty { n.minLine = s(fs, "lmin") }
        if n.maxLine.isEmpty { n.maxLine = s(fs, "lmax") }
        self = n
        return (d["sort"] as? String ?? "hit_l10", d["dir"] as? String ?? "desc")
    }

    /// Short descriptions of what a saved set contains, shown under the picker.
    static func describe(preset json: String) -> [String] {
        var probe = FilterState()
        guard let order = probe.apply(preset: json) else { return [] }
        var out: [String] = []
        if !probe.sport.isEmpty { out.append(Teams.sportName(probe.sport)) }
        if !probe.stat.isEmpty { out.append(Fmt.prettyStat(probe.stat)) }
        if !probe.book.isEmpty { out.append(Books.name(probe.book)) }
        if !probe.team.isEmpty { out.append(probe.team) }
        if !probe.pos.isEmpty { out.append("Position \(probe.pos)") }
        if probe.sideMode == "under" { out.append("Under") }
        if probe.sideMode == "both" { out.append("Over or Under") }
        if probe.sideMode == "ou" { out.append("Over and Under") }
        let w = windowLabels[probe.window] ?? probe.window
        if !probe.windowMin.isEmpty { out.append("\(w) ≥ \(probe.windowMin)%") }
        if !probe.windowMax.isEmpty { out.append("\(w) ≤ \(probe.windowMax)%") }
        for (label, v) in [("L5", probe.minL5), ("L10", probe.minL10), ("L20", probe.minL20), ("Season", probe.minSeason)] where !v.isEmpty {
            out.append("\(label) ≥ \(v)%")
        }
        if !probe.minLine.isEmpty { out.append("Line ≥ \(probe.minLine)") }
        if !probe.maxLine.isEmpty { out.append("Line ≤ \(probe.maxLine)") }
        if !probe.oddsMin.isEmpty || !probe.oddsMax.isEmpty {
            out.append("Odds \(probe.oddsMin.isEmpty ? "any" : probe.oddsMin) to \(probe.oddsMax.isEmpty ? "any" : probe.oddsMax)")
        }
        if probe.lines == "main" { out.append("Main Lines Only") }
        if probe.lines == "alt" { out.append("Alternate Lines Only") }
        out.append("Sorted by \(order.sort.replacingOccurrences(of: "hit_", with: "").uppercased())")
        return out
    }
}
