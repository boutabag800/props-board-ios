import SwiftUI

// MARK: - The game chart
// A running total by game minute: this game's line in colour, the player's season-average pace in
// grey, the prop's line dashed. Proportions follow the reference: a 387 x 169 box, the plot from x 8
// to 377, its top at 14, the base line at 147 and the period labels at 163.

struct GameChartData {
    let mins: Int
    /// minutes per period actually played
    let per: [Int]
    let labels: [String]
    /// the running total after each minute, 0 ... mins
    let series: [Double]
    /// the season-average running total by minute; flat after its end
    let pace: [Double]?
    let line: Double?
    let color: Color
    let summary: String

    var finalValue: Double { series.last ?? 0 }
    var paceEnd: Double? { pace?.last }

    /// 0 up to 1.12 x the highest of the final value, the last pace value and the line; at least 1
    var top: Double { max(1.12 * max(finalValue, paceEnd ?? 0, line ?? 0), 1) }

    func paceValue(_ m: Int) -> Double {
        guard let pace, !pace.isEmpty else { return 0 }
        return pace[min(m, pace.count - 1)]
    }
}

struct GameChart: View {
    let data: GameChartData

    private let left: CGFloat = 8
    private let right: CGFloat = 10
    private let topY: CGFloat = 14
    private let baseY: CGFloat = 147
    private let labelY: CGFloat = 163

    var body: some View {
        Canvas { ctx, size in
            draw(&ctx, size)
        }
        .frame(height: 175)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(data.summary)
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let mins = max(data.mins, 1)
        let x1 = size.width - right
        func x(_ m: Int) -> CGFloat { left + (x1 - left) * CGFloat(m) / CGFloat(mins) }
        func y(_ v: Double) -> CGFloat { baseY - (baseY - topY) * CGFloat(v / data.top) }
        let hairline = Theme.mute.opacity(0.45)

        // the base line, and a tick at the end of each period
        var base = Path()
        base.move(to: CGPoint(x: left, y: baseY))
        base.addLine(to: CGPoint(x: x1, y: baseY))
        ctx.stroke(base, with: .color(hairline), lineWidth: 1)
        var start = 0
        for (i, length) in data.per.enumerated() {
            let end = min(start + length, mins)
            var tick = Path()
            tick.move(to: CGPoint(x: x(end), y: baseY))
            tick.addLine(to: CGPoint(x: x(end), y: baseY + 7))
            ctx.stroke(tick, with: .color(hairline), lineWidth: 1)
            if i < data.labels.count {
                ctx.draw(ctx.resolve(Text(data.labels[i]).font(.system(size: 13)).foregroundStyle(Theme.mute)),
                         at: CGPoint(x: (x(start) + x(end)) / 2, y: labelY), anchor: .center)
            }
            start = end
        }

        // the thin vertical line at the right edge
        var edge = Path()
        edge.move(to: CGPoint(x: x1, y: 4))
        edge.addLine(to: CGPoint(x: x1, y: baseY))
        ctx.stroke(edge, with: .color(hairline), lineWidth: 1)

        // the prop's line
        if let line = data.line {
            var dash = Path()
            dash.move(to: CGPoint(x: left, y: y(line)))
            dash.addLine(to: CGPoint(x: x1, y: y(line)))
            ctx.stroke(dash, with: .color(Theme.mute.opacity(0.8)), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            ctx.draw(ctx.resolve(Text(Fmt.num(line)).font(.system(size: 13)).foregroundStyle(Theme.mute)),
                     at: CGPoint(x: left, y: y(line) - 11), anchor: .leading)
        }

        // the season-average pace, then this game on top of it
        if data.pace != nil {
            var p = Path()
            for m in 0...mins {
                let pt = CGPoint(x: x(m), y: y(data.paceValue(m)))
                m == 0 ? p.move(to: pt) : p.addLine(to: pt)
            }
            let grey = Theme.mute.opacity(0.85)
            ctx.stroke(p, with: .color(grey), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            end(&ctx, CGPoint(x: x1, y: y(data.paceValue(mins))), grey)
        }
        var g = Path()
        for m in 0...mins {
            let v = data.series[min(m, data.series.count - 1)]
            let pt = CGPoint(x: x(m), y: y(v))
            m == 0 ? g.move(to: pt) : g.addLine(to: pt)
        }
        ctx.stroke(g, with: .color(data.color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        end(&ctx, CGPoint(x: x1, y: y(data.finalValue)), data.color)
    }

    /// a small hollow circle at the right end of a line
    private func end(_ ctx: inout GraphicsContext, _ c: CGPoint, _ color: Color) {
        let r: CGFloat = 5
        let circle = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        ctx.fill(circle, with: .color(Theme.bg))
        ctx.stroke(circle, with: .color(color), lineWidth: 2)
    }
}
