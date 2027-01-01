// Checks PropsBag/GameFilters.swift (the rules of Filter By) on its own, away from the app.
//   swiftc -O -parse-as-library PropsBag/GameFilters.swift Checks/game_filters_check.swift -o /tmp/game_filters_check && /tmp/game_filters_check
import Foundation

var passed = 0, failed = 0
func ok(_ c: Bool, _ what: String) { if c { passed += 1 } else { failed += 1; print("FAILED: " + what) } }

@main enum GameFiltersCheck {
    static func main() {
        // ---- thirds and halves of a ranking ----
        for n in [30, 31, 32, 12] {
            let t = (0...2).map { FilterRules.third($0, of: n) }
            ok(t[0].lowerBound == 1 && t[2].upperBound == n, "thirds of \(n) start at 1 and end at \(n)")
            ok(t[0].upperBound + 1 == t[1].lowerBound && t[1].upperBound + 1 == t[2].lowerBound, "thirds of \(n) share no rank and skip none")
            ok((1...n).allSatisfy { r in t.filter { $0.contains(r) }.count == 1 }, "every rank of \(n) is in exactly one third")
            ok((1...n).allSatisfy { FilterRules.third(FilterRules.thirdIndex(rank: $0, of: n), of: n).contains($0) }, "thirdIndex agrees with third for \(n)")
            let g = FilterRules.half(good: true, of: n), b = FilterRules.half(good: false, of: n)
            ok(g.lowerBound == 1 && g.upperBound + 1 == b.lowerBound && b.upperBound == n, "halves of \(n)")
        }
        ok(FilterRules.third(0, of: 30) == 1...10 && FilterRules.third(1, of: 30) == 11...20 && FilterRules.third(2, of: 30) == 21...30, "thirds of 30 are 1-10, 11-20, 21-30")
        ok(FilterRules.third(0, of: 32) == 1...10 && FilterRules.third(1, of: 32) == 11...22 && FilterRules.third(2, of: 32) == 23...32, "thirds of 32 are 1-10, 11-22, 23-32")
        ok(FilterRules.thirdIndex(rank: 24, of: 32) == 2 && FilterRules.thirdIndex(rank: 16, of: 32) == 1 && FilterRules.thirdIndex(rank: 3, of: 30) == 0, "a rank's third")

        // ---- rest ----
        let cal = Calendar(identifier: .gregorian)
        func day(_ m: Int, _ d: Int, _ y: Int = 2026) -> Date? { cal.date(from: DateComponents(year: y, month: m, day: d)) }
        let rest = FilterRules.rest(dates: [day(12, 30), day(12, 29), day(12, 27), day(12, 23), nil, day(12, 20), day(12, 20), day(12, 14)])
        ok(rest.count == 8, "one rest per game")
        ok(rest[0] == 0, "played the night before: 0 days of rest (a back-to-back)")
        ok(rest[1] == 1 && rest[2] == 3, "one day off, three days off")
        ok(rest[3] == nil && rest[4] == nil, "a game with no date, and the game after it, have no rest")
        ok(rest[5] == nil, "two games on one date: not a rest")
        ok(rest[6] == 5 && rest[7] == nil, "the oldest game has no rest")
        ok(FilterRules.rest(dates: []).isEmpty && FilterRules.rest(dates: [day(1, 2)]) == [nil], "empty and single lists")
        ok(FilterRules.rest(dates: [day(1, 2, 2027), day(12, 31, 2026)]) == [1, nil], "across the new year")
        // the buckets
        let nba = FilterRules.restBuckets("NBA"), nfl = FilterRules.restBuckets("NFL")
        ok(nba.map(\.id) == ["0", "1", "2", "3"] && nba.map(\.title) == ["Back-To-Back", "1 Day", "2 Days", "3+ Days"], "basketball and hockey rest groups")
        ok(FilterRules.restBuckets("NHL") == nba, "hockey uses the same groups")
        ok(nfl.map(\.title) == ["Short Week", "Normal Week", "Long Rest"], "football rest groups")
        ok(FilterRules.bucket(3, in: nfl)?.id == "short" && FilterRules.bucket(6, in: nfl)?.id == "week" && FilterRules.bucket(13, in: nfl)?.id == "long", "Thursday after Sunday is a short week (3 days off), Sunday to Sunday a normal one (6), after a bye a long rest (13)")
        ok(FilterRules.bucket(0, in: nba)?.id == "0" && FilterRules.bucket(7, in: nba)?.id == "3", "rest groups of the nightly leagues")
        for s in ["NBA", "NFL", "NHL"] {
            let b = FilterRules.restBuckets(s)
            ok((0...60).allSatisfy { d in b.filter { $0.range.contains(d) }.count == 1 }, s + ": every rest from 0 to 60 days is in exactly one group")
        }

        // ---- wins, losses and margins ----
        ok(FilterRules.outcome(awayScore: 110, homeScore: 102, away: true)! == (true, 8), "away team won by 8")
        ok(FilterRules.outcome(awayScore: 110, homeScore: 102, away: false)! == (false, 8), "home team lost by 8")
        ok(FilterRules.outcome(awayScore: 3, homeScore: 3, away: true) == nil, "a tie has no winner")
        let mb = FilterRules.marginBuckets("NBA"), mh = FilterRules.marginBuckets("NHL")
        ok(mb.map(\.title) == ["By <5", "By 5+", "By 10+", "By 15+", "By 20+"] && FilterRules.marginBuckets("NFL") == mb, "basketball and football margins")
        ok(mh.map(\.title) == ["By 1", "By 2+", "By 3+"], "hockey margins, in goals")
        ok(mb[0].range.contains(4) && !mb[0].range.contains(5) && mb[1].range.contains(5) && mb[1].range.contains(31) && mb[4].range.contains(20) && !mb[4].range.contains(19), "margin edges")

        // ---- which games a set of filters keeps ----
        func fact(_ tag: String, _ v: Double, rest: Int? = nil, won: Bool? = nil, margin: Int? = nil, dvp: Int? = nil, def: Int? = nil, stats: [String: Double] = [:], mates: Set<String>? = nil) -> GameFact {
            let p = tag.split(separator: "|").map(String.init)
            var f = GameFact(tag: tag, value: v, away: p[1] == "@", opp: p[2])
            f.rest = rest; f.won = won; f.margin = margin; f.dvp = dvp; f.def = def; f.stats = stats
            if let mates { f.mates = mates; f.matesKnown = true }
            return f
        }
        let games = [
            fact("12/30|vs|IND", 8, rest: 1, won: true, margin: 12, dvp: 25, def: 28, stats: ["minutes": 34], mates: ["A", "B"]),
            fact("12/28|vs|SAS", 8, rest: 0, won: false, margin: 3, dvp: 4, def: 6, stats: ["minutes": 29], mates: ["A"]),
            fact("12/27|@|PHX", 10, rest: 2, won: true, margin: 4, dvp: 15, def: 11, stats: ["minutes": 36], mates: ["B"]),
            fact("12/23|vs|TOR", 10, rest: 3, won: true, margin: 22, dvp: 30, def: 30, stats: [:], mates: []),
            fact("12/19|@|PHI", 14),                                    // a game the app knows nothing more about
        ]
        func kept(_ f: GameFilterSet, _ sport: String = "NBA") -> [String] { games.filter { f.keeps($0, sport: sport) }.map(\.opp) }
        var f = GameFilterSet()
        ok(!f.isOn && f.count == 0 && kept(f).count == 5, "nothing on: every game stays")
        f = GameFilterSet(); f.opps = ["PHX", "PHI"]
        ok(kept(f) == ["PHX", "PHI"] && f.count == 1, "only those opponents")
        f = GameFilterSet(); f.rest = "0"
        ok(kept(f) == ["SAS"], "back-to-backs only")
        f.rest = "3"
        ok(kept(f) == ["TOR"], "three or more days of rest; a game with no rest known is left out")
        f = GameFilterSet(); f.result = "W"
        ok(kept(f) == ["IND", "PHX", "TOR"], "wins; a game with no score known is left out")
        f.margin = "lt5"
        ok(kept(f) == ["PHX"] && f.count == 1, "wins by fewer than 5 (the margin is part of the result filter)")
        f.margin = "10"
        ok(kept(f) == ["IND", "TOR"], "wins by 10 or more")
        f.result = "L"; f.margin = ""
        ok(kept(f) == ["SAS"], "losses")
        f = GameFilterSet(); f.margin = "20"
        ok(kept(f).count == 5 && !f.isOn, "a margin without a result is not a filter")
        f = GameFilterSet(); f.dvp = FilterRules.third(2, of: 30)
        ok(kept(f) == ["IND", "TOR"], "the weakest third of defenses against his position")
        f.dvp = 1...10
        ok(kept(f) == ["SAS"], "the strongest ten")
        f = GameFilterSet(); f.def = 10...12
        ok(kept(f) == ["PHX"], "a run of overall defense ranks")
        f = GameFilterSet(); f.stat = "minutes"
        ok(!f.isOn && kept(f).count == 5, "a stat with no end set is not a filter yet")
        f.statMin = 30
        ok(kept(f) == ["IND", "PHX"] && f.count == 1, "at least 30 minutes; a game with no minutes on file is left out")
        f.statMax = 35
        ok(kept(f) == ["IND"], "between 30 and 35 minutes")
        f.statMin = nil
        ok(kept(f) == ["IND", "SAS"], "at most 35 minutes")
        f = GameFilterSet(); f.with = ["A"]
        ok(kept(f) == ["IND", "SAS"], "with teammate A; a game whose lineup is unknown is left out")
        f.without = ["B"]
        ok(kept(f) == ["SAS"] && f.count == 2, "with A and without B")
        f = GameFilterSet(); f.without = ["A", "B"]
        ok(kept(f) == ["TOR"], "without both")
        f = GameFilterSet(); f.result = "W"; f.dvp = 11...30; f.stat = "minutes"; f.statMin = 30
        ok(kept(f) == ["IND", "PHX"] && f.count == 3, "filters add up: each game has to pass every one")
        // football rest groups in use
        let fb = [fact("12/25|@|CIN", 1, rest: 3), fact("12/21|vs|PIT", 0, rest: 6), fact("12/7|vs|CLE", 2, rest: 13)]
        var w = GameFilterSet(); w.rest = "short"
        ok(fb.filter { w.keeps($0, sport: "NFL") }.map(\.opp) == ["CIN"], "football: short week")
        w.rest = "long"
        ok(fb.filter { w.keeps($0, sport: "NFL") }.map(\.opp) == ["CLE"], "football: long rest")
        w.rest = "0"
        ok(fb.filter { w.keeps($0, sport: "NFL") }.isEmpty, "a rest group of another league keeps nothing")
        // the rank chips
        ok(GameFilterSet.toggled(nil, third: 2, of: 30) == 21...30 && GameFilterSet.toggled(21...30, third: 2, of: 30) == nil && GameFilterSet.toggled(21...30, third: 0, of: 30) == 1...10, "a rank chip turns its third on, off, or swaps it")
        ok(FilterRules.covers("NBA") && FilterRules.covers("NHL") && FilterRules.covers("NFL") && FilterRules.covers("WNBA") && !FilterRules.covers("NCAAB") && !FilterRules.covers("UCL"), "which leagues have these filters")

        print(failed == 0 ? "all \(passed) checks passed" : "\(failed) FAILED, \(passed) passed")
        exit(failed == 0 ? 0 : 1)
    }
}
