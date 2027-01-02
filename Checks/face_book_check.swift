import Foundation

// Command-line check of the rule that puts an NHL player's photo on the cards that lead to his player card
// (PropsBag/FaceBook.swift, with the tables of PropsBag/PosRankMath.swift). The cases are shared with the website:
// Checks/face_cases.json is a copy of props-board-site/tests/row_photo_cases.json, which the page's own test
// (tests/row_photo_page_test.mjs) runs too and compares with this copy. It prints one line per failure and
// "N passed, M failed", and exits non-zero on a failure. Build and run: see README.md. (It is built with
// -parse-as-library, so the checks sit in one @main function.)

var pass = 0, fail = 0
func eq<T: Equatable>(_ got: T, _ want: T, _ name: String) {
    if got == want { pass += 1 } else { fail += 1; print("FAIL \(name)\n   got  \(got)\n   want \(want)") }
}

@main enum FaceBookCheck {
  static func main() {
    let args = CommandLine.arguments
    let path = args.count > 1 ? args[1] : "Checks/face_cases.json"
    guard let raw = FileManager.default.contents(atPath: path),
          let json = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any],
          let rawTables = json["tables"] as? [[String: Any]], let cases = json["cases"] as? [[String: Any]],
          let addresses = json["addresses"] as? [[String: Any]] else {
        print("FAIL cannot read \(path)"); print("0 passed, 1 failed"); exit(1)
    }
    // next to a checkout of the website, the copy is the website's file, word for word
    let shared = "../props-board-site/tests/row_photo_cases.json"
    if let theirs = FileManager.default.contents(atPath: shared), args.count <= 1 {
        eq(theirs == raw, true, "\(path) equals \(shared)")
    }

    // the tables are read the way the app reads them off the server
    var tables: [PRTable] = []
    for t in rawTables {
        guard let data = try? JSONSerialization.data(withJSONObject: t), let table = try? JSONDecoder().decode(PRTable.self, from: data) else {
            fail += 1; print("FAIL a table of the cases does not read"); continue
        }
        tables.append(table)
    }
    eq(tables.count, rawTables.count, "every table of the cases reads")
    let book = FaceBook(tables: tables)

    // ---- whose photo a card shows ----
    for c in cases {
        guard let player = c["player"] as? String, let why = c["why"] as? String else { fail += 1; print("FAIL a case without a player or a reason: \(c)"); continue }
        let club = c["club"] as? String, want = c["want"] as? String
        eq(book.address(player: player, club: { club }), want, "\"\(player)\" at \(club ?? "no club"): \(why)")
    }

    // ---- which addresses count as a photo ----
    for a in addresses {
        guard let s = a["in"] as? String, let ok = a["ok"] as? Bool, let why = a["why"] as? String else { fail += 1; print("FAIL an address case that does not read: \(a)"); continue }
        eq(FaceBook.safe(s), ok ? s : "", "address: \(why)")
    }

    // ---- the counts, and what the club is asked for ----
    let ids = Set(rawTables.flatMap { ($0["pl"] as? [[String: Any]] ?? []).compactMap { r -> String? in
        if let n = r["id"] as? NSNumber { return n.stringValue }
        return r["id"] as? String
    } })
    eq(book.players, ids.count, "a player listed in two tables counts once, and a row without an id not at all")
    eq(book.photos, Set(book.byName.values.flatMap { $0 }.filter { !$0.address.isEmpty }.map(\.id)).count, "the photo count is the players who have one")
    var asked = 0
    _ = book.address(player: "Connor Mack", club: { asked += 1; return "EDM" })
    eq(asked, 0, "the club is not asked for when one player has the name")
    _ = book.address(player: "Mikko Aalto", club: { asked += 1; return "CAR" })
    eq(asked, 1, "and asked once when two share it")
    _ = book.address(player: "Nobody Here", club: { asked += 1; return "CAR" })
    eq(asked, 1, "and not for a name nobody has")
    eq(FaceBook(tables: []).address(player: "Connor Mack", club: { nil }), nil, "no tables: no photo for anyone")
    eq(FaceBook(tables: []).players, 0, "and nobody in the book")

    print("\(pass) passed, \(fail) failed")
    exit(fail == 0 ? 0 : 1)
  }
}
