import SwiftUI

// MARK: - Hockey cards
// The Shot Chart and Shot Outcomes cards of the player card, for NHL skaters. The Matchup page
// they lead to is in HockeyMatchup.swift.

/// A round headshot. The initials badge stands in while the picture loads and when there is none.
struct HockeyHeadshot: View {
    let name: String
    let url: URL?
    var size: CGFloat = 52

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        PlayerBadge(name: name, size: size)
                    }
                }
                .frame(width: size, height: size)
                .background(Theme.chip)
                .clipShape(Circle())
            } else {
                PlayerBadge(name: name, size: size)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// An NHL club logo. In dark mode it is the version drawn for a dark background: several clubs'
/// own logos are navy or black and all but vanish on a dark card.
struct HockeyLogo: View {
    let code: String
    var size: CGFloat = 18
    @EnvironmentObject private var ref: RefData
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        LogoView(url: ref.logo(team: code, sport: "NHL", dark: scheme == .dark), size: size)
    }
}

/// A club logo on a round chip.
struct HockeyLogoDisc: View {
    let code: String
    var size: CGFloat = 52

    var body: some View {
        ZStack {
            Circle().fill(Theme.chip)
            HockeyLogo(code: code, size: size * 0.72)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct HockeyTriangle: View {
    /// +1 green up-triangle, -1 red down-triangle
    let dir: Int
    var size: CGFloat = 9

    var body: some View {
        Image(systemName: dir > 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
            .font(.system(size: size))
            .foregroundStyle(dir > 0 ? Theme.good : Theme.bad)
            .accessibilityHidden(true)
    }
}

/// A hairline from one edge of a card to the other (the card's own padding is 12).
struct HockeyRule: View {
    var body: some View {
        Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1).padding(.horizontal, -12)
            .accessibilityHidden(true)
    }
}

/// The title bar of a hockey card: small caps, centred, with a rule under it.
struct HockeyCardTitle: View {
    let text: String
    /// the round "i" at the right end of the row, for the cards that have none in their footer
    var info: InfoRef?
    var body: some View {
        VStack(spacing: 10) {
            Text(text.uppercased())
                .font(.system(size: 12, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(Theme.text)
                .padding(.horizontal, info == nil ? 0 : 30)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
                // an overlay, so the button never makes the row taller
                .overlay(alignment: .trailing) {
                    if let info { InfoButton(ref: info) }
                }
            HockeyRule()
        }
    }
}

/// A head-and-shoulders picture that stands on the rule under it. The league's pictures have no
/// background, so nothing is clipped. The initials badge stands in when there is no picture.
struct HockeyCutout: View {
    let name: String
    let url: URL?
    var size: CGFloat = 92

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit().frame(width: size, height: size)
                    } else {
                        PlayerBadge(name: name, size: 56).padding(.bottom, 12)
                    }
                }
            } else {
                PlayerBadge(name: name, size: 56).padding(.bottom, 12)
            }
        }
        .frame(width: size, height: size, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

// MARK: - Shot chart

private enum ChartView: String, Hashable { case player, edge, defense }

private struct ZoneTag {
    let value: String
    /// +1 green up-triangle, -1 red down-triangle, 0 none
    let arrow: Int
    let spoken: String
}

struct HockeyShotChartCard: View {
    let h: HockeyContext
    @ObservedObject var m: DetailModel
    /// the player's name as the rest of the card shows it
    let name: String
    @State private var view = ChartView.player
    @State private var window = HockeyWindow.szn
    /// 0 = Shot Chart, 1 = Scoring Chart
    @State private var page = 0

    private var oppName: String { h.oppName }
    /// the Scoring Chart is the second page, and only exists when the tables carry goals by zone
    private var goals: Bool { page == 1 && h.hasGoalChart }
    private var noun: String { goals ? "goals" : "shot attempts" }

    private var tags: [ZoneTag] {
        let goals = goals
        return (0..<9).map { i in
            let zone = Hockey.zoneSpoken[i]
            switch view {
            case .player:
                guard let pct = h.sharePercent(window, i, goals: goals) else { return ZoneTag(value: "–", arrow: 0, spoken: "\(zone): no \(noun)") }
                return ZoneTag(value: "\(pct)%", arrow: 0, spoken: "\(zone): \(pct) percent of \(noun)")
            case .defense:
                guard let r = h.rank(window, i, goals: goals) else { return ZoneTag(value: "–", arrow: 0, spoken: "\(zone): no ranking") }
                let a = r >= 23 ? 1 : r <= 10 ? -1 : 0
                return ZoneTag(value: Fmt.ordinal(r), arrow: a, spoken: "\(zone): \(h.opp) ranks \(Fmt.ordinal(r)) in \(noun) allowed"
                               + (a > 0 ? ", an advantage for the player" : a < 0 ? ", an advantage for the defense" : ""))
            case .edge:
                guard let e = h.edge(window, i, goals: goals) else { return ZoneTag(value: "–", arrow: 0, spoken: "\(zone): no edge") }
                let a = e > 0.6 ? 1 : e < 0.4 ? -1 : 0
                let text = e >= 1 ? "1.000" : String(format: "%.3f", e).replacingOccurrences(of: "0.", with: ".")
                return ZoneTag(value: text, arrow: a, spoken: "\(zone): edge \(text)"
                               + (a > 0 ? ", favors the player" : a < 0 ? ", favors the defense" : ""))
            }
        }
    }

    private var windowCaption: String {
        switch window {
        case .szn: return h.skater.season
        case .h2h: return "H2H · This Season and Last"
        default: return "\(window.rawValue) · \(h.skater.season)"
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            HockeyCardTitle(text: goals ? "Scoring Chart" : "Shot Chart")
            header
            PillSegmented(options: [PillOption(value: ChartView.player, title: name),
                                    PillOption(value: ChartView.edge, title: "Edge"),
                                    PillOption(value: ChartView.defense, title: "\(h.opp) Defense")],
                          selection: $view, fitted: true)
                .accessibilityIdentifier("hockey.chart.view")
            PillSegmented(options: HockeyWindow.allCases.map { PillOption(value: $0, title: $0.rawValue) },
                          selection: $window, compact: true)
                .accessibilityIdentifier("hockey.chart.window")
            HockeyRink(tags: tags)
                .id(page)
                .transition(.opacity)
                // a swipe left or right on the rink turns the page; vertical drags still scroll the card
                .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { v in
                    guard h.hasGoalChart, abs(v.translation.width) > abs(v.translation.height) * 1.5, abs(v.translation.width) > 40 else { return }
                    go(v.translation.width < 0 ? 1 : 0)
                })
            if view != .defense, h.attempts(window, goals: goals) == 0 {
                Text(goals ? "No goals in these games." : "No shot attempts in these games.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.mute)
            }
            footer
        }
        .card()
        .onChange(of: h.hasGoalChart) { _, has in if !has { page = 0 } }
    }

    private func go(_ to: Int) {
        guard to != page else { return }
        withAnimation(.snappy(duration: 0.25)) { page = to }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                HockeyHeadshot(name: name, url: h.skater.headshot, size: 52)
                Text(name)
                    .font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text)
                    .lineLimit(2).minimumScaleFactor(0.8)
                if let t = h.lastTen {
                    Text("\(Hockey.h1(t.pts)) Pts/G, \(Hockey.h1(t.toi)) TOI")
                        .font(.system(size: 12)).foregroundStyle(Theme.mute)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Text("VS").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.mute).padding(.top, 18)
            VStack(alignment: .trailing, spacing: 4) {
                HockeyLogoDisc(code: h.opp, size: 52)
                Text(oppName)
                    .font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text)
                    .multilineTextAlignment(.trailing).lineLimit(2).minimumScaleFactor(0.8)
                if let v = h.ptsAllowed {
                    Text("\(Hockey.h1(v)) Pts Allowed").font(.system(size: 12)).foregroundStyle(Theme.mute)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityElement(children: .combine)
        }
    }

    /// the caption on the left, the page dots in the middle, the round "i" on the right
    private var footer: some View {
        FooterRow(showMiddle: h.hasGoalChart) {
            caption
        } middle: {
            dots
        } trailing: {
            InfoButton(ref: h.info("hkShot", m, name: name), size: 36)
        }
    }

    private var dots: some View {
        HStack(spacing: 0) {
            ForEach(0..<2, id: \.self) { i in
                Button { go(i) } label: {
                    Circle().fill(page == i ? Theme.text : Theme.mute.opacity(0.45))
                        .frame(width: 7, height: 7)
                        .frame(width: 24, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Page \(i + 1)")
                .accessibilityAddTraits(page == i ? .isSelected : [])
                .accessibilityIdentifier("hockey.chart.page\(i + 1)")
            }
        }
    }

    private func key(_ dir: Int, _ text: String) -> some View {
        HStack(spacing: 4) {
            HockeyTriangle(dir: dir, size: 8)
            Text(text).font(.system(size: 12)).foregroundStyle(Theme.mute)
        }
    }

    @ViewBuilder
    private var caption: some View {
        let h2h = window == .h2h ? " · This Season and Last" : ""
        switch view {
        case .player:
            VStack(alignment: .leading, spacing: 1) {
                Text(goals ? "Share of Goals by Zone" : "Share of Shot Attempts by Zone")
                Text(windowCaption)
            }
            .font(.system(size: 12)).foregroundStyle(Theme.mute)
            .fixedSize(horizontal: false, vertical: true)
        case .defense, .edge:
            VStack(alignment: .leading, spacing: 2) {
                key(1, "ADV Player")
                key(-1, "ADV Defense")
                Text((view == .edge ? (goals ? "Share of Goals Weighted by Defense Rank" : "Share of Attempts Weighted by Defense Rank")
                                    : (goals ? "League Rank in Goals Allowed by Zone" : "League Rank in Shot Attempts Allowed by Zone")) + h2h)
                    .font(.system(size: 12)).foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Three things on one row: one at the left, one in the exact middle, one at the right. The one at
/// the left gets the room between the left edge and the middle one, and wraps to fit it.
struct FooterRow<Leading: View, Middle: View, Trailing: View>: View {
    let leading: Leading
    let middle: Middle
    let trailing: Trailing
    let showMiddle: Bool

    init(showMiddle: Bool = true, @ViewBuilder leading: () -> Leading, @ViewBuilder middle: () -> Middle, @ViewBuilder trailing: () -> Trailing) {
        self.showMiddle = showMiddle
        self.leading = leading(); self.middle = middle(); self.trailing = trailing()
    }

    var body: some View {
        FooterLayout {
            leading
            // always three children; a middle piece that is not wanted is a zero-size spacer
            if showMiddle { middle } else { Color.clear.frame(width: 0, height: 0) }
            trailing
        }
    }
}

private struct FooterLayout: Layout {
    private func parts(_ subviews: Subviews) -> (lead: LayoutSubview, mid: LayoutSubview, trail: LayoutSubview) {
        (subviews[0], subviews[1], subviews[2])
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (l, m, t) = parts(subviews)
        let width = proposal.width ?? 300
        let mw = m.sizeThatFits(.unspecified).width, tw = t.sizeThatFits(.unspecified).width
        // with no middle piece the left one may use everything but the right one
        let room = mw > 0 ? max(width / 2 - mw / 2 - 6, 40) : max(width - tw - 8, 40)
        let lh = l.sizeThatFits(ProposedViewSize(width: room, height: nil)).height
        return CGSize(width: width, height: max(lh, m.sizeThatFits(.unspecified).height, t.sizeThatFits(.unspecified).height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (l, m, t) = parts(subviews)
        let mSize = m.sizeThatFits(.unspecified), tSize = t.sizeThatFits(.unspecified)
        let room = mSize.width > 0 ? max(bounds.width / 2 - mSize.width / 2 - 6, 40) : max(bounds.width - tSize.width - 8, 40)
        l.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(width: room, height: nil))
        if mSize.width > 0 { m.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: .unspecified) }
        t.place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: .unspecified)
    }
}

/// The attacking end of the rink with the nine zone tags over it.
private struct HockeyRink: View {
    let tags: [ZoneTag]

    private static let cols: [CGFloat] = [0.13, 0.5, 0.87]
    private static let rows: [CGFloat] = [0.30, 0.60, 0.89]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, hh = geo.size.height
            ZStack {
                Canvas { ctx, size in
                    let line = GraphicsContext.Shading.color(Theme.mute.opacity(0.6))
                    let goalY = size.height * 0.10
                    // net, goal line, crease
                    ctx.stroke(Path(roundedRect: CGRect(x: size.width * 0.425, y: 1, width: size.width * 0.15, height: goalY - 1), cornerRadius: 7), with: line, lineWidth: 1)
                    var rule = Path()
                    rule.move(to: CGPoint(x: 0, y: goalY)); rule.addLine(to: CGPoint(x: size.width, y: goalY))
                    rule.move(to: CGPoint(x: 0, y: size.height - 1)); rule.addLine(to: CGPoint(x: size.width, y: size.height - 1))
                    ctx.stroke(rule, with: line, lineWidth: 1)
                    var crease = Path()
                    crease.addArc(center: CGPoint(x: size.width / 2, y: goalY), radius: size.width * 0.105,
                                  startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
                    ctx.stroke(crease, with: line, lineWidth: 1)
                    // face-off circles
                    let r = size.width * 0.122
                    for cx in [size.width * 0.25, size.width * 0.75] {
                        let cy = size.height * 0.44
                        ctx.stroke(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: line, lineWidth: 1)
                        ctx.fill(Path(ellipseIn: CGRect(x: cx - 2.5, y: cy - 2.5, width: 5, height: 5)), with: line)
                        var hash = Path()
                        for side in [-1.0, 1.0] {
                            for dy in [-0.035, 0.035] {
                                let x = cx + side * r
                                hash.move(to: CGPoint(x: x - 5, y: cy + size.height * dy))
                                hash.addLine(to: CGPoint(x: x + 5, y: cy + size.height * dy))
                            }
                        }
                        ctx.stroke(hash, with: line, lineWidth: 1)
                    }
                }
                ForEach(0..<9, id: \.self) { i in
                    tag(i).position(x: Self.cols[i % 3] * w, y: Self.rows[i / 3] * hh)
                }
            }
        }
        .aspectRatio(1 / 0.66, contentMode: .fit)
        .accessibilityElement(children: .contain)
    }

    private func tag(_ i: Int) -> some View {
        let t = tags[i]
        // SLOT and POINT sit over the open ice; the rest sit over lines
        let boxed = i != 4 && i != 7
        return VStack(spacing: 0) {
            Text(Hockey.zoneLabels[i]).font(.system(size: 9, weight: .medium)).foregroundStyle(Theme.mute)
            HStack(spacing: 2) {
                if t.arrow != 0 { HockeyTriangle(dir: t.arrow, size: 8) }
                Text(t.value).font(.system(size: 17, weight: .bold)).monospacedDigit().foregroundStyle(Theme.text)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(boxed ? Theme.chip : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t.spoken)
        .accessibilityIdentifier("hockey.zone.\(i)")
    }
}

// MARK: - Shot outcomes

struct HockeyOutcomesCard: View {
    let h: HockeyContext
    /// the player's name as the rest of the card shows it
    let name: String
    @ObservedObject var m: DetailModel
    let open: () -> Void
    private var row: Prop { m.row }

    private static let green = Theme.ok
    private static let orange = Color.orange
    private static let blue = Color.blue

    private struct Line: Identifiable {
        let id: String
        let color: Color
        let pct: Double
        let avg: Double?
        /// +1 when more of this outcome is good for the shooter
        let sense: Double
    }

    var body: some View {
        let o = h.outcomes
        let total = o.onGoal + o.blocked + o.missed
        if total > 0 {
            let avg = h.positionAverage
            let lines = [Line(id: "On Goal", color: Self.green, pct: 100 * o.onGoal / total, avg: avg?.onGoal, sense: 1),
                         Line(id: "Blocked", color: Self.orange, pct: 100 * o.blocked / total, avg: avg?.blocked, sense: -1),
                         Line(id: "Missed", color: Self.blue, pct: 100 * o.missed / total, avg: avg?.missed, sense: -1)]
            VStack(spacing: 12) {
                HockeyCardTitle(text: "Shot Outcomes")
                header(games: o.games, attempts: Int(total))
                DonutChart(slices: lines.map { ($0.id, $0.pct, $0.color) })
                    .frame(width: 200, height: 200)
                    .padding(.vertical, 4)
                table(lines)
                HStack {
                    pill
                    Spacer(minLength: 8)
                    InfoButton(ref: h.info("hkOutcomes", m, name: name), size: 36)
                }
            }
            .card()
        }
    }

    private func header(games: Int, attempts: Int) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        HockeyLogo(code: h.own, size: 26)
                        // its own width, always: beside the two shorter lines under it the stack would
                        // otherwise squeeze the name down to their width
                        Text(name).font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.text)
                            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.bottom, 6)
                    Text("\(games) \(games == 1 ? "Game" : "Games")")
                    Text("\(attempts) Shot \(attempts == 1 ? "Attempt" : "Attempts")")
                }
                .font(.system(size: 14)).foregroundStyle(Theme.mute)
                .accessibilityElement(children: .combine)
                .padding(.bottom, 12)
                .layoutPriority(1)
                Spacer(minLength: 8)
                HockeyCutout(name: name, url: h.skater.headshot)
            }
            HockeyRule()
        }
    }

    private func table(_ lines: [Line]) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("OUTCOME").frame(maxWidth: .infinity, alignment: .leading)
                Text("%ATT").frame(width: 62, alignment: .trailing)
                Text("POS AVG").frame(width: 66, alignment: .trailing)
                Text("DIFF").frame(width: 62, alignment: .trailing)
            }
            .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.mute)
            .padding(.bottom, 6)
            .accessibilityHidden(true)
            ForEach(lines) { l in
                Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1)
                HStack {
                    HStack(spacing: 8) {
                        Circle().fill(l.color).frame(width: 10, height: 10)
                        Text(l.id).foregroundStyle(Theme.text)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(Hockey.h1(l.pct))%").frame(width: 62, alignment: .trailing).foregroundStyle(Theme.text)
                    Text(l.avg.map { "\(Hockey.h1($0))%" } ?? "–").frame(width: 66, alignment: .trailing).foregroundStyle(Theme.mute)
                    diff(l).frame(width: 62, alignment: .trailing)
                }
                .font(.system(size: 14)).monospacedDigit()
                .padding(.vertical, 9)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken(l))
            }
        }
    }

    private func diffValue(_ l: Line) -> Double? {
        l.avg.map { (l.pct - $0) }
    }

    @ViewBuilder
    private func diff(_ l: Line) -> some View {
        if let d = diffValue(l) {
            let shown = (d * 10 + 0.0000001).rounded() / 10
            HStack(spacing: 3) {
                Text(Hockey.signed1(d)).foregroundStyle(Theme.text)
                if shown != 0 { HockeyTriangle(dir: shown * l.sense > 0 ? 1 : -1, size: 9) }
            }
        } else {
            Text("–").foregroundStyle(Theme.mute)
        }
    }

    private func spoken(_ l: Line) -> String {
        var s = "\(l.id): \(Hockey.h1(l.pct)) percent of attempts"
        if let a = l.avg, let d = diffValue(l) {
            let shown = (d * 10 + 0.0000001).rounded() / 10
            s += ", position average \(Hockey.h1(a)) percent, difference \(Hockey.signed1(d))"
            if shown != 0 { s += shown * l.sense > 0 ? ", good for the shooter" : ", bad for the shooter" }
        }
        return s
    }

    private var pill: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                ZStack(alignment: .leading) {
                    HockeyHeadshot(name: name, url: h.skater.headshot, size: 34)
                    HockeyLogoDisc(code: h.opp, size: 34).offset(x: 22)
                }
                .frame(width: 56, height: 34, alignment: .leading)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Matchup Insights").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                    let when = Fmt.gameTime(row.gameTime)
                    if !when.isEmpty {
                        Text(when).font(.system(size: 12)).foregroundStyle(Theme.mute)
                    }
                }
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.mute)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .background(Theme.chip, in: Capsule())
            .overlay(Capsule().stroke(Theme.line.opacity(0.5), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Matchup Insights, \(name) versus \(h.oppName)")
        .accessibilityHint("Opens the matchup page.")
        .accessibilityIdentifier("hockey.matchup.open")
    }
}

/// Three slices from 12 o'clock, clockwise, with the whole percent written inside the ring.
struct DonutChart: View {
    let slices: [(name: String, pct: Double, color: Color)]

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let ring = size * 0.2
            let radius = (size - ring) / 2
            let total = max(slices.reduce(0) { $0 + $1.pct }, 0.0001)
            let centre = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let spans: [(start: Double, end: Double)] = {
                var at = -90.0
                return slices.map { s in
                    let from = at
                    at += 360 * s.pct / total
                    return (from, at)
                }
            }()
            ZStack {
                ForEach(Array(slices.enumerated()), id: \.offset) { i, s in
                    Path { p in
                        p.addArc(center: centre, radius: radius, startAngle: .degrees(spans[i].start), endAngle: .degrees(spans[i].end), clockwise: false)
                    }
                    .stroke(s.color, style: StrokeStyle(lineWidth: ring, lineCap: .butt))
                    if s.pct / total >= 0.04 {
                        let mid = (spans[i].start + spans[i].end) / 2 * .pi / 180
                        Text("\(Int(s.pct.rounded()))%")
                            .font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                            .position(x: centre.x + radius * cos(mid), y: centre.y + radius * sin(mid))
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Shot outcomes: " + slices.map { "\($0.name) \(Int($0.pct.rounded())) percent" }.joined(separator: ", "))
        .accessibilityIdentifier("hockey.outcomes.donut")
    }
}
