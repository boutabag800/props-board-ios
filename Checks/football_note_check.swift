import Foundation

// Check of the sentence under the football recent-players list (PropsBoard/FootballNote.swift). Build and run:
//   swiftc -O -parse-as-library PropsBoard/FootballNote.swift Checks/football_note_check.swift -o /tmp/football_note_check && /tmp/football_note_check
var pass = 0, fail = 0
func eq(_ got: String, _ want: String, _ name: String) {
    if got == want { pass += 1 } else { fail += 1; print("FAIL \(name)\n   got  \(got)\n   want \(want)") }
}

@main enum FootballNoteCheck {
    static func main() {
        let tail = "Measured against this prop's line, because past lines for other players aren't stored."
        // several rows, Over: 61, 9, 40, 22 against 11.5 -> three clear it; mean 33.0
        eq(FootballNote.text(values: [61, 9, 40, 22], win: { $0 > 11.5 }, over: true, line: "11.5", opp: "DET", group: "running backs"),
           "The 4 most recent running backs to face DET averaged 33.0. 3 of them (75%) cleared 11.5 on the over. \(tail)", "several rows, over")
        // several rows, Under: the same rows, one stays under
        eq(FootballNote.text(values: [61, 9, 40, 22], win: { $0 < 11.5 }, over: false, line: "11.5", opp: "DET", group: "running backs"),
           "The 4 most recent running backs to face DET averaged 33.0. 1 of them (25%) cleared 11.5 on the under. \(tail)", "several rows, under")
        // two rows, rounding of the percentage (1 of 3 = 33%)
        eq(FootballNote.text(values: [10, 20, 30.25], win: { $0 > 25 }, over: true, line: "25.5", opp: "GB", group: "wide receivers"),
           "The 3 most recent wide receivers to face GB averaged 20.1. 1 of them (33%) cleared 25.5 on the over. \(tail)", "three rows")
        // one row
        eq(FootballNote.text(values: [37], win: { $0 > 11.5 }, over: true, line: "11.5", opp: "DET", group: "tight ends"),
           "The most recent tight end to face DET had 37.0. \(tail)", "one row")
        eq(FootballNote.text(values: [4], win: { $0 < 11.5 }, over: false, line: "11.5", opp: "CHI", group: "quarterbacks"),
           "The most recent quarterback to face CHI had 4.0. \(tail)", "one row, under")
        print("\(pass) checks passed, \(fail) failed")
        if fail > 0 { exit(1) }
    }
}
