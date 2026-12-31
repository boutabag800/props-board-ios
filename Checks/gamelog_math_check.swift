import Foundation

// Command-line check of the Game Log and Also Trending rules (PropsBoard/GameLogMath.swift) against the cases both
// clients must answer the same way: props-board-site/tests/gamelog_cases.json (made by tests/gamelog_cases.py from
// tests/gamelog_contract.md). It prints one line per failure and "N checks passed, M failed", and exits non-zero on
// a failure. Build and run:
//   swiftc -O -parse-as-library PropsBoard/GameLogMath.swift Checks/gamelog_math_check.swift -o /tmp/gamelog_math_check
//   /tmp/gamelog_math_check [gamelog_columns.json [gamelog_cases.json]]
// The two paths default to ../props-board-site/tests/. It also proves that PropsBoard/GameLogColumns.json
// is byte for byte the columns file.

var pass = 0, fail = 0
func ok(_ good: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
    if good { pass += 1 } else { fail += 1; print("FAIL \(name)\(detail().isEmpty ? "" : "\n   " + detail())") }
}
func eq<T: Equatable>(_ got: T, _ want: T, _ name: String) {
    ok(got == want, name, "got  \(got)\n   want \(want)")
}

/// a JSON number (or null) as a Double?
func num(_ v: Any?) -> Double? {
    if v == nil || v is NSNull { return nil }
    return (v as? NSNumber)?.doubleValue
}

@main enum GameLogMathCheck {
  static func main() {
    let args = CommandLine.arguments
    let colsPath = args.count > 1 ? args[1] : "../props-board-site/tests/gamelog_columns.json"
    let casesPath = args.count > 2 ? args[2] : "../props-board-site/tests/gamelog_cases.json"
    guard let cols = GLColumns.load(path: colsPath) else { print("FAIL cannot read \(colsPath)"); print("0 checks passed, 1 failed"); exit(1) }
    guard let raw = FileManager.default.contents(atPath: casesPath),
          let json = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] else {
        print("FAIL cannot read \(casesPath)"); print("0 checks passed, 1 failed"); exit(1)
    }

    // the copy the app carries is the shared file, word for word
    let appCopy = FileManager.default.contents(atPath: "PropsBoard/GameLogColumns.json")
    ok(appCopy != nil && appCopy == FileManager.default.contents(atPath: colsPath), "PropsBoard/GameLogColumns.json equals \(colsPath)")
    ok(GLColumns.parse(appCopy ?? Data()) != nil, "the app's copy of the columns reads")

    // ---- the cut-off of every column of every set ----
    for c in (json["cells"] as? [[Any]] ?? []) {
        guard c.count == 4, let set = c[0] as? String, let stat = c[1] as? String, let want = c[3] as? String,
              let col = cols.sets[set]?.first(where: { $0.stat == stat }) else { fail += 1; print("FAIL cells: a case that does not fit the columns file: \(c)"); continue }
        let v = num(c[2])
        eq(GameLogMath.tier(col, v).rawValue, want, "cell \(set) \(stat) \(v.map { String($0) } ?? "nil")")
    }

    // ---- number text ----
    for c in (json["text"] as? [[Any]] ?? []) {
        guard c.count == 2, let want = c[1] as? String else { fail += 1; print("FAIL text: a bad case \(c)"); continue }
        eq(GameLogMath.text(num(c[0])), want, "text \(c[0])")
    }

    // ---- whole tables ----
    for t in (json["tables"] as? [[String: Any]] ?? []) {
        let name = "table: " + (t["name"] as? String ?? "?")
        guard let sport = t["sport"] as? String, let current = t["current"] as? String, let answerJSON = t["answer"],
              let data = try? JSONSerialization.data(withJSONObject: answerJSON),
              let answer = try? JSONDecoder().decode(GLAnswer.self, from: data) else { fail += 1; print("FAIL \(name): the case does not read"); continue }
        let got = GameLogMath.table(cols, sport: sport, answer: answer, current: current)
        guard let want = t["expect"] as? [String: Any] else {
            ok(got == nil, "\(name): no card", "got a table with \(got?.rows.count ?? 0) rows")
            continue
        }
        guard let got else { fail += 1; print("FAIL \(name): no card, but one was expected"); continue }
        pass += 1   // a card is there
        eq(got.labels, want["labels"] as? [String] ?? [], "\(name): labels")
        eq(got.keys, want["keys"] as? [String] ?? [], "\(name): keys")
        eq(got.marked, want["marked"] as? String, "\(name): marked")
        eq(got.caption, want["caption"] as? String ?? "", "\(name): caption")
        eq(got.shown, want["shown"] as? Int ?? -1, "\(name): shown")
        eq(got.more, want["more"] as? Bool ?? false, "\(name): more")
        let rows = want["rows"] as? [[String: Any]] ?? []
        eq(got.rows.count, rows.count, "\(name): number of rows")
        for (i, r) in rows.enumerated() where i < got.rows.count {
            let g = got.rows[i]
            eq(g.date, r["date"] as? String ?? "", "\(name): row \(i) date")
            eq(g.opp, r["opp"] as? String ?? "", "\(name): row \(i) opp")
            eq(g.cells, r["cells"] as? [String] ?? [], "\(name): row \(i) cells")
            eq(g.tiers.map(\.rawValue), r["tiers"] as? [String] ?? [], "\(name): row \(i) tiers")
        }
        // the rows on screen
        eq(got.visibleRows(expanded: false).count, want["shown"] as? Int ?? -1, "\(name): rows before Show More")
        eq(got.visibleRows(expanded: true).count, rows.count, "\(name): rows after Show More")
    }

    // ---- Also Trending ----
    for t in (json["trending"] as? [[String: Any]] ?? []) {
        let name = "trending: " + (t["name"] as? String ?? "?")
        guard let current = t["current"] as? String, let list = t["props"] as? [[String: Any]] else { fail += 1; print("FAIL \(name): the case does not read"); continue }
        let props = list.map { p in
            GameLogMath.Prop(stat: p["stat"] as? String ?? "", line: num(p["line"]), isMain: num(p["is_main"]).map { $0 != 0 } ?? true,
                             spark: (p["spark"] as? [Any] ?? []).map(num), books: p["books"] as? String ?? "")
        }
        let got = GameLogMath.trending(props, current: current)
        let want = t["expect"] as? [[String: Any]] ?? []
        eq(got.count, want.count, "\(name): number of rows")
        for (i, w) in want.enumerated() where i < got.count {
            let g = got[i]
            eq(g.stat, w["stat"] as? String ?? "", "\(name): row \(i) stat")
            eq(g.line, num(w["line"]) ?? .nan, "\(name): row \(i) line")
            eq(g.side.rawValue, w["side"] as? String ?? "", "\(name): row \(i) side")
            eq(g.hits, w["hits"] as? Int ?? -1, "\(name): row \(i) hits")
            eq(g.games, w["games"] as? Int ?? -1, "\(name): row \(i) games")
            eq(g.book, w["book"] as? String ?? "", "\(name): row \(i) book")
            eq(g.odds, w["odds"] as? String ?? "", "\(name): row \(i) odds")
        }
    }

    // ---- a few things of the app's own (no shared case) ----
    eq(GameLogMath.implied("-110").map { ($0 * 1000).rounded() }, 524, "implied chance of -110")
    eq(GameLogMath.implied("+100"), 0.5, "implied chance of +100")
    eq([GameLogMath.implied("0"), GameLogMath.implied("abc"), GameLogMath.implied(nil), GameLogMath.implied("")], [nil, nil, nil, nil], "not a price")
    eq(GameLogMath.bestPrice("draftkings|-120/+100,fanduel|-110/+105", side: .over)?.book, "fanduel", "best Over price")
    eq(GameLogMath.bestPrice("draftkings|-120/+100,fanduel|-110/+105", side: .under)?.odds, "+105", "best Under price")
    eq(GameLogMath.bestPrice("a|-110/-110,b|-110/-110", side: .over)?.book, "a", "the first book wins a tie")
    let nulls = try? JSONDecoder().decode(GLAnswer.self, from: Data(#"{"games":["12/27|vs|WSH","12/25|@|PHI"],"stats":{"points":[25,null],"minutes":[null,"x"],"bad":"no"}}"#.utf8))
    eq(nulls?.stats["points"] ?? [], [25, nil], "a null in a stat's list is no number")
    eq(nulls?.stats["minutes"] ?? [], [nil, nil], "text in a list is no number")
    eq(nulls?.stats["bad"] == nil, true, "a stat that is not a list is skipped")
    eq((try? JSONDecoder().decode(GLAnswer.self, from: Data(#"{"games":[],"stats":{}}"#.utf8)))?.isEmpty, true, "the empty answer")
    eq((try? JSONDecoder().decode(GLAnswer.self, from: Data(#"[]"#.utf8))) == nil, true, "an answer that is not an object does not read")

    print("\(pass) checks passed, \(fail) failed")
    exit(fail == 0 ? 0 : 1)
  }
}
