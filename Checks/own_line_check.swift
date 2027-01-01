import Foundation

// Command-line check of the rules of a tab of the user's own (PropsBag/OwnLine.swift): hockey's hits, blocked shots
// and face-off wins, which have game logs but almost no sportsbook lines. It holds the cases of the website's
// tests/hockey_stats_page_test.mjs (part 1), with the same inputs and the same expected results. It prints one line
// per failure and "N passed, M failed", and exits non-zero on a failure.
//   swiftc -O -parse-as-library PropsBag/OwnLine.swift Checks/own_line_check.swift -o /tmp/own_line_check && /tmp/own_line_check

var pass = 0, fail = 0
func eq<T: Equatable>(_ got: T, _ want: T, _ name: String) {
    if got == want { pass += 1 } else { fail += 1; print("FAIL \(name)\n   got  \(got)\n   want \(want)") }
}
func ok(_ c: Bool, _ name: String) { if c { pass += 1 } else { fail += 1; print("FAIL \(name)") } }

@main enum OwnLineCheck {
  static func main() {
    eq(OwnLine.stats, ["hits", "blocks", "faceOffs_won"], "the fixed order: hits, blocks, face-off wins")
    eq(OwnLine.note, "No sportsbook on your plan posts a line for this. Set your own.", "the sentence under the line")

    // ---- the line a tab starts at: the median of his last 20, moved to the next half point ----
    eq(OwnLine.startLine([1, 2, 2, 3]), 2.5, "a whole median goes half a point up (2 -> 2.5)")
    eq(OwnLine.startLine([1, 2]), 1.5, "a median on the half stays (1.5)")
    eq(OwnLine.startLine([0, 0, 0, 1]), 0.5, "never under 0.5 (median 0 -> 0.5)")
    eq(OwnLine.startLine([0, 0, 1, 0, 0]), 0.5, "median 0 of five games -> 0.5")
    eq(OwnLine.startLine([12, 14, 13, 11, 15]), 13.5, "face-off wins: median 13 -> 13.5")
    eq(OwnLine.startLine(Array(repeating: 1.0, count: 20) + Array(repeating: 9.0, count: 30)), 1.5, "only the last 20 games count (newest first)")
    eq(OwnLine.startLine([]), 0.5, "no games: 0.5 (such a tab is never made)")
    eq(OwnLine.startLine([2, 0, 1, 3, 0, 2, 1, 4]), 1.5, "eight games of hits: median 1.5")
    eq(OwnLine.startLine([0, 1, 0, 0, 2, 0, 1, 0]), 0.5, "eight games of blocks: median 0")
    eq(OwnLine.startLine([12, 9, 15, 14, 11, 8, 13, 10]), 11.5, "eight games of face-off wins: median 11.5")

    // ---- the stepper ----
    eq(OwnLine.stepped(1.5, up: true), 2.0, "plus: half a point up")
    eq(OwnLine.stepped(1.5, up: false), 1.0, "minus: half a point down")
    eq(OwnLine.stepped(0.5, up: false), 0.5, "never under 0.5")
    eq(OwnLine.stepped(13.5, up: true), 14.0, "13.5 -> 14")
    ok(!OwnLine.canLower(0.5) && OwnLine.canLower(1.0), "at 0.5 the minus is off, above it the minus is on")
    var line = 0.5
    for _ in 0..<7 { line = OwnLine.stepped(line, up: true) }
    for _ in 0..<3 { line = OwnLine.stepped(line, up: false) }
    eq(line, 2.5, "seven presses up and three down from 0.5: 2.5, with no rounding drift")

    // ---- his games, out of the Game Log answer ----
    let games = ["12/29|@|EDM", "12/27|vs|TOR", "12/26|@|NYR", "12/22|vs|EDM", "12/20|@|BOS"]
    let stats: [String: [Double?]] = ["shots_onGoal": [4, 2, 3, 1, 5], "hits": [2, nil, 1, 3, 0], "blocks": [0, 1, 0, 0, 2], "faceOffs_won": [12, 9, nil, 14, 11], "goals": [0, 0, 1, 0, 0]]
    let hits = OwnLine.games(labels: games, values: stats["hits"])
    eq(hits.map(\.value), [2, 1, 3, 0], "hits: the games with a number")
    eq(hits.map(\.label), [games[0], games[2], games[3], games[4]], "each with its own label")
    eq(OwnLine.games(labels: games, values: stats["faceOffs_won"]).map(\.label), [games[0], games[1], games[3], games[4]], "face-off wins: a game without a number is left out")
    eq(OwnLine.games(labels: games, values: stats["nothing"]).count, 0, "a stat the answer does not have: no games")
    eq(OwnLine.games(labels: games, values: [1, 2, 3, 4, 5, 6, 7]).count, 5, "more numbers than games: only the games count")

    // ---- which of the three get a tab ----
    func count(_ s: [String: [Double?]]) -> (String) -> Int { { OwnLine.games(labels: games, values: s[$0]).count } }
    eq(OwnLine.tabs(sport: "NHL", game: "A @ B", onBoard: ["shots_onGoal", "points"], count: count(stats)), ["hits", "blocks", "faceOffs_won"],
       "a center with all three in his Game Log and none on the board: three tabs of his own")
    eq(OwnLine.tabs(sport: "NHL", game: "A @ B", onBoard: ["shots_onGoal", "blocks"], count: count(stats)), ["hits", "faceOffs_won"],
       "a stat the board has a row for gets no tab of his own (blocks with a DraftKings line)")
    eq(OwnLine.tabs(sport: "NHL", game: "A @ B", onBoard: ["shots_onGoal", "hits"], count: count(stats)), ["blocks", "faceOffs_won"],
       "the list of all his props for this game counts, once it is in")
    let wing: [String: [Double?]] = ["shots_onGoal": [4, 2, 3, 1, 5], "hits": [2, 0, 1, 3, 0], "blocks": [nil, nil, nil, nil, nil]]
    eq(OwnLine.tabs(sport: "NHL", game: "A @ B", onBoard: ["shots_onGoal"], count: count(wing)), ["hits"],
       "a winger or defenseman: no face-off wins in his Game Log, no tab; a stat with no numbers, no tab")
    eq(OwnLine.tabs(sport: "NBA", game: "A @ B", onBoard: ["points"], count: count(stats)), [], "hockey only (basketball has blocks too: no tab of his own there)")
    eq(OwnLine.tabs(sport: "NHL", game: "", onBoard: [], count: count(stats)), [], "a row without a game gets none")

    // ---- where the tabs sit ----
    let board = ["points", "assists", "shots_onGoal", "goals+assists"]
    eq(OwnLine.order(board: board, own: ["hits", "blocks", "faceOffs_won"], sport: "NHL"), board + ["hits", "blocks", "faceOffs_won"],
       "a center: the board's own tabs first, then Hits, Blocks, Face-Off Wins")
    eq(OwnLine.order(board: ["points", "assists", "shots_onGoal", "blocks", "goals+assists"], own: ["hits"], sport: "NHL"), board + ["hits", "blocks"],
       "a defenseman with a blocks line: Hits then Blocks, as on every card; no Face-Off Wins")
    eq(OwnLine.order(board: board, own: [], sport: "NHL"), board, "a Game Log without the three: the tabs as they were")
    eq(OwnLine.order(board: ["points", "rebounds", "blocks", "steals"], own: [], sport: "NBA"), ["points", "rebounds", "blocks", "steals"],
       "basketball's blocks stay where basketball has them")

    // ---- the line he set is kept by player and stat ----
    OwnLine.forgetAll()
    eq(OwnLine.line(player: "Test Center", stat: "hits"), nil, "nothing kept at first")
    OwnLine.keep(3.5, player: "Test Center", stat: "hits")
    eq(OwnLine.line(player: "Test Center", stat: "hits"), 3.5, "the line he set is kept")
    eq(OwnLine.line(player: "Test Center", stat: "blocks"), nil, "by stat")
    eq(OwnLine.line(player: "Someone Else", stat: "hits"), nil, "and by player")

    print("\(pass) passed, \(fail) failed")
    exit(fail == 0 ? 0 : 1)
  }
}
