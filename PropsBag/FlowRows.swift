import CoreGraphics

// MARK: - The rows of a wrapping layout
// The arithmetic behind FlowLayout (CollegeCards.swift), kept apart from SwiftUI so Checks/flow_rows_check.swift can
// compile it on its own.
//
// A layout is asked twice: first how big it is for a proposed width, then to put its children into the bounds it was
// given. FlowLayout used to break the rows a second time in that second step, against the bounds, which are only as
// wide as the widest row. The last chip of that row then sat exactly on the edge, and the sums, added up in a
// different order from a different origin, could come out a hair over it: the chip went onto a new row that no height
// had been reserved for, and the chips ran into whatever was under them. It depended on the exact widths and on where
// the row sat on the screen, so it showed on some phones and not on others (an iPhone 15 Pro Max, in the Filter By
// sheet's rank sections, 2027-01-01). Now both steps use `arrange` with the same width, so they cannot disagree.

enum FlowRows {
    /// A chip may stick out past the width by this much (half a point) before it is moved to the next row, so sums
    /// that should be equal are never told apart by rounding.
    static let slack: CGFloat = 0.5

    /// Where each child goes, left to right and wrapping onto the next row, for the width the rows may fill.
    /// The frames start at (0, 0); `size` is the widest row by the height of all rows.
    static func arrange(_ sizes: [CGSize], width maxWidth: CGFloat, spacing: CGFloat) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        frames.reserveCapacity(sizes.count)
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, width: CGFloat = 0
        for size in sizes {
            if x > 0, x + size.width > maxWidth + slack { y += row + spacing; x = 0; row = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            row = max(row, size.height)
            width = max(width, x - spacing)
        }
        return (frames, CGSize(width: width, height: y + row))
    }

    /// The width to arrange with when placing: the proposal the size was measured with, and never less than the bounds.
    static func placingWidth(proposed: CGFloat?, bounds: CGFloat) -> CGFloat {
        max(proposed ?? bounds, bounds)
    }
}
