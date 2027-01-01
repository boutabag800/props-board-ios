import Foundation

/// The sentence under the football "How {OPP} Has Defended {Stat}" list. The list is the most recent players of the
/// group (at most 8 shown, from the vs table), not the season, so every number in the sentence is counted from the rows
/// shown. Foundation only, so Checks/football_note_check.swift can run it on its own.
enum FootballNote {
    /// "running backs" -> "running back" (every football group word is a plain plural)
    static func singular(_ plural: String) -> String { plural.hasSuffix("s") ? String(plural.dropLast()) : plural }

    static func f1(_ v: Double) -> String { String(format: "%.1f", (v * 10).rounded() / 10) }

    /// `values` are the numbers of the rows shown; `win` says whether a number is on the side on screen's side of the line.
    /// `line` is the line as the card prints it, `over` the side on screen.
    static func text(values: [Double], win: (Double) -> Bool, over: Bool, line: String, opp: String, group: String) -> String {
        let tail = "Measured against this prop's line, because past lines for other players aren't stored."
        guard let first = values.first else { return "" }
        if values.count == 1 {
            return "The most recent \(singular(group)) to face \(opp) had \(f1(first)). \(tail)"
        }
        let n = values.count
        let avg = values.reduce(0, +) / Double(n)
        let k = values.filter(win).count
        let pct = Int((100 * Double(k) / Double(n)).rounded())
        return "The \(n) most recent \(group) to face \(opp) averaged \(f1(avg)). \(k) of them (\(pct)%) cleared \(line) on the \(over ? "over" : "under"). \(tail)"
    }
}
