import Foundation

// Command-line check of the position-rank math (PropsBag/PosRankMath.swift): the cases of the website's
// tests/posrank_test.mjs, with the same inputs and the same expected results. It prints one line per failure
// and "N passed, M failed", and exits non-zero on a failure. Build and run: see README.md. (It is built with
// -parse-as-library, so the checks sit in one @main function.)

var pass = 0, fail = 0
func eq<T: Equatable>(_ got: T, _ want: T, _ name: String) {
    if got == want { pass += 1 } else { fail += 1; print("FAIL \(name)\n   got  \(got)\n   want \(want)") }
}

@main enum PosRankMathCheck {
  static func main() {
    func P(_ id: Int, _ n: String, _ t: String, _ gp: Int, _ s: [Double], l5: [Double]? = nil, l10: [Double]? = nil, l20: [Double]? = nil, pg: Int? = nil, p: [Double]? = nil) -> PRPlayer {
        PRPlayer(id: id, n: n, t: t, gp: gp, s: s, l5: l5, l10: l10, l20: l20, pg: pg, p: p)
    }
    let cuts = ["l5": 5, "l10": 10, "l20": 20, "s": 20, "p": 41]

    // ---- a small table: stats sog, hit ----
    let T = PRTable(pos: "L", stats: ["sog", "hit"], min: cuts, pl: [
        P(1, "Al Wing", "AAA", 39, [80, 111], l5: [10, 19], l10: [22, 31], l20: [40, 60], pg: 82, p: [150, 247]),
        P(2, "Bo Wing", "BBB", 34, [70, 166], l5: [12, 24], l10: [20, 48], l20: [44, 89], pg: 72, p: [100, 339]),
        P(3, "Cy Wing", "CCC", 30, [60, 90], l5: [9, 24], l10: [20, 31], pg: 40, p: [80, 200]),      // no l20; 40 games last season is one short
        P(4, "Di Wing", "DDD", 6, [9, 30], l5: [8, 19]),                                              // six games: only the last five
        P(5, "Ed Wing", "EEE", 4, [3, 20]),                                                           // four games: a season total that does not qualify
        P(6, "Éa Wing", "FFF", 20, [40, 60], l5: [10, 19], l10: [22, 30], l20: [40, 60]),             // exactly at the season's cut; did not play last season
        P(7, "Fy Wing", "AAA", 19, [38, 100], l5: [0, 0], l10: [1, 2]),                               // one game short of the season's cut
    ])
    func names(_ list: [PREntry]) -> [String] { list.map { "\($0.rank) \($0.player.n) \(Int($0.tot))/\($0.n)" } }

    eq(PRRange.allCases.map(\.rawValue), ["l5", "l10", "l20", "s", "p"], "the ranges, in the order the page shows them")
    func cell(_ t: PRTable, _ r: PRPlayer, _ k: PRRange, _ si: Int) -> [Double]? { prCell(t, r, k, si).map { [Double($0.n), $0.tot] } }
    eq(cell(T, T.pl[0], .l5, 1), [5, 19], "last five: five games and their total")
    eq(cell(T, T.pl[2], .l20, 1), nil, "no last twenty for a player without one")
    eq(cell(T, T.pl[0], .s, 0), [39, 80], "this season: his games and total")
    eq(cell(T, T.pl[6], .s, 0), nil, "one game short of the season's cut")
    eq(cell(T, T.pl[5], .s, 0), [20, 40], "exactly at the cut counts")
    eq(cell(T, T.pl[2], .p, 0), nil, "last season: one game short")
    eq(cell(T, T.pl[5], .p, 0), nil, "did not play last season")
    // "an unknown range is nobody's": a range outside the five cannot be written in Swift, so an unknown stat stands for it
    eq(prRank(T, .l5, "zz").count, 0, "an unknown range or stat is nobody's")
    eq(cell(PRTable(stats: ["sog"], pl: []), PRPlayer(id: 1, n: "x", gp: 3, s: [6]), .s, 0), [3, 6], "a table without its own cuts counts everyone who played")

    eq(names(prRank(T, .l5, "hit")), ["1 Bo Wing 24/5", "1 Cy Wing 24/5", "3 Al Wing 19/5", "3 Di Wing 19/5", "3 Éa Wing 19/5", "6 Fy Wing 0/5"],
       "last five hits: equal averages share a rank, the next rank skips, ties stand in name order, a zero average is still ranked")
    eq(names(prRank(T, .l10, "hit")), ["1 Bo Wing 48/10", "2 Al Wing 31/10", "2 Cy Wing 31/10", "4 Éa Wing 30/10", "5 Fy Wing 2/10"], "last ten")
    eq(names(prRank(T, .l20, "hit")), ["1 Bo Wing 89/20", "2 Al Wing 60/20", "2 Éa Wing 60/20"], "last twenty: only those with twenty games")
    eq(names(prRank(T, .s, "hit")), ["1 Bo Wing 166/34", "2 Cy Wing 90/30", "2 Éa Wing 60/20", "4 Al Wing 111/39"],
       "this season: 90 in 30 games and 60 in 20 are the same average exactly, so they share a rank; players short of the cut are out")
    eq(names(prRank(T, .p, "hit")), ["1 Bo Wing 339/72", "2 Al Wing 247/82"], "last season")
    eq(names(prRank(T, .l5, "sog")), ["1 Bo Wing 12/5", "2 Al Wing 10/5", "2 Éa Wing 10/5", "4 Cy Wing 9/5", "5 Di Wing 8/5", "6 Fy Wing 0/5"], "another stat ranks on its own totals")
    eq(names(prRank(T, .l5, "sv")), [], "a stat the table does not hold ranks nobody")
    eq([prRank(nil, .l5, "hit").count, prRank(PRTable(stats: ["hit"], pl: []), .l5, "hit").count], [0, 0], "no table, one without players: nobody")
    // close averages are never called a tie: 3.48 against 3.4795
    let close = PRTable(stats: ["hit"], min: ["s": 1], pl: [P(1, "A", "X", 100, [348]), P(2, "B", "X", 10000, [34795]), P(3, "C", "X", 50, [174])])
    eq(names(prRank(close, .s, "hit")), ["1 A 348/100", "1 C 174/50", "3 B 34795/10000"], "averages that only look alike after rounding keep their own ranks; truly equal ones share")
    let rows = prRank(T, .s, "hit")
    eq(rows.map { ($0.avg * 1000).rounded() / 1000 }, [4.882, 3, 3, 2.846], "each entry carries its average")
    // broken rows are skipped without an error: a null, a player with a list that holds text, a fine one. Read from JSON, as it arrives.
    let junkJSON = #"{"stats":["hit"],"min":{"l5":5},"pl":[null,{"id":9,"n":"No Numbers","l5":["x"]},{"id":8,"n":"Fine","l5":[5]},{"n":"No Id","l5":[7]}],"extra":{"unknown":true}}"#
    if let junk = try? JSONDecoder().decode(PRTable.self, from: Data(junkJSON.utf8)) {
        eq(names(prRank(junk, .l5, "hit")), ["1 Fine 5/5"], "broken rows are skipped without an error")
    } else { fail += 1; print("FAIL a table with broken rows and unknown fields must still read") }
    eq((try? JSONDecoder().decode(PRTable.self, from: Data(#"{"stats":["hit"]}"#.utf8))) == nil, true, "a table with no list of players is not a table")
    eq((try? JSONDecoder().decode(PRTable.self, from: Data(#"{"pl":[]}"#.utf8))) == nil, true, "a table with no list of stats is not a table")
    let wide = try? JSONDecoder().decode(PRTable.self, from: Data(#"{"sp":"NHL","pos":"G","sid":20262027,"stats":["sv","ga","sa"],"min":{"l5":5,"s":3.0},"pl":[{"id":1,"n":"G One","t":"NYI","hs":"","gp":4,"s":[100,10,110],"mystery":1}],"al":{"1":["gone"]},"dvp":{"NYI":[1,null,30]},"up":[["2026-12-30T21:00:00Z","WSH","NYI"],null,["x"]]}"#.utf8))
    eq(wide?.sid, "20262027", "a season id given as a number reads as text")
    eq(wide?.min["s"], 3, "a cut given as 3.0 reads as 3")
    eq(wide?.dvp["NYI"] ?? [], [1, nil, 30], "a club's ranks, with a missing one")
    eq(wide?.up.count, 1, "a game list with a null and a short entry keeps only the whole game")
    eq(wide?.al["1"] ?? [], ["gone"], "the board's spellings")

    // ---- averages as text ----
    eq([3.8, 0.566, 0.9, 4, 9.994, 9.996, 10, 26.83, 26.85, 0, 1.005].map(prAvg), ["3.80", "0.57", "0.90", "4.00", "9.99", "10.0", "10.0", "26.8", "26.9", "0.00", "1.01"], "two decimals under ten, one from ten up")
    eq([Double.nan, Double.infinity].map(prAvg), ["–", "–"], "no number, a dash")

    // ---- odds ----
    eq(prBestOdds("fanduel|-146/+112,draftkings|-150/+120"), -146, "the best Over price among the books: -146 pays more than -150")
    eq(prBestOdds("fanduel|-146/+112,draftkings|+105/-125,espnbet|-110/-110"), 105, "a plus price beats any minus price")
    eq(prBestOdds("fanduel|+250/-320,draftkings|+270/-340"), 270, "the bigger plus price")
    eq(prBestOdds("espnbet|-150"), -150, "a book with only one side")
    eq([prBestOdds(""), prBestOdds(nil), prBestOdds("fanduel|/+110"), prBestOdds("fanduel|abc/+110")], [nil, nil, nil, nil], "no Over price anywhere: none")
    eq([prPriceText(-146), prPriceText(105), prPriceText(nil), prPriceText(-110.4)], ["\u{2212}146", "+105", "–", "\u{2212}110"], "a price is written with its sign")

    // ---- the board's lines ----
    func L(_ player: String, _ team: String, _ stat: String, _ line: Double?, main: Bool = true) -> PRRow {
        PRRow(player: player, team: team, stat: stat, line: line, isMain: main, books: "fanduel|-120/+100", game: "Aaa Club @ Bbb Club")
    }
    let lines = prLineMap([
        L("Al Wing", "AAA", "points", 2.5, main: false), L("Al Wing", "AAA", "goals+assists", 0.5), L("Al Wing", "AAA", "points", 1.5), L("Only Alt", "AAA", "points", 3.5, main: false),
        L("Bo Wing", "BBB", "goals+assists", 0.5), L("Cy Wing", "CCC", "assists", 0.5), L("Ea Wing", "FFF", "Points", 0.5), L("Di Wing", "DDD", "points", nil),
        L("", "AAA", "points", 0.5), L("Twin Name", "AAA", "points", 0.5), L("Twin Name", "BBB", "points", 1.5),
    ], names: ["points", "goals+assists"])
    eq(lines.keys.sorted(), ["alwing", "bowing", "eawing", "twinname"], "lines by folded name: other stats, rows without a line and rows without a name are left out")
    eq((lines["alwing"] ?? []).map { "\($0.row.stat) \($0.row.line ?? -1) \($0.pri)" }, ["points 1.5 0"], "the board's preferred name for the stat wins, and an alternate line never does, even when it is listed first")
    eq(lines["onlyalt"] == nil, true, "a player with nothing but an alternate line has no line")
    eq((lines["bowing"] ?? []).map { $0.row.stat }, ["goals+assists"], "the second name is used when it is all there is")
    eq((lines["eawing"] ?? []).count, 1, "the stat's name is matched whatever its case")
    eq((lines["twinname"] ?? []).map { $0.row.team }, ["AAA", "BBB"], "two players under one name are kept apart by club")
    eq(prLineMap([], names: ["points"]).isEmpty, true, "no rows, no lines")

    let clubs = ["AAA": "AAA", "BBB": "BBB", "CCC": "CCC", "FFF": "FFF", "LA": "LAK"]
    let club: (String) -> String? = { clubs[$0] }
    var TJ = T
    TJ.pl += [P(8, "Twin Name", "BBB", 30, [1, 1]), P(9, "Mitchell Marner", "LAK", 30, [1, 1]), P(10, "Old Club", "AAA", 30, [1, 1]), P(11, "Unknown Club", "AAA", 30, [1, 1]), P(12, "Solo Twin", "AAA", 30, [1, 1])]
    TJ.al = ["9": ["mitchmarner"]]
    let more = prLineMap([L("Al Wing", "AAA", "points", 1.5), L("Twin Name", "AAA", "points", 0.5), L("Twin Name", "BBB", "points", 1.5), L("Mitch Marner", "LA", "points", 0.5),
        L("Old Club", "BBB", "points", 0.5), L("Unknown Club", "ZZZ", "points", 0.5), L("Solo Twin", "", "points", 0.5), L("Éa Wing", "FFF", "points", 2.5), L("Nobody Here", "AAA", "points", 0.5)], names: ["points"])
    let J = prJoin(TJ, more, club: club)
    eq(J.keys.sorted(), [1, 6, 8, 9, 11, 12], "who gets a line")
    eq(J[8]?.line, 1.5, "of two players with one name, the line goes to the one on that club (the other is not in this table)")
    eq(J[9]?.player, "Mitch Marner", "the board's own spelling finds the player, and its club's short name is understood")
    eq(J[10] == nil, true, "a line that names another club is not his: two players who share a name never get each other's line")
    eq(J[11]?.line, 0.5, "a club the page cannot place does not block the name")
    eq(J[12]?.line, 0.5, "nor does a row without a club")
    eq(J[6]?.line, 2.5, "accents fold the same on both sides")
    eq(prJoin(TJ, nil, club: club).count, 0, "no lines yet: nobody has one")
    eq(prJoin(nil, more, club: club).count, 0, "no table: nobody has one")
    let both = prJoin(T, prLineMap([L("Bo Wing", "BBB", "goals+assists", 0.5), L("Bo Wing", "", "points", 1.5)], names: ["points", "goals+assists"]), club: club)
    eq(both[2]?.stat, "points", "two rows for one player: the preferred stat's row is the one shown")

    // ---- the coming games ----
    func iso(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }
    let now = iso("2026-12-30T18:00:00Z")
    let utc: (Date) -> String = { d in let f = ISO8601DateFormatter(); f.formatOptions = [.withFullDate]; f.timeZone = TimeZone(identifier: "UTC")!; return f.string(from: d) }
    let utcTime: (Date) -> String = { d in let f = DateFormatter(); f.dateFormat = "HH:mm"; f.timeZone = TimeZone(identifier: "UTC")!; f.locale = Locale(identifier: "en_US_POSIX"); return f.string(from: d) }
    let TU = PRTable(stats: [], pl: [], up: [PRUpGame("2026-12-30T13:00:00Z", "AAA", "BBB"), PRUpGame("2026-12-30T14:00:00Z", "CCC", "DDD"), PRUpGame("2026-12-30T21:00:00Z", "WSH", "NYI"),
        PRUpGame("2026-12-31T00:30:00Z", "EDM", "BOS"), PRUpGame("2026-12-31T19:00:00Z", "CAR", "DET"), PRUpGame("bad", "X", "Y"), PRUpGame("2027-01-01T01:00:00Z", "", "CGY")])
    func flat(_ d: [PRDay]) -> [String] { d.map { "\($0.key)/\($0.label): " + $0.games.map { "\($0.key) \($0.away)@\($0.home) \($0.time)" }.joined(separator: "; ") } }
    eq(flat(prDays(TU, now: now, day: utc, time: utcTime)), [
        "2026-12-30/2026-12-30: 2026-12-30T14:00:00Z|CCC|DDD CCC@DDD 14:00; 2026-12-30T21:00:00Z|WSH|NYI WSH@NYI 21:00",
        "2026-12-31/2026-12-31: 2026-12-31T00:30:00Z|EDM|BOS EDM@BOS 00:30; 2026-12-31T19:00:00Z|CAR|DET CAR@DET 19:00"],
       "games by day in the order they start; one that began over four hours ago, a bad date and a game without a club are left out")
    eq([prDays(nil, now: now, day: utc, time: utcTime).count, prDays(PRTable(stats: [], pl: []), now: now, day: utc, time: utcTime).count], [0, 0], "no table or no games: no days")

    eq([prFold("Éa Wïng-O'Neil Jr."), prFold(nil)], ["eawingoneiljr", ""], "a folded name is its letters, accents dropped")

    // ---- the words the app adds (no website case: the contract's own examples) ----
    eq(prCaption(pos: "L", range: .l5, min: 5, n: 128, shown: 128), "Average over each player's last 5 games this season. 128 left wings have played that many.", "caption, last five")
    eq(prCaption(pos: "L", range: .s, min: 20, n: 97, shown: 97), "Average this season. 97 left wings have played at least 20 games.", "caption, this season")
    eq(prCaption(pos: "L", range: .p, min: 41, n: 97, shown: 97), "Average last season. 97 left wings played at least 41 games.", "caption, last season")
    eq([prCaption(pos: "G", range: .l10, min: 10, n: 1, shown: 1), prCaption(pos: "G", range: .s, min: 1, n: 1, shown: 1), prCaption(pos: "G", range: .p, min: 1, n: 1, shown: 1)],
       ["Average over each player's last 10 games this season. 1 goalie has played that many.", "Average this season. 1 goalie has played at least 1 game.", "Average last season. 1 goalie played at least 1 game."], "caption, one player")
    eq([prCaption(pos: "L", range: .l5, min: 5, n: 0, shown: 0), prCaption(pos: "L", range: .s, min: 20, n: 0, shown: 0), prCaption(pos: "L", range: .p, min: 41, n: 0, shown: 0)],
       ["No left wing has played 5 games yet this season.", "No left wing has played 20 games yet this season.", "No left wing listed here played 41 games last season."], "caption, nobody")
    eq(prCaption(pos: "D", range: .l5, min: 5, n: 90, shown: 12), "Average over each player's last 5 games this season. 90 defensemen have played that many. Showing 12.", "caption, filtered")
    eq([prShortName("Emil Heineman"), prShortName("Alexander Ovechkin Jr."), prShortName("Mitchell Marner"), prShortName("Madonna")], ["Emil Heineman", "A. Ovechkin Jr.", "Mitchell Marner", "Madonna"], "names over 15 characters shorten")
    eq([PRRange.l5, .s, .p].map { $0.label(sid: "20262027") }, ["L5", "2026", "2025"], "range labels")
    eq(PRStat.key(forBoard: "goals+assists"), "p", "the board's second name for points")
    eq(PRStat.key(forBoard: "Goalie_Saves"), "sv", "goalie saves, whatever its case")
    eq([PRStat.key(forBoard: "hits"), PRStat.key(forBoard: "blocks")], ["hit", "blk"], "hits and blocks: the board's names of the tabs on a hockey card")
    eq(PRStat.key(forBoard: "faceOffs_won"), nil, "a stat with no rank (no table has face-off wins)")
    eq([PRStat.board["hit"], PRStat.board["blk"], PRStat.board["ga"]], [["hits"], ["blocks"], nil], "the rank stats' names on the board; goals against has none")
    let lg: (String) -> String? = { ["Aaa Club": "AAA", "Bbb Club": "BBB", "AAA": "AAA", "BBB": "BBB"][$0] }
    eq([prOpponent(game: "Aaa Club @ Bbb Club", boardTeam: "AAA", own: "AAA", club: lg), prOpponent(game: "Aaa Club @ Bbb Club", boardTeam: "BBB", own: "ZZZ", club: lg),
        prOpponent(game: "Aaa Club @ Nowhere", boardTeam: "AAA", own: "AAA", club: lg), prOpponent(game: "Aaa Club @ Bbb Club", boardTeam: "CCC", own: "CCC", club: lg)],
       ["BBB", "AAA", nil, nil], "the opponent is the other club of the game; unknown clubs give none")

    print("\(pass) passed, \(fail) failed")
    exit(fail == 0 ? 0 : 1)

  }
}
