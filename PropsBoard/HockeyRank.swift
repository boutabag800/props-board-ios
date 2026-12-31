import Foundation

// MARK: - The hockey matchup rank
// ONE place decides how a position becomes a group and which table entry a stat is ranked by. The card's Matchup
// tile and the board's DVP and GRADE both call it, so a row and its card always give the same rank. It reads
// nothing but its arguments, so Checks/hockey_rank_check.swift compiles it alone.

enum HockeyRank {
    /// The group a position plays in: C is "C"; L, R, LW, RW and W are "W"; D is "D"; anything else is "F".
    static func group(of pos: String) -> String {
        switch pos.uppercased() {
        case "D": return "D"
        case "C": return "C"
        case "L", "R", "W", "LW", "RW": return "W"
        default: return "F"
        }
    }

    /// The groups to look in, in order: the group itself, then "F" (not for defensemen), then "ALL".
    static func order(_ group: String) -> [String] {
        group == "D" ? ["D", "ALL"] : group == "F" ? ["F", "ALL"] : [group, "F", "ALL"]
    }

    /// The entry of a club's "all games" table (group -> stat -> entry) for a group and a stat key ("sog", "g", "p", ...),
    /// from the first group in `order` that has the stat.
    static func lookup<Entry>(_ all: [String: [String: Entry]], group: String, stat: String) -> Entry? {
        for g in order(group) {
            if let e = all[g]?[stat] { return e }
        }
        return nil
    }
}
