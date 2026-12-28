import SwiftUI

struct DetailView: View {
    @StateObject private var m: DetailModel
    @EnvironmentObject private var board: BoardModel
    @EnvironmentObject private var ref: RefData
    @EnvironmentObject private var slip: SlipStore
    @EnvironmentObject private var prefs: Prefs
    let siblings: [Prop]

    init(row: Prop, side: Side, siblings: [Prop]) {
        _m = StateObject(wrappedValue: DetailModel(row: row, side: side))
        self.siblings = siblings
    }

    /// One tab per stat this player has on the board for the same game.
    private var statTabs: [Prop] {
        var seen = Set<String>()
        return siblings.filter { seen.insert($0.stat).inserted }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if statTabs.count > 1 { siblingTabs }
                hero
                tiles
                ChartCard(m: m)
                GameFiltersCard(m: m)
                BooksCard(m: m)
                FormCard(m: m)
                MatchupCard(m: m)
                OppStatCard(m: m)
                LineMoveCard(m: m)
                ZonesCard(m: m)
                TrendsCard(m: m)
                PlayedCard(m: m)
                TeammatesCard(m: m)
                RosterInsightsCard(m: m)
                InjuryCard(m: m)
                LineupCard(m: m)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 30)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle(m.row.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    slip.toggle(m.row, side: m.side)
                } label: {
                    Image(systemName: slip.contains(m.row, side: m.side) ? "checkmark.circle.fill" : "plus.circle")
                }
                .disabled(!slip.canAdd(m.row, side: m.side))
                .accessibilityLabel(slip.contains(m.row, side: m.side) ? "Remove from my picks" : "Add to my picks")
                Button {
                    Task { await board.toggleWatch(m.row) }
                } label: {
                    Image(systemName: board.isWatched(m.row) ? "star.fill" : "star")
                }
                .tint(Theme.star)
                .accessibilityLabel(board.isWatched(m.row) ? "Remove from watchlist" : "Add to watchlist")
            }
        }
        .task { await m.load() }
    }

    private var siblingTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(statTabs) { p in
                    ChipButton(title: Fmt.prettyStat(p.stat), selected: p.stat == m.row.stat, small: true) {
                        let exact = siblings.first { $0.stat == p.stat && $0.isMain } ?? p
                        m.show(exact, side: board.filters.side(for: exact))
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                PlayerBadge(name: m.row.player, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Fmt.prettyStat(m.row.stat))
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    HStack(spacing: 4) {
                        LogoView(url: ref.logo(for: m.row), size: 14)
                        Text([m.row.team, m.row.game].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.mute)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            if let when = m.row.gameTime {
                Text(Fmt.gameTime(when)).font(.system(size: 12)).foregroundStyle(Theme.mute)
            }
            if let g = board.groupPicks[m.row.groupKey], g.n > 0 {
                Text("Starred by \(g.who.joined(separator: ", "))")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.mute)
            }
            Picker("Side", selection: $m.side) {
                Text("Over \(m.row.lineText)").tag(Side.over)
                Text("Under \(m.row.lineText)").tag(Side.under)
            }
            .pickerStyle(.segmented)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }

    private var tiles: some View {
        HStack(spacing: 8) {
            tile("LINE", m.row.lineText.isEmpty ? "–" : m.row.lineText)
            tile("AVG", m.average.map { Fmt.f1($0) } ?? "–")
            tile("MEDIAN", m.median.map { Fmt.num($0) } ?? "–")
            tile("HIT RATE", Fmt.pct(m.pct))
        }
        .card(10)
    }

    private func tile(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.mute)
            Text(value).font(.system(size: 16, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.text)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Chart

struct BarChart: View {
    /// oldest to newest
    let bars: [GameVal]
    let line: Double
    let side: Side
    /// for showing opponents with the abbreviations used everywhere else ("GSW", not "GS")
    let sport: String
    @Binding var selected: Int?

    private let height: CGFloat = 190
    private var top: Double { max(line * 1.6, bars.map(\.value).max() ?? 1, 1) }
    private var plot: CGFloat { height - 18 }
    private var spacing: CGFloat { bars.count > 30 ? 1 : bars.count > 12 ? 2 : 4 }
    private var showLabels: Bool { bars.count <= 12 && bars.contains { !$0.meta.isEmpty } }

    private func wins(_ v: Double) -> Bool { side == .over ? v > line : v < line }

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topLeading) {
                HStack(alignment: .bottom, spacing: spacing) {
                    ForEach(Array(bars.enumerated()), id: \.offset) { i, g in
                        bar(i, g)
                    }
                }
                .frame(height: height)
                GeometryReader { geo in
                    let y = height - CGFloat(line / top) * plot
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: geo.size.width, y: y))
                    }
                    .stroke(Theme.rule, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                    Text(Fmt.num(line))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.rule)
                        .padding(.horizontal, 3)
                        .background(Theme.panel.opacity(0.85), in: RoundedRectangle(cornerRadius: 3))
                        .position(x: 16, y: max(8, y - 10))
                }
                .frame(height: height)
                .allowsHitTesting(false)
            }
            if showLabels {
                HStack(alignment: .top, spacing: spacing) {
                    ForEach(Array(bars.enumerated()), id: \.offset) { _, g in
                        VStack(spacing: 0) {
                            Text(g.date)
                            Text(g.isAway ? "@" : "vs")
                            Text(Teams.display(g.opp, sport: sport))
                        }
                        .font(.system(size: 8))
                        .foregroundStyle(Theme.mute)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            Text("oldest ← games → newest")
                .font(.system(size: 11))
                .foregroundStyle(Theme.mute)
        }
    }

    private func bar(_ i: Int, _ g: GameVal) -> some View {
        let win = wins(g.value)
        return VStack(spacing: 2) {
            if bars.count <= 20 {
                Text(Fmt.num(g.value))
                    .font(.system(size: bars.count > 10 ? 9 : 12, weight: .semibold))
                    .foregroundStyle(win ? Theme.good : Theme.bad)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            RoundedRectangle(cornerRadius: bars.count > 30 ? 1 : 3)
                .fill(win ? Theme.good : Theme.bad)
                .frame(height: max(2, CGFloat(g.value / top) * plot))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .opacity(selected == nil || selected == i ? 1 : 0.35)
        .contentShape(Rectangle())
        .onTapGesture { selected = selected == i ? nil : i }
        .accessibilityElement()
        .accessibilityLabel("\(g.date) \(g.isAway ? "at" : "versus") \(Teams.display(g.opp, sport: sport)): \(Fmt.num(g.value)), \(win ? "hit" : "missed")")
    }
}

struct ChartCard: View {
    @ObservedObject var m: DetailModel
    @EnvironmentObject private var ref: RefData

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Fmt.pct(m.pct))
                    .font(.system(size: 30, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.text)
                Text(summary)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.mute)
                    .lineLimit(2)
            }
            windows
            if !m.loaded {
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            } else if m.bars.isEmpty {
                Text("No game history for this player and stat\(m.window == "H2H" ? " against this opponent" : m.filtersActive ? " with these filters" : "").")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.mute)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                BarChart(bars: m.bars, line: m.line, side: m.side, sport: m.row.sport, selected: $m.selected)
                if let i = m.selected, i < m.bars.count { tip(m.bars[i]) }
            }
        }
        .card()
    }

    private var summary: String {
        let span = m.window == "Season" || m.window == "Prev" ? "\(m.label(m.window)) season" : m.window
        var parts = ["\(m.hits) of \(m.sample.count)", "\(span) vs \(m.row.lineText)"]
        if let md = m.median { parts.append("\(Fmt.num(md)) median") }
        if let avg = m.average { parts.append("\(Fmt.f1(avg)) avg") }
        return parts.joined(separator: " · ")
    }

    private var windows: some View {
        HStack(spacing: 4) {
            ForEach(DetailModel.windowKeys, id: \.self) { key in
                Button {
                    m.window = key
                } label: {
                    VStack(spacing: 2) {
                        Text(key == "Prev" ? "Last yr" : key)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.mute)
                        Text(Fmt.pct(m.rate(for: key)))
                            .font(.system(size: 14, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.text)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(m.window == key ? Theme.fill : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(m.window == key ? Theme.accent : .clear, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(m.label(key)) \(Fmt.pct(m.rate(for: key)))")
                .accessibilityAddTraits(m.window == key ? .isSelected : [])
            }
        }
    }

    /// Details for the tapped bar: the game, the value, how it finished against the line, and
    /// (when the defence tables cover it) where that opponent ranks against this position.
    private func tip(_ g: GameVal) -> some View {
        let diff = ((g.value - m.line) * 100).rounded() / 100
        let result = diff > 0 ? "Over" : diff < 0 ? "Under" : "Push"
        let color = diff > 0 ? Theme.good : diff < 0 ? Theme.bad : Theme.mute
        let rank = m.position.flatMap { ref.rank(sport: m.row.sport, stat: m.row.stat, pos: $0, teamKey: g.opp) }
        return VStack(spacing: 6) {
            if !g.meta.isEmpty {
                HStack(spacing: 6) {
                    Text(g.date).fontWeight(.semibold)
                    Text(g.isAway ? "@" : "vs").foregroundStyle(Theme.mute)
                    LogoView(url: ref.logo(team: g.opp, sport: m.row.sport), size: 16)
                    Text(Teams.display(g.opp, sport: m.row.sport)).fontWeight(.semibold)
                }
            } else {
                Text(m.window == "Prev" ? "Last season" : "Game").fontWeight(.semibold)
            }
            HStack {
                Text(Fmt.prettyStat(m.row.stat)).foregroundStyle(Theme.mute)
                Spacer()
                Text(Fmt.num(g.value)).fontWeight(.bold)
            }
            HStack {
                Text("Line \(m.row.lineText)").foregroundStyle(Theme.mute)
                Spacer()
                Text(diff == 0 ? result : "\(result) \(diff > 0 ? "+" : "")\(Fmt.num(diff))").fontWeight(.bold).foregroundStyle(color)
            }
            if let rank {
                HStack {
                    Text("Opponent rank").foregroundStyle(Theme.mute)
                    Spacer()
                    Text(Fmt.ordinal(rank.rank))
                        .fontWeight(.bold)
                        .foregroundStyle(Double(rank.rank) >= Double(rank.count) * 2 / 3 ? Theme.good : Double(rank.rank) <= Double(rank.count) / 3 ? Theme.bad : Theme.text)
                }
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(Theme.text)
        .padding(10)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Game filters

struct GameFiltersCard: View {
    @ObservedObject var m: DetailModel
    @EnvironmentObject private var ref: RefData

    private var hasLog: Bool { m.data.games.contains { !$0.meta.isEmpty } }
    private var hasDvP: Bool { ref.dvp[m.row.sport.lowercased()] != nil && m.position != nil }

    var body: some View {
        if m.loaded && hasLog {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "Game filters")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ChipButton(title: "Home", selected: m.homeAway == "Home", small: true) {
                            m.homeAway = m.homeAway == "Home" ? "" : "Home"
                        }
                        ChipButton(title: "Away", selected: m.homeAway == "Away", small: true) {
                            m.homeAway = m.homeAway == "Away" ? "" : "Away"
                        }
                        if m.isBasketball && m.card != nil {
                            ChipButton(title: "Back-to-back", selected: m.b2bOnly, small: true) { m.b2bOnly.toggle() }
                        }
                    }
                }
                if m.isBasketball && m.card != nil {
                    HStack {
                        Text("Minutes at least").font(.system(size: 14)).foregroundStyle(Theme.text)
                        Spacer()
                        TextField(m.averageMinutes.map { "avg \($0)" } ?? "any", text: $m.minMinutes)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                    }
                    if hasDvP {
                        HStack {
                            Text("Opponent's defense").font(.system(size: 14)).foregroundStyle(Theme.text)
                            Spacer()
                            Picker("Opponent's defense", selection: $m.dvpTier) {
                                Text("Any").tag("")
                                Text("Weak (21st to 30th)").tag("W")
                                Text("Average (11th to 20th)").tag("A")
                                Text("Strong (1st to 10th)").tag("S")
                            }
                            .labelsHidden()
                        }
                    }
                    if !m.mateOptions.isEmpty {
                        HStack {
                            Text("Without teammate").font(.system(size: 14)).foregroundStyle(Theme.text)
                            Spacer()
                            Picker("Without teammate", selection: $m.without) {
                                Text("Anyone").tag("")
                                ForEach(m.mateOptions) { mate in Text(mate.player).tag(mate.player) }
                            }
                            .labelsHidden()
                        }
                    }
                }
                if m.filtersActive {
                    HStack {
                        Text("Showing \(m.baseGames.count) of \(m.data.games.count) games")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.mute)
                        Spacer()
                        Button("Clear all") { m.clearFilters() }.font(.system(size: 13, weight: .medium))
                    }
                }
            }
            .card()
        }
    }
}

// MARK: - Books

struct BooksCard: View {
    @ObservedObject var m: DetailModel
    @EnvironmentObject private var slip: SlipStore
    @EnvironmentObject private var prefs: Prefs

    var body: some View {
        if !m.row.prices.isEmpty {
            let best = m.row.priceInfo(m.side)
            VStack(spacing: 0) {
                CardTitle(text: "Books")
                HStack {
                    Spacer()
                    Text("OVER").frame(width: 64, alignment: .trailing)
                    Text("UNDER").frame(width: 64, alignment: .trailing)
                    Color.clear.frame(width: 36, height: 1)
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.mute)
                .padding(.top, 6)
                ForEach(m.row.prices) { bp in
                    let isBest = best?.book == bp.book && (best?.count ?? 0) > 1
                    let picked = slip.picks.contains { $0.id == SlipStore.id(m.row, m.side) && $0.book == bp.book }
                    HStack {
                        Text(Books.name(bp.book)).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text)
                        if isBest { TagText(text: "BEST", color: Theme.ok) }
                        Spacer()
                        price(bp.over, strong: m.side == .over)
                        price(bp.under, strong: m.side == .under)
                        Button {
                            slip.toggle(m.row, side: m.side, book: bp.book)
                        } label: {
                            Image(systemName: picked ? "checkmark.circle.fill" : "plus.circle")
                                .font(.system(size: 20))
                                .frame(width: 36, height: 36)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(bp.odds(m.side) == nil ? Theme.mute.opacity(0.4) : Theme.accent)
                        .disabled(bp.odds(m.side) == nil)
                        .accessibilityLabel(picked ? "Remove \(Books.name(bp.book)) pick" : "Add to my picks at \(Books.name(bp.book))")
                    }
                    .padding(.vertical, 3)
                    .overlay(alignment: .top) { Rectangle().fill(Theme.fill).frame(height: 1) }
                }
                if let best, best.gap >= 0.02 {
                    Text("\(Books.name(best.book)) is \(Fmt.f1(best.gap * 100)) points better than the middle of these \(best.count) books for the \(m.side.label).")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.mute)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 8)
                }
            }
            .card()
        }
    }

    private func price(_ american: String?, strong: Bool) -> some View {
        Text(american == nil ? "–" : prefs.price(american))
            .font(.system(size: 15, weight: strong ? .bold : .regular))
            .monospacedDigit()
            .foregroundStyle(strong ? Theme.text : Theme.mute)
            .frame(width: 64, alignment: .trailing)
    }
}

// MARK: - Form

struct FormCard: View {
    @ObservedObject var m: DetailModel

    var body: some View {
        let recent = Array(m.data.games.prefix(10).map(\.value))
        if recent.count >= 4, m.row.line != nil {
            let hits = recent.filter { m.wins($0) }.count
            let a5 = Fmt.mean(Array(recent.prefix(5)))
            let rest = Array(recent.dropFirst(5))
            let before = Fmt.mean(rest)
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(text: "Form")
                Text("\(Fmt.lastName(m.row.name)) has gone **\(m.side.label.lowercased()) \(m.row.lineText)** in **\(hits) of the last \(recent.count)** (\(Int((100 * Double(hits) / Double(recent.count)).rounded()))%).")
                if !rest.isEmpty, abs(a5 - before) / (before == 0 ? 1 : abs(before)) >= 0.12 {
                    Text("Averaging **\(Fmt.f1(a5))** over the last 5, \(a5 > before ? "up" : "down") from **\(Fmt.f1(before))** before that.")
                }
            }
            .font(.system(size: 14))
            .foregroundStyle(Theme.text)
            .card()
        }
    }
}
