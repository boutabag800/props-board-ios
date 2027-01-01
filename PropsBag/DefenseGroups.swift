import Foundation

/// What the defense-vs-position tables mean for one sport: the position groups, their words, each group's three
/// main stats (the "overall" grade) and each group's rows on the Key Defense card. One place, used by every card
/// that grades a matchup, so basketball and football are graded by the same code.
struct DefenseSpec {
    struct Row { let key: String; let label: String }

    /// table keys, in tab order
    let tabOrder: [String]
    /// group key -> its plural word ("G" -> "guards")
    let words: [String: String]
    /// the three stats that make a group's overall grade
    let mainStats: [String: [String]]
    /// the stats the table ranks, as the prop board names them
    let statKeys: Set<String>
    /// a Key Defense row per stat, in order; the same for every group unless `groupRows` has the group
    let rows: [Row]
    let groupRows: [String: [Row]]
    /// true when the card also has an Overall tab (basketball has a team table, football does not)
    let hasOverall: Bool
    /// lower-case names of stats for the sentence under the grade
    let sentenceNames: [String: String]
    /// a combined stat's parts, for the rows an own prop marks
    let combos: [String: [String]]

    func word(_ group: String) -> String { words[group] ?? group }
    func rows(for group: String) -> [Row] { groupRows[group] ?? rows }
    func parts(_ stat: String) -> [String] { combos[stat] ?? stat.split(separator: "+").map(String.init) }

    /// "points, rebounds and assists"
    func mainList(_ group: String) -> String {
        let names = (mainStats[group] ?? []).map { sentenceNames[$0] ?? $0.lowercased() }
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
    }
}

enum DefenseGroups {
    private static func rows(_ keys: [String]) -> [DefenseSpec.Row] { keys.map { DefenseSpec.Row(key: $0, label: Fmt.prettyStat($0)) } }

    static let basketball = DefenseSpec(
        tabOrder: ["PG", "SG", "G", "SF", "PF", "F", "C"],
        words: ["G": "guards", "F": "forwards", "C": "centers", "PG": "point guards", "SG": "shooting guards",
                "SF": "small forwards", "PF": "power forwards"],
        mainStats: ["G": ["points", "rebounds", "assists"], "F": ["points", "rebounds", "assists"], "C": ["points", "rebounds", "assists"]],
        statKeys: ["points", "rebounds", "assists", "threePointersMade", "steals", "blocks"],
        rows: [DefenseSpec.Row(key: "points", label: "Points"), DefenseSpec.Row(key: "rebounds", label: "Rebounds"),
               DefenseSpec.Row(key: "assists", label: "Assists"), DefenseSpec.Row(key: "threePointersMade", label: "Three Pointers Made"),
               DefenseSpec.Row(key: "steals", label: "Steals"), DefenseSpec.Row(key: "blocks", label: "Blocks")],
        groupRows: [:], hasOverall: true, sentenceNames: [:], combos: [:])

    static let football = DefenseSpec(
        tabOrder: ["QB", "RB", "WR", "TE"],
        words: ["QB": "quarterbacks", "RB": "running backs", "WR": "wide receivers", "TE": "tight ends"],
        mainStats: ["QB": ["passing_yards", "passing_touchdowns", "rushing_yards"],
                    "RB": ["rushing_yards", "receiving_yards", "touchdowns"],
                    "WR": ["receiving_yards", "receiving_receptions", "touchdowns"],
                    "TE": ["receiving_yards", "receiving_receptions", "touchdowns"]],
        statKeys: ["passing_yards", "passing_attempts", "passing_completions", "passing_touchdowns", "passing_interceptions",
                   "rushing_yards", "rushing_attempts", "receiving_yards", "receiving_receptions", "receiving_targets",
                   "touchdowns", "rushing+receiving_yards", "passing+rushing_yards"],
        rows: [],
        groupRows: ["QB": rows(["passing_yards", "passing_attempts", "passing_completions", "passing_touchdowns", "passing_interceptions", "rushing_yards"]),
                    "RB": rows(["rushing_yards", "rushing_attempts", "receiving_receptions", "receiving_yards", "touchdowns"]),
                    "WR": rows(["receiving_yards", "receiving_receptions", "receiving_targets", "touchdowns"]),
                    "TE": rows(["receiving_yards", "receiving_receptions", "receiving_targets", "touchdowns"])],
        hasOverall: false,
        sentenceNames: ["passing_yards": "passing yards", "passing_touchdowns": "passing touchdowns", "rushing_yards": "rushing yards",
                        "receiving_yards": "receiving yards", "receiving_receptions": "receptions", "touchdowns": "touchdowns"],
        combos: ["rushing+receiving_yards": ["rushing_yards", "receiving_yards"], "passing+rushing_yards": ["passing_yards", "rushing_yards"]])

    /// nil for a sport the defense tables do not cover
    static func spec(_ sport: String) -> DefenseSpec? {
        switch sport {
        case "NBA": return basketball
        case "NFL": return football
        default: return nil
        }
    }

    /// A football roster position as the table's group: QB; RB or FB as RB; WR; TE; anything else none.
    static func footballGroup(fromRoster pos: String) -> String? {
        switch pos.uppercased() {
        case "QB": return "QB"
        case "RB", "FB", "HB": return "RB"
        case "WR", "LWR", "RWR", "SWR": return "WR"
        case "TE": return "TE"
        default: return nil
        }
    }
}

/// The defense tables' `names` maps, readable from anywhere (a prop works out its opponent's key off the main actor).
final class DefenseNames: @unchecked Sendable {
    static let shared = DefenseNames()
    private let lock = NSLock()
    private var maps: [String: [String: String]] = [:]

    func set(_ sport: String, _ map: [String: String]) { lock.lock(); maps[sport] = map; lock.unlock() }
    func clear() { lock.lock(); maps = [:]; lock.unlock() }

    /// The team key for a name ("rams", "losangelesrams"), trying the name with and without digits ("49ers").
    func key(_ sport: String, _ name: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard let map = maps[sport] else { return nil }
        let lower = name.lowercased()
        let alnum = String(lower.unicodeScalars.filter { ($0.value >= 97 && $0.value <= 122) || ($0.value >= 48 && $0.value <= 57) })
        return map[alnum] ?? map[Fmt.norm(name)]
    }
}
