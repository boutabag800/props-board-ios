import Foundation

enum OddsFormat: String, CaseIterable, Identifiable {
    case american, decimal, fractional, percent
    var id: String { rawValue }
    var label: String {
        switch self {
        case .american: return "American"
        case .decimal: return "Decimal"
        case .fractional: return "Fraction"
        case .percent: return "Percent"
        }
    }
}

/// One American price in, any display format out (ported from the web board).
enum Odds {
    static func parse(_ american: String?) -> Double? {
        guard let american else { return nil }
        guard let n = Double(american.trimmingCharacters(in: .whitespaces)), n.isFinite, n != 0 else { return nil }
        return n
    }

    static func implied(_ american: String?) -> Double? {
        guard let n = parse(american) else { return nil }
        return n < 0 ? (-n) / ((-n) + 100) : 100 / (n + 100)
    }

    static func decimal(_ american: String?) -> Double? {
        guard let n = parse(american) else { return nil }
        return n < 0 ? (100 / -n) + 1 : (n / 100) + 1
    }

    static func american(fromDecimal d: Double) -> String {
        guard d > 1, d.isFinite else { return "–" }
        let v = d >= 2 ? (d - 1) * 100 : -100 / (d - 1)
        let r = Int(v.rounded())
        return r > 0 ? "+\(r)" : "\(r)"
    }

    /// Nearest common fraction, the way a book would print it.
    static func fraction(_ american: String?) -> String? {
        guard let d = decimal(american) else { return nil }
        let v = d - 1
        var best: (num: Int, den: Int, err: Double)?
        for den in [1, 2, 3, 4, 5, 6, 8, 10, 12, 16, 20, 25, 33, 40, 50, 66, 100] {
            let num = Int((v * Double(den)).rounded())
            if num == 0 { continue }
            let err = abs(v - Double(num) / Double(den))
            if best == nil || err < best!.err - 1e-9 { best = (num, den, err) }
        }
        return best.map { "\($0.num)/\($0.den)" }
    }

    static func format(_ american: String?, _ format: OddsFormat) -> String {
        guard let n = parse(american) else { return american ?? "" }
        switch format {
        case .american:
            let s = Fmt.num(n)
            return n > 0 ? "+\(s)" : s
        case .decimal:
            return decimal(american).map { String(format: "%.2f", $0) } ?? (american ?? "")
        case .percent:
            return implied(american).map { "\(Int(($0 * 100).rounded()))%" } ?? (american ?? "")
        case .fractional:
            return fraction(american) ?? (american ?? "")
        }
    }
}

enum Fmt {
    /// "1 game", "7 games": a count of games inside a sentence.
    static func games(_ n: Int) -> String { n == 1 ? "1 game" : "\(n) games" }

    /// Every game time on the board is shown in Central, and says so.
    static let central = TimeZone(identifier: "America/Chicago") ?? .current

    private static func formatter(_ format: String, zone: TimeZone = central) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = zone
        f.dateFormat = format
        return f
    }

    private static let fullCT = formatter("MMM d, h:mm a")
    private static let timeCT = formatter("h:mm a")
    private static let monthDayCT = formatter("M/d")
    private static let shortCT = formatter("M/d h:mm a")
    private static let weekdayCT = formatter("EEE, MMM d")
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func parseISO(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        return isoFrac.date(from: s) ?? isoPlain.date(from: s)
    }

    static func iso(_ d: Date) -> String { isoFrac.string(from: d) }

    static func gameTime(_ d: Date?) -> String { d.map { fullCT.string(from: $0) + " CT" } ?? "" }
    static func timeOnly(_ d: Date?) -> String { d.map { timeCT.string(from: $0) } ?? "" }
    static func monthDay(_ d: Date?) -> String { d.map { monthDayCT.string(from: $0) } ?? "" }
    static func shortStamp(_ d: Date?) -> String { d.map { shortCT.string(from: $0) } ?? "" }
    static func weekday(_ d: Date?) -> String { d.map { weekdayCT.string(from: $0) } ?? "" }

    /// "9:30 PM CT" for a game today (Central), "12/29 7:00 PM CT" for any other day.
    static func compactTime(_ d: Date?) -> String {
        guard let d else { return "" }
        let today = monthDayCT.string(from: Date()) == monthDayCT.string(from: d)
        return (today ? timeCT.string(from: d) : shortCT.string(from: d)) + " CT"
    }

    /// Game logs only carry "12/27", so the year comes from where that month falls in the season.
    static func seasonDate(_ meta: String, sport: String, now: Date = Date()) -> Date? {
        let md = (meta.split(separator: "|").first ?? "").split(separator: "/").compactMap { Int($0) }
        guard md.count == 2 else { return nil }
        let cal = Calendar(identifier: .gregorian)
        let c = cal.dateComponents([.year, .month], from: now)
        guard let y = c.year, let m = c.month else { return nil }
        let year: Int
        if sport == "WNBA" {
            year = m < 3 ? y - 1 : y
        } else {
            let start = m >= 8 ? y : y - 1
            year = md[0] >= 8 ? start : start + 1
        }
        return cal.date(from: DateComponents(year: year, month: md[0], day: md[1]))
    }

    /// "26-27" for leagues that span two years, "2026" for the NFL and WNBA. `back` = 1 for last season.
    static func seasonLabel(_ sport: String, back: Int = 0, now: Date = Date()) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: now)
        let y = c.year ?? 2026, m = c.month ?? 1
        if sport == "NFL" || sport == "WNBA" {
            return String((m >= 3 ? y : y - 1) - back)
        }
        let start = (m >= 8 ? y : y - 1) - back
        return String(format: "%02d-%02d", start % 100, (start + 1) % 100)
    }

    /// The year a season starts in, which is the short name the window bar uses for it:
    /// "2026" for 2026-27 and "2025" for the season before.
    static func seasonYear(_ sport: String, back: Int = 0, now: Date = Date()) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: now)
        let y = c.year ?? 2026, m = c.month ?? 1
        if sport == "NFL" || sport == "WNBA" { return String((m >= 3 ? y : y - 1) - back) }
        return String((m >= 8 ? y : y - 1) - back)
    }

    /// 6.5 -> "6.5", 7.0 -> "7"
    static func num(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "–" }
        let r = (v * 100).rounded() / 100
        if r == r.rounded() { return String(Int(r)) }
        var s = String(format: "%.2f", r)
        while s.hasSuffix("0") { s.removeLast() }
        return s
    }

    static func f1(_ v: Double) -> String { String(format: "%.1f", (v * 10).rounded() / 10) }

    static func signed(_ v: Double) -> String { (v > 0 ? "+" : "") + f1(v) }

    static func ordinal(_ n: Int) -> String {
        let mod100 = n % 100
        if (11...13).contains(mod100) { return "\(n)th" }
        switch n % 10 {
        case 1: return "\(n)st"
        case 2: return "\(n)nd"
        case 3: return "\(n)rd"
        default: return "\(n)th"
        }
    }

    static func pct(_ v: Double?) -> String { v.map { "\(Int($0.rounded()))%" } ?? "–" }

    private static let statNames: [String: String] = [
        "defense assisted tackles": "Assisted Tackles", "defense combined tackles": "Combined Tackles",
        "defense interceptions": "Defensive Interceptions", "defense sacks": "Sacks",
        "defense solo tackles": "Solo Tackles", "extra points kicks made": "Extra Points Made",
        "field goals made": "Field Goals Made", "kicking total points": "Kicking Points",
        "passing + rushing yards": "Passing + Rushing Yards", "passing attempts": "Pass Attempts",
        "passing completions": "Pass Completions", "passing interceptions": "Interceptions Thrown",
        "passing longest completion": "Longest Completion", "passing touchdowns": "Passing TDs",
        "passing yards": "Passing Yards", "receiving longest reception": "Longest Reception",
        "receiving receptions": "Receptions", "receiving targets": "Targets", "receiving yards": "Receiving Yards",
        "rushing + receiving yards": "Rushing + Receiving Yards", "rushing attempts": "Rush Attempts",
        "rushing longest rush": "Longest Rush", "rushing yards": "Rushing Yards", "touchdowns": "Touchdowns",
        "face offs won": "Face-Off Wins",
    ]
    private static var prettyCache: [String: String] = [:]

    /// "threePointersMade" -> "Three Pointers Made", "points+assists" -> "Points + Assists"
    static func prettyStat(_ raw: String) -> String {
        if let hit = prettyCache[raw] { return hit }
        var t = raw.replacingOccurrences(of: "_", with: " ")
        t = t.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\s*\\+\\s*", with: " + ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        let out: String
        if let known = statNames[t.lowercased()] {
            out = known
        } else {
            out = t.components(separatedBy: " + ").map { part in
                part.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
            }.joined(separator: " + ")
        }
        prettyCache[raw] = out
        return out
    }

    /// The short, upper-case names used on a player's prop tabs, keyed by the full name in lower case.
    private static let shortNames: [String: String] = [
        // basketball
        "points": "PTS", "rebounds": "REB", "assists": "AST", "three pointers made": "3PTM", "three pointers": "3PTM",
        "steals": "STL", "blocks": "BLK", "turnovers": "TO", "double double": "DD2", "triple double": "TD3",
        "fantasy score": "FS", "field goals made": "FGM", "free throws made": "FTM", "offensive rebounds": "OREB",
        "defensive rebounds": "DREB", "minutes": "MIN",
        // football
        "passing yards": "PASS YDS", "passing tds": "PASS TD", "pass completions": "COMP", "pass attempts": "PASS ATT",
        "interceptions thrown": "INT", "longest completion": "LONG COMP", "rushing yards": "RUSH YDS",
        "rush attempts": "RUSH ATT", "longest rush": "LONG RUSH", "receiving yards": "REC YDS", "receptions": "REC",
        "longest reception": "LONG REC", "touchdowns": "TD", "combined tackles": "TKL", "solo tackles": "SOLO TKL",
        "assisted tackles": "AST TKL", "sacks": "SACK", "defensive interceptions": "DEF INT", "extra points made": "XPM",
        "kicking points": "KICK PTS", "passing + rushing yards": "PASS+RUSH YDS", "rushing + receiving yards": "RUSH+REC YDS",
        // hockey and baseball
        "goals": "G", "shots on goal": "SOG", "shots": "SOG", "saves": "SV", "blocked shots": "BLK SH",
        "power play points": "PPP", "goals against": "GA", "hits": "HITS", "face-off wins": "FOW", "strikeouts": "K", "total bases": "TB",
        "runs": "R", "home runs": "HR", "runs batted in": "RBI", "rbis": "RBI", "stolen bases": "SB", "walks": "BB",
    ]
    private static var shortCache: [String: String] = [:]

    /// "points+rebounds+assists" -> "PTS+REB+AST", "threePointersMade" -> "3PTM". A stat with no short
    /// name of its own keeps its full name, in capitals.
    static func shortStat(_ raw: String) -> String {
        if let hit = shortCache[raw] { return hit }
        let pretty = prettyStat(raw)
        let out: String
        if let whole = shortNames[pretty.lowercased()] {
            out = whole
        } else {
            out = pretty.components(separatedBy: " + ").map { shortNames[$0.lowercased()] ?? $0.uppercased() }.joined(separator: "+")
        }
        shortCache[raw] = out
        return out
    }

    /// "Avery Northcott" -> "A. Northcott". A single name is left as it is.
    static func initialName(_ name: String) -> String {
        let words = name.split(separator: " ").map(String.init)
        guard words.count > 1, let first = words.first?.first else { return name }
        return "\(first). " + words.dropFirst().joined(separator: " ")
    }

    /// Sort rank for the stat chips, most-used props first (same priority list as the web board).
    static func statRank(_ raw: String) -> Int {
        let pri = ["points", "rebounds", "assists", "three pointers", "points + rebounds + assists", "points + assists",
                   "points + rebounds", "rebounds + assists", "passing yards", "passing tds", "rushing yards",
                   "receiving yards", "receptions", "rush attempts", "pass completions", "anytime", "shots on goal",
                   "goals", "saves", "blocks", "steals", "turnovers"]
        let n = prettyStat(raw).lowercased()
        return pri.firstIndex { n == $0 || n.hasPrefix($0) } ?? 999
    }

    private static var nameCache: [String: String] = [:]
    private static let initialPairs: Set<String> = ["aj", "bj", "cj", "dj", "ej", "jb", "jc", "jd", "jj", "jk", "jp", "jt", "kj", "mj", "og", "pj", "rj", "tj"]
    private static let nameSuffixes = ["ii": "II", "iii": "III", "iv": "IV"]

    /// The API stores names in plain title case ("Connor Mcdavid", "Rj Barrett", "De'anthony Melton").
    /// This restores the patterns that are safe to fix by rule, for display only: "Mc" names,
    /// two-letter initials, II/III/IV, and the letter after a hyphen or apostrophe.
    /// Anything else is shown exactly as stored.
    static func playerName(_ raw: String) -> String {
        if let hit = nameCache[raw] { return hit }
        let words = raw.split(separator: " ").map(String.init)
        let out = words.enumerated().map { i, word -> String in
            let lower = word.lowercased()
            if i > 0, let suffix = nameSuffixes[lower] { return suffix }
            if i == 0, initialPairs.contains(lower) { return lower.uppercased() }
            var chars = Array(word)
            // only touch words that are plain title case, so a name the API already got right is left alone
            guard chars.count > 2, chars.dropFirst().allSatisfy({ !$0.isUppercase }) else { return word }
            // a few letters upper-case to more than one character; those are left as they are
            func upper(_ c: Character) -> Character {
                let u = c.uppercased()
                return u.count == 1 ? Character(u) : c
            }
            if lower.hasPrefix("mc"), chars.count > 3, chars[2].isLetter {
                chars[2] = upper(chars[2])
            }
            for j in 1..<(chars.count - 2) where chars[j] == "-" || chars[j] == "'" || chars[j] == "\u{2019}" {
                if chars[j + 1].isLetter, chars[j + 2].isLetter { chars[j + 1] = upper(chars[j + 1]) }
            }
            return String(chars)
        }.joined(separator: " ")
        nameCache[raw] = out
        return out
    }

    /// Shortens long text for a card. It stops at the end of a sentence when one falls in the second
    /// half of the allowance, and otherwise at the last whole word, marked with an ellipsis.
    static func clipped(_ text: String, to limit: Int) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count > limit else { return t }
        let head = String(t.prefix(limit))
        if let stop = head.range(of: ". ", options: .backwards), head.distance(from: head.startIndex, to: stop.lowerBound) >= limit / 2 {
            return String(head[..<stop.upperBound]).trimmingCharacters(in: .whitespaces)
        }
        var cut = head
        if let space = head.lastIndex(of: " "), head.distance(from: head.startIndex, to: space) >= limit / 2 {
            cut = String(head[..<space])
        }
        while let last = cut.last, " ,;:-–—(".contains(last) { cut.removeLast() }
        return cut + "…"
    }

    static func lastName(_ name: String) -> String {
        let skip: Set<String> = ["jr", "sr", "ii", "iii", "iv", "v", "jr.", "sr."]
        let words = name.split(separator: " ").map(String.init).filter { !skip.contains($0.lowercased()) }
        return words.last ?? name
    }

    /// Letters only, lower case: used to match the same player or team across data sources.
    static func norm(_ s: String?) -> String {
        String((s ?? "").lowercased().unicodeScalars.filter { $0.value >= 97 && $0.value <= 122 })
    }

    static func lastToken(_ s: String?) -> String {
        (s ?? "").split(separator: " ").last.map { $0.lowercased() } ?? ""
    }

    static func median(_ a: [Double]) -> Double? {
        guard !a.isEmpty else { return nil }
        let b = a.sorted(), m = b.count / 2
        return b.count % 2 == 1 ? b[m] : (b[m - 1] + b[m]) / 2
    }

    static func mean(_ a: [Double]) -> Double { a.isEmpty ? 0 : a.reduce(0, +) / Double(a.count) }
}
