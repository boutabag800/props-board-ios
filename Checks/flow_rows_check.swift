// Checks PropsBag/FlowRows.swift (the rows of the wrapping chip layout) on its own, away from the app.
//   swiftc -O -parse-as-library PropsBag/FlowRows.swift Checks/flow_rows_check.swift -o /tmp/flow_rows_check && /tmp/flow_rows_check
// The fault it guards against: the layout was measured with one row arithmetic and placed with another, and a rounding
// error of the sums could put a chip on a row that no height had been reserved for (chips over the sliders in the
// Filter By sheet's rank sections on an iPhone 15 Pro Max, 2027-01-01). The old arithmetic is kept here, as `oldRows`,
// to show that it really could disagree with itself and that the new one cannot.
import Foundation
import CoreGraphics

var passed = 0, failed = 0
func ok(_ c: Bool, _ what: String) { if c { passed += 1 } else { failed += 1; print("FAILED: " + what) } }

/// How many rows a set of frames has.
func rowCount(_ frames: [CGRect]) -> Int { Set(frames.map { $0.minY }).count }

/// The layout as it was before: rows counted when measuring with `proposed`, and again when placing into bounds that
/// start at `origin` and are as wide as the measured size.
func oldRows(_ widths: [CGFloat], proposed: CGFloat, origin: CGFloat, spacing: CGFloat = 8) -> (measured: Int, placed: Int) {
    var x: CGFloat = 0, width: CGFloat = 0, measured = widths.isEmpty ? 0 : 1
    for w in widths { if x > 0, x + w > proposed { x = 0; measured += 1 }; x += w + spacing; width = max(width, x - spacing) }
    let maxX = origin + width
    var px = origin, placed = widths.isEmpty ? 0 : 1
    for w in widths { if px > origin, px + w > maxX { px = origin; placed += 1 }; px += w + spacing }
    return (measured, placed)
}

/// A small generator with a fixed seed, so every run checks the same layouts.
struct Rand { var s: UInt64
    mutating func next() -> UInt64 { s = s &* 6364136223846793005 &+ 1442695040888963407; return s >> 33 }
    mutating func int(_ r: ClosedRange<Int>) -> Int { r.lowerBound + Int(next() % UInt64(r.count)) } }

@main enum FlowRowsCheck {
    static func main() {
        let h: CGFloat = 33
        func sizes(_ ws: [CGFloat]) -> [CGSize] { ws.map { CGSize(width: $0, height: h) } }

        // ---- the five shortcut chips of a rank section, as wide as they are drawn at 3x (thirds of a point) ----
        let chips: [CGFloat] = [256.0 / 3, 225.0 / 3, 232.0 / 3, 360.0 / 3, 346.0 / 3]   // Strongest, Average, Weakest, Good Defenses, Poor Defenses
        for (width, want) in [(CGFloat(346), [3, 2]), (374, [3, 2]), (384, [4, 1]), (600, [5])] {
            let a = FlowRows.arrange(sizes(chips), width: width, spacing: 8)
            let perRow = Dictionary(grouping: a.frames, by: { $0.minY }).sorted { $0.key < $1.key }.map { $0.value.count }
            ok(perRow == want, "chips in \(Int(width)) points: rows of \(want), got \(perRow)")
            ok(abs(a.size.height - (CGFloat(want.count) * h + CGFloat(want.count - 1) * 8)) < 0.001, "chips in \(Int(width)) points: the height is that of \(want.count) rows")
        }
        // the old arithmetic on those chips: two rows measured, three placed, when the row starts a third of a point in
        let was = oldRows(chips, proposed: 374, origin: 14 + 1.0 / 3)
        ok(was.measured == 2 && was.placed == 3, "the old layout really did place a row it had not measured (2 measured, 3 placed): \(was)")

        // ---- placing uses the arrangement that was measured ----
        var r = Rand(s: 20270101)
        var oldDisagreed = 0, newDisagreed = 0, overflow = 0, trials = 0
        let proposals: [CGFloat] = [264, 319, 346, 374, 384, 398]
        let origins: [CGFloat] = [0, 14, 28, 14 + 1.0 / 3, 28 + 2.0 / 3, 16, 20]
        for _ in 0..<60000 {
            let ws = (0..<r.int(3...6)).map { _ in CGFloat(r.int(150...400)) / 3 }
            let proposed = proposals[r.int(0...proposals.count - 1)]
            let measured = FlowRows.arrange(sizes(ws), width: proposed, spacing: 8)
            // as SwiftUI does it: the bounds are the measured size, and the proposal comes along
            let placed = FlowRows.arrange(sizes(ws), width: FlowRows.placingWidth(proposed: proposed, bounds: measured.size.width), spacing: 8)
            if placed.frames != measured.frames { newDisagreed += 1 }
            // and when no proposal comes along, only the bounds: the rows must still be the measured ones
            let blind = FlowRows.arrange(sizes(ws), width: FlowRows.placingWidth(proposed: nil, bounds: measured.size.width), spacing: 8)
            if rowCount(blind.frames) != rowCount(measured.frames) || blind.frames.contains(where: { $0.maxY > measured.size.height + 0.001 }) { overflow += 1 }
            for o in origins { trials += 1; let w = oldRows(ws, proposed: proposed, origin: o); if w.measured != w.placed { oldDisagreed += 1 } }
        }
        ok(newDisagreed == 0, "placing with the measured proposal gives exactly the measured frames (\(newDisagreed) of 60000 differed)")
        ok(overflow == 0, "placing with only the bounds still gives the measured rows, none below the reserved height (\(overflow) of 60000 spilled)")
        ok(oldDisagreed > 0, "the old arithmetic disagreed with itself in \(oldDisagreed) of \(trials) layouts, which is what this file guards against")

        // ---- the ordinary rules ----
        let empty = FlowRows.arrange([], width: 300, spacing: 8)
        ok(empty.frames.isEmpty && empty.size == .zero, "nothing to lay out: no frames, no size")
        let one = FlowRows.arrange(sizes([500]), width: 300, spacing: 8)
        ok(one.frames == [CGRect(x: 0, y: 0, width: 500, height: h)] && one.size.height == h, "a chip wider than the width stays on the first row, alone")
        let two = FlowRows.arrange(sizes([500, 40]), width: 300, spacing: 8)
        ok(two.frames[1].minY == h + 8 && two.frames[1].minX == 0, "the chip after a too-wide one starts the next row at the left")
        let fit = FlowRows.arrange(sizes([100, 100, 84]), width: 300, spacing: 8)
        ok(rowCount(fit.frames) == 1 && fit.size.width == 300, "three chips that fill the width exactly share one row")
        let hair = FlowRows.arrange(sizes([100, 100, 84.4]), width: 300, spacing: 8)
        ok(rowCount(hair.frames) == 1, "a chip that sticks out by less than half a point stays on its row")
        let over = FlowRows.arrange(sizes([100, 100, 85]), width: 300, spacing: 8)
        ok(rowCount(over.frames) == 2 && over.frames[2].origin == CGPoint(x: 0, y: h + 8), "a chip that sticks out by a point goes to the next row")
        let tall = FlowRows.arrange([CGSize(width: 100, height: 20), CGSize(width: 100, height: 50), CGSize(width: 250, height: 30)], width: 300, spacing: 6)
        ok(tall.frames[2].minY == 56 && tall.size.height == 86, "a row is as tall as its tallest chip, and the rows are a spacing apart")
        ok(tall.frames[1].minX == 106, "chips on a row are a spacing apart")
        let ideal = FlowRows.arrange(sizes(chips), width: .infinity, spacing: 8)
        ok(rowCount(ideal.frames) == 1, "with no limit everything is one row")
        ok(rowCount(FlowRows.arrange(sizes(chips), width: ideal.size.width, spacing: 8).frames) == 1, "...and that row still fits the width it reported")
        ok(FlowRows.placingWidth(proposed: 374, bounds: 253.7) == 374 && FlowRows.placingWidth(proposed: nil, bounds: 253.7) == 253.7 && FlowRows.placingWidth(proposed: 200, bounds: 253.7) == 253.7,
           "placing arranges with the proposal, and never with less than the bounds")

        print(failed == 0 ? "all \(passed) checks passed" : "\(failed) FAILED, \(passed) passed")
        exit(failed == 0 ? 0 : 1)
    }
}
