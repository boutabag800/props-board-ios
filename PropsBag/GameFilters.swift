import Foundation

// MARK: - Filter By: the rules
// The filters of a player's card for the pro leagues (NBA, WNBA, NFL, NHL): which of his past games stay in the sample
// when a filter is switched on. Everything here is plain arithmetic on facts about a game; it reads nothing but its
// arguments and imports Foundation only, so Checks/game_filters_check.swift builds it on its own. The contract is
// props-board-site/tests/filters_contract.md; the website's card follows the same rules.

/// One past game of the card's player, and everything a filter can ask about it. A fact the app does not have for a
/// game is nil (or empty), and a filter that needs it then leaves the game out: a filter never guesses.
struct GameFact: Equatable {
    /// the game as the game log names it: "12/27|vs|WSH"
    let tag: String
    /// what he did in this prop's stat
    let value: Double
    let away: Bool
    let opp: String
    /// whole days off before this game: 0 is the second night of a back-to-back
    var rest: Int?
    /// whether his team won, and by how many (always 1 or more), when the app has the score
    var won: Bool?
    var margin: Int?
    /// the opponent's league rank in what it allows to his position in this stat (1 allows the fewest)
    var dvp: Int?
    /// the same against every position together
    var def: Int?
    /// his other numbers that game, by stat name
    var stats: [String: Double] = [:]
    /// teammates who played in it, when `matesKnown`
    var mates: Set<String> = []
    var matesKnown = false
}

/// A named run of whole numbers a game can fall in: so many days of rest, a win by so many points.
struct FilterBucket: Equatable, Identifiable {
    let id: String
    let title: String
    let range: ClosedRange<Int>
}

enum FilterRules {
    static let basketball: Set<String> = ["NBA", "WNBA"]

    /// The leagues whose cards have these filters.
    static func covers(_ sport: String) -> Bool { basketball.contains(sport) || sport == "NFL" || sport == "NHL" }

    /// Days of rest, grouped the way each league's calendar runs. Football plays weekly, so its groups are weeks.
    static func restBuckets(_ sport: String) -> [FilterBucket] {
        if sport == "NFL" {
            return [FilterBucket(id: "short", title: "Short Week", range: 0...4),
                    FilterBucket(id: "week", title: "Normal Week", range: 5...7),
                    FilterBucket(id: "long", title: "Long Rest", range: 8...400)]
        }
        return [FilterBucket(id: "0", title: "Back-To-Back", range: 0...0),
                FilterBucket(id: "1", title: "1 Day", range: 1...1),
                FilterBucket(id: "2", title: "2 Days", range: 2...2),
                FilterBucket(id: "3", title: "3+ Days", range: 3...400)]
    }

    /// How much a game was won or lost by. Hockey is counted in goals, the others in points.
    static func marginBuckets(_ sport: String) -> [FilterBucket] {
        if sport == "NHL" {
            return [FilterBucket(id: "1", title: "By 1", range: 1...1),
                    FilterBucket(id: "2", title: "By 2+", range: 2...99),
                    FilterBucket(id: "3", title: "By 3+", range: 3...99)]
        }
        return [FilterBucket(id: "lt5", title: "By <5", range: 1...4),
                FilterBucket(id: "5", title: "By 5+", range: 5...999),
                FilterBucket(id: "10", title: "By 10+", range: 10...999),
                FilterBucket(id: "15", title: "By 15+", range: 15...999),
                FilterBucket(id: "20", title: "By 20+", range: 20...999)]
    }

    /// The bucket a number falls in: the first one that holds it.
    static func bucket(_ value: Int, in buckets: [FilterBucket]) -> FilterBucket? {
        buckets.first { $0.range.contains(value) }
    }

    /// A third of a ranking of `count` teams: 0 the strongest defenses (ranks 1 up), 1 the middle, 2 the weakest.
    /// The thirds share no rank and leave none out; with a count that does not divide by three the middle is the
    /// larger one.
    static func third(_ which: Int, of count: Int) -> ClosedRange<Int> {
        let n = max(count, 3), a = n / 3, b = n - n / 3
        switch which {
        case 0: return 1...a
        case 1: return (a + 1)...b
        default: return (b + 1)...n
        }
    }

    /// Which third a rank is in (0, 1 or 2).
    static func thirdIndex(rank: Int, of count: Int) -> Int {
        (0...2).first { third($0, of: count).contains(rank) } ?? 2
    }

    /// The better half of a ranking (the defenses that allow less), or the other one.
    static func half(good: Bool, of count: Int) -> ClosedRange<Int> {
        let n = max(count, 2), a = n / 2
        return good ? 1...a : (a + 1)...n
    }

    /// Days of rest before each game of a list that runs newest first: the days between a game and the one before it,
    /// less one. The oldest game has no game before it, so it has none; so does any game whose date, or the date of
    /// the game before it, is unknown.
    static func rest(dates: [Date?]) -> [Int?] {
        let cal = Calendar(identifier: .gregorian)
        return dates.indices.map { i in
            guard i + 1 < dates.count, let d = dates[i], let before = dates[i + 1] else { return nil }
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: before), to: cal.startOfDay(for: d)).day ?? 0
            return days >= 1 ? days - 1 : nil   // two games on one day, or a list out of order: not a rest
        }
    }

    /// Whether his team won a game and by how many, from the two scores and which side he was on. A tie has no winner.
    static func outcome(awayScore: Int, homeScore: Int, away: Bool) -> (won: Bool, margin: Int)? {
        let mine = away ? awayScore : homeScore, theirs = away ? homeScore : awayScore
        guard mine != theirs, mine >= 0, theirs >= 0 else { return nil }
        return (mine > theirs, abs(mine - theirs))
    }
}

/// What is switched on. Home and Away are not here: the card has had that switch all along.
struct GameFilterSet: Equatable {
    /// only games against these teams
    var opps: Set<String> = []
    /// a rest bucket's id
    var rest = ""
    /// "W" or "L"
    var result = ""
    /// a margin bucket's id; it counts only together with a result
    var margin = ""
    /// only games against a defense ranked in this run against his position
    var dvp: ClosedRange<Int>?
    /// the same for the defense's rank against everybody
    var def: ClosedRange<Int>?
    /// another of his stats, and the least and the most of it a game may have
    var stat = ""
    var statMin: Double?
    var statMax: Double?
    /// teammates who must have played, and who must not have
    var with: Set<String> = []
    var without: Set<String> = []

    /// How many filters are on (a stat with both ends set is one filter, each teammate is one).
    var count: Int {
        var n = opps.isEmpty ? 0 : 1
        if !rest.isEmpty { n += 1 }
        if !result.isEmpty { n += 1 }
        if dvp != nil { n += 1 }
        if def != nil { n += 1 }
        if statOn { n += 1 }
        return n + with.count + without.count
    }

    var isOn: Bool { count > 0 }

    /// The stat filter counts once it names a stat and has at least one end.
    var statOn: Bool { !stat.isEmpty && (statMin != nil || statMax != nil) }

    func keeps(_ g: GameFact, sport: String) -> Bool {
        if !opps.isEmpty, !opps.contains(g.opp) { return false }
        if !rest.isEmpty {
            guard let days = g.rest, let b = FilterRules.restBuckets(sport).first(where: { $0.id == rest }), b.range.contains(days) else { return false }
        }
        if !result.isEmpty {
            guard let won = g.won, won == (result == "W") else { return false }
            if !margin.isEmpty {
                guard let m = g.margin, let b = FilterRules.marginBuckets(sport).first(where: { $0.id == margin }), b.range.contains(m) else { return false }
            }
        }
        if let r = dvp {
            guard let rank = g.dvp, r.contains(rank) else { return false }
        }
        if let r = def {
            guard let rank = g.def, r.contains(rank) else { return false }
        }
        if statOn {
            guard let v = g.stats[stat] else { return false }
            if let lo = statMin, v < lo { return false }
            if let hi = statMax, v > hi { return false }
        }
        if !with.isEmpty || !without.isEmpty {
            guard g.matesKnown else { return false }
            if !with.isSubset(of: g.mates) { return false }
            if !without.isDisjoint(with: g.mates) { return false }
        }
        return true
    }

    /// Turning a rank filter on or off by its third; a different third replaces the one that was on.
    static func toggled(_ current: ClosedRange<Int>?, third which: Int, of count: Int) -> ClosedRange<Int>? {
        let want = FilterRules.third(which, of: count)
        return current == want ? nil : want
    }
}
