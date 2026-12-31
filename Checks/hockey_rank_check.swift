import Foundation

// Check of the hockey matchup rank (PropsBoard/HockeyRank.swift): the one function behind the card's Matchup tile
// and the board's DVP and GRADE. Build and run:
//   swiftc -O -parse-as-library PropsBoard/HockeyRank.swift Checks/hockey_rank_check.swift -o /tmp/hockey_rank_check && /tmp/hockey_rank_check
var pass = 0, fail = 0
func eq<T: Equatable>(_ got: T, _ want: T, _ name: String) {
    if got == want { pass += 1 } else { fail += 1; print("FAIL \(name)\n   got  \(got)\n   want \(want)") }
}

@main enum HockeyRankCheck {
    static func main() {
        // positions to groups: LW and RW are wings like L, R and W; an unknown position is a forward
        for (pos, want) in [("C", "C"), ("c", "C"), ("L", "W"), ("R", "W"), ("W", "W"), ("LW", "W"), ("RW", "W"), ("lw", "W"),
                            ("D", "D"), ("d", "D"), ("F", "F"), ("", "F"), ("X", "F"), ("G", "F")] {
            eq(HockeyRank.group(of: pos), want, "group of \(pos)")
        }
        eq(HockeyRank.order("D"), ["D", "ALL"], "order D")
        eq(HockeyRank.order("F"), ["F", "ALL"], "order F")
        eq(HockeyRank.order("C"), ["C", "F", "ALL"], "order C")
        eq(HockeyRank.order("W"), ["W", "F", "ALL"], "order W")

        // a club's table: the group first, then F (not for D), then ALL
        let all: [String: [String: Int]] = [
            "ALL": ["sog": 10, "g": 11, "p": 12, "a": 13],
            "F": ["sog": 20, "g": 21, "p": 22],
            "C": ["sog": 30, "g": 31],
            "D": ["sog": 40],
        ]
        eq(HockeyRank.lookup(all, group: "C", stat: "sog"), 30, "C own group")
        eq(HockeyRank.lookup(all, group: "C", stat: "p"), 22, "C falls to F")
        eq(HockeyRank.lookup(all, group: "C", stat: "a"), 13, "C falls to ALL")
        eq(HockeyRank.lookup(all, group: "W", stat: "g"), 21, "W has no group: F")
        eq(HockeyRank.lookup(all, group: "W", stat: "a"), 13, "W falls to ALL")
        eq(HockeyRank.lookup(all, group: "D", stat: "sog"), 40, "D own group")
        eq(HockeyRank.lookup(all, group: "D", stat: "g"), 11, "D skips F, takes ALL")
        eq(HockeyRank.lookup(all, group: "F", stat: "g"), 21, "F own group")
        eq(HockeyRank.lookup(all, group: "F", stat: "a"), 13, "F falls to ALL")
        eq(HockeyRank.lookup(all, group: "C", stat: "blk"), nil, "no such stat")
        eq(HockeyRank.lookup([String: [String: Int]](), group: "C", stat: "sog"), nil, "empty table")

        print("\(pass) checks passed, \(fail) failed")
        if fail > 0 { exit(1) }
    }
}
