import SwiftUI

/// Last-10 chart: one bar per game, oldest to newest, green when it beat the line on the side
/// shown, with the line itself drawn across.
struct SparkBars: View {
    /// newest first, as the API sends it
    let values: [Double]
    let line: Double?
    let side: Side

    var body: some View {
        Canvas { ctx, size in
            let v = Array(values.prefix(10).reversed())
            guard !v.isEmpty, let ln = line else { return }
            let top = max(v.map { abs($0) }.max() ?? 1, abs(ln), 1)
            let gap: CGFloat = 2
            let n = CGFloat(v.count)
            let bw = min(9, max(2, (size.width - (n - 1) * gap) / n))
            let x0 = size.width - (n * bw + (n - 1) * gap)
            for (i, val) in v.enumerated() {
                let h = max(1.5, CGFloat(abs(val) / top) * size.height)
                let rect = CGRect(x: x0 + CGFloat(i) * (bw + gap), y: size.height - h, width: bw, height: h)
                let hit = side == .under ? val < ln : val > ln
                let color = val == ln ? Theme.mute.opacity(0.6) : (hit ? Theme.good : Theme.bad.opacity(0.55))
                ctx.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(color))
            }
            let ly = min(max(size.height - CGFloat(abs(ln) / top) * size.height, 0.5), size.height - 0.5)
            var rule = Path()
            rule.move(to: CGPoint(x: x0, y: ly))
            rule.addLine(to: CGPoint(x: size.width, y: ly))
            ctx.stroke(rule, with: .color(Theme.text.opacity(0.55)), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
        }
        .accessibilityElement()
        .accessibilityLabel(label)
    }

    private var label: String {
        guard let ln = line, !values.isEmpty else { return "No recent games" }
        let recent = values.prefix(10)
        let hits = recent.filter { side == .under ? $0 < ln : $0 > ln }.count
        return recent.count == 1 ? "Last game: \(hits == 1 ? "beat" : "missed") the line" : "Last \(recent.count) games: \(hits) beat the line"
    }
}

/// One prop on the board. Laid out like the web board's row, plus the columns borrowed from
/// props.cash: the L10 chart, defence-vs-position rank, matchup grade and edge.
struct PropRowView: View {
    let row: Prop
    let side: Side
    let watched: Bool
    let groupCount: Int
    let matchup: MatchupInfo?
    let logo: URL?
    let odds: OddsFormat
    var showGame = false
    var bothSides = false
    /// the stats feed's spelling of the name, when the app knows it
    var displayName: String? = nil
    let onStar: () -> Void
    /// Long-press on the star: the Your Price sheet
    var onStarHold: (() -> Void)? = nil

    private var price: PriceInfo? { row.priceInfo(side) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            lineRow
            ratesRow
            footer
        }
        .card()
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// "NOP @ TOR" (the game time sits under the chart, where it always has room)
    private var subtitle: String {
        [row.team, row.matchupText].filter { !$0.isEmpty }.joined(separator: " ")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: watched ? "star.fill" : "star")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(watched ? Color(red: 0.1, green: 0.07, blue: 0) : Theme.star)
                .frame(width: 34, height: 34)
                .background(watched ? Theme.star : Theme.star.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle().inset(by: -5))
                // a tap stars as always; holding the star opens Your Price
                .onTapGesture(perform: onStar)
                .onLongPressGesture(minimumDuration: 0.45) { onStarHold?() }
                .accessibilityElement()
                .accessibilityLabel(watched ? "Remove from My Picks" : "Add to My Picks")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(named: "Your Price") { onStarHold?() }
                .accessibilityAction { onStar() }

            PlayerFace(name: row.player, sport: row.sport, team: row.team, size: 34)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(displayName ?? row.name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if showGame { TagText(text: Teams.sportName(row.sport)) }
                    if groupCount > 0 {
                        Text("\(groupCount)")
                            .font(.system(size: 11, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .foregroundStyle(Theme.onAccent)
                            .accentFill(Capsule())
                            .accessibilityLabel("\(groupCount) in your group starred this")
                    }
                }
                HStack(spacing: 4) {
                    LogoView(url: logo, size: 14)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.mute)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 3) {
                SparkBars(values: row.spark, line: row.line, side: side)
                    .frame(width: 92, height: 26)
                Text(Fmt.compactTime(row.gameTime))
                    .font(.system(size: 10.5))
                    .monospacedDigit()
                    .foregroundStyle(Theme.mute)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }

    private var lineRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if !bothSides {
                Text(side.letter)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.good)
            }
            Text(row.lineText)
                .font(.system(size: 20, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
            Text(Fmt.prettyStat(row.stat))
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if !row.isMain { TagText(text: "ALT") }
            Spacer(minLength: 6)
            if !bothSides, let p = price {
                HStack(spacing: 4) {
                    Text(Books.abbr(p.book)).foregroundStyle(Theme.mute)
                    Text(Odds.format(p.odds, odds)).fontWeight(.semibold).foregroundStyle(Theme.text)
                    if p.count > 1 {
                        Text("+\(p.count - 1)").foregroundStyle(Theme.mute)
                    }
                }
                .font(.system(size: 13))
                .monospacedDigit()
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.ok.opacity(p.count > 1 ? 0.9 : 0), lineWidth: 1))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Best price \(Odds.format(p.odds, odds)) at \(Books.name(p.book)), \(p.count) \(p.count == 1 ? "book" : "books")")
            }
        }
    }

    private var ratesRow: some View {
        VStack(spacing: 5) {
            if bothSides {
                bothSidesGrid
            } else {
                HStack(spacing: 4) {
                    rate("L5", "l5")
                    rate("L10", "l10")
                    rate("L20", "l20")
                    rate("SZN", "season")
                    rate("H2H", "h2h")
                }
            }
            // a 100% built on one game looks the same as one built on ten, so say when it is thin
            if !row.spark.isEmpty && row.spark.count < 5 {
                Text(row.spark.count == 1 ? "Based on 1 game this season" : "Based on \(row.spark.count) games this season")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.mid)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private static let rateWindows = ["l5", "l10", "l20", "season", "h2h"]

    private var bothSidesGrid: some View {
        VStack(spacing: 5) {
            HStack(spacing: 4) {
                Color.clear.frame(width: 14, height: 1)
                ForEach([("L5", "l5"), ("L10", "l10"), ("L20", "l20"), ("SZN", "season"), ("H2H", "h2h")], id: \.1) { item in
                    columnLabel(item.0).frame(maxWidth: .infinity)
                }
                columnLabel("PRICE").frame(width: 84, alignment: .trailing)
            }
            sideRow(.over)
            sideRow(.under)
        }
    }

    private func columnLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(Theme.mute)
    }

    private func sideRow(_ s: Side) -> some View {
        HStack(spacing: 4) {
            Text(s.letter)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(s == side ? Theme.good : Theme.mute)
                .frame(width: 14, alignment: .leading)
            ForEach(PropRowView.rateWindows, id: \.self) { w in
                HitPill(value: row.rate(w, side: s), compact: true)
                    .frame(maxWidth: .infinity)
            }
            Group {
                if let p = row.priceInfo(s) {
                    // never shrunk: the Over and the Under price sit one above the other and must match in size
                    Text("\(Books.abbr(p.book)) \(Odds.format(p.odds, odds))")
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .fixedSize()
                } else {
                    Text("–")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.mute)
                }
            }
            .frame(width: 84, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private func rate(_ label: String, _ window: String) -> some View {
        VStack(spacing: 3) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.mute)
            HitPill(value: row.rate(window, side: side))
        }
        .frame(maxWidth: .infinity)
    }

    private var footer: some View {
        HStack(spacing: 0) {
            if bothSides {
                mini("IP", bothIPText, color: Theme.text)
                mini("DVP", matchup.map { Fmt.ordinal($0.rank) } ?? "–", color: Theme.text)
                mini("GRADE", bothGradeText, color: Theme.text)
                mini("EDGE", row.edge(.over).map { Fmt.signed($0) } ?? "–", color: Theme.text)
            } else {
                mini("IP", ipText, sub: gapText, color: Theme.text)
                mini("DVP", matchup.map { Fmt.ordinal($0.rank) } ?? "–", color: toneColor)
                mini("GRADE", matchup?.grade(for: side) ?? "–", color: toneColor)
                mini("EDGE", edgeText, color: edgeColor)
            }
        }
        .padding(.top, 8)
        .overlay(alignment: .top) { Rectangle().fill(Theme.fill).frame(height: 1) }
    }

    private func mini(_ label: String, _ value: String, sub: String? = nil, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(Theme.mute)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(color)
                if let sub {
                    Text(sub)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.ok)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var bothIPText: String {
        func pct(_ s: Side) -> String { row.priceInfo(s).map { "\(Int(($0.implied * 100).rounded()))%" } ?? "–" }
        return "\(pct(.over)) · \(pct(.under))"
    }

    private var bothGradeText: String {
        guard let m = matchup else { return "–" }
        return "\(m.grade(for: .over)) · \(m.grade(for: .under))"
    }

    private var ipText: String { price.map { "\(Int(($0.implied * 100).rounded()))%" } ?? "–" }

    /// Shown when the best price is at least 2 points better than the middle of the market.
    private var gapText: String? {
        guard let p = price, p.gap >= 0.02 else { return nil }
        return "+" + Fmt.f1(p.gap * 100)
    }

    private var toneColor: Color {
        guard let m = matchup else { return Theme.mute }
        // a weak defence helps an Over and hurts an Under
        let good = side == .under ? -m.tone : m.tone
        return good > 0 ? Theme.good : good < 0 ? Theme.bad : Theme.text
    }

    private var edgeText: String { row.edge(side).map { Fmt.signed($0) } ?? "–" }

    private var edgeColor: Color {
        guard let e = row.edge(side) else { return Theme.mute }
        return e > 0.05 ? Theme.good : e < -0.05 ? Theme.bad : Theme.text
    }
}
