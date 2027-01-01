import Foundation

// MARK: - A tab of the user's own: the rules
// Hockey's hits, blocked shots and face-off wins have game logs but (almost) no sportsbook lines, so the board has no
// row for them (props-board-site/tests/hockey_stats_contract.md). When the open player's Game Log has numbers for one
// of them and the board has no row of it, his card gets a tab for it whose line the user sets.
//
// These are the rules of such tabs that are not drawing. The file imports Foundation only and knows no type of the rest
// of the app, so Checks/own_line_check.swift builds it on its own and runs the cases the website's own test has
// (props-board-site/tests/hockey_stats_page_test.mjs).

enum OwnLine {
    /// the three stats, in the order of their tabs
    static let stats = ["hits", "blocks", "faceOffs_won"]
    /// the sentence under the line
    static let note = "No sportsbook on your plan posts a line for this. Set your own."
    /// the line never goes under `floor`, and moves by `step` a press
    static let floor = 0.5, step = 0.5

    static func median(_ a: [Double]) -> Double? {
        guard !a.isEmpty else { return nil }
        let b = a.sorted(), m = b.count / 2
        return b.count % 2 == 1 ? b[m] : (b[m - 1] + b[m]) / 2
    }

    /// The line such a tab starts at: the median of his last 20 games (newest first). A whole median goes half a point
    /// up (2 becomes 2.5), one on the half stays, and nothing goes under 0.5. The rule of a league without lines.
    static func startLine(_ vals: [Double]) -> Double {
        guard let m = median(Array(vals.prefix(20))) else { return floor }
        let onHalf = (m * 2).rounded() / 2
        return max(floor, onHalf + (m == m.rounded(.down) ? 0.5 : 0))
    }

    /// One press of the plus or the minus.
    static func stepped(_ line: Double, up: Bool) -> Double {
        max(floor, ((line + (up ? step : -step)) * 2).rounded() / 2)
    }

    /// The minus is off when the line is already at the bottom.
    static func canLower(_ line: Double) -> Bool { line > floor }

    /// His games for one stat, out of the Game Log answer: the games that have a number, each with its own label
    /// ("12/27|vs|WSH"), newest first. Nothing more is asked of the server for such a tab.
    static func games(labels: [String], values: [Double?]?) -> [(value: Double, label: String)] {
        guard let values else { return [] }
        return zip(values, labels).compactMap { v, label in v.map { (value: $0, label: label) } }
    }

    /// Which of the three get a tab of his own: hockey only, a prop of a game, a stat the board has no row of, and at
    /// least one game with a number. `count` says how many of his games have a number for a stat.
    static func tabs(sport: String, game: String, onBoard: Set<String>, count: (String) -> Int) -> [String] {
        guard sport == "NHL", !game.isEmpty else { return [] }
        return stats.filter { !onBoard.contains($0) && count($0) > 0 }
    }

    /// The order of the stat tabs. On a hockey card the three come last, in their fixed order, with a sportsbook's
    /// line or with his own: the same place every time. `board` is the board's own stats, already in tab order.
    static func order(board: [String], own: [String], sport: String) -> [String] {
        let tail = sport == "NHL" ? stats.filter { board.contains($0) || own.contains($0) } : []
        return board.filter { !tail.contains($0) } + tail
    }

    // The line the user set, by player and stat, kept while the app is open.
    private static var chosen: [String: Double] = [:]
    static func line(player: String, stat: String) -> Double? { chosen[player + "|" + stat] }
    static func keep(_ line: Double, player: String, stat: String) { chosen[player + "|" + stat] = line }
    static func forgetAll() { chosen = [:] }
}
