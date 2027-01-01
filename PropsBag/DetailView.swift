import SwiftUI

// MARK: - The prop card
// Laid out in two parts. The top part stays put: who the player is, the bar that picks which games
// are counted (H2H, L5, L10, L20, this season, last season) and one tab for each of the player's
// props. Everything under it scrolls: the numbers and chart for the chosen prop, then one card per
// topic.

struct DetailView: View {
    @StateObject private var m: DetailModel
    @EnvironmentObject private var board: BoardModel
    @EnvironmentObject private var ref: RefData
    @EnvironmentObject private var prefs: Prefs
    let siblings: [Prop]
    @State private var showTeamInfo = false
    @State private var showFilters = false
    @State private var showMatchup = false
    @State private var showPosRank = false
    @State private var gamePage: GameRoute?
    /// a college Team page, opened from the team name at the top of the card
    @State private var collegeTeam: CollegeTeamRoute?
    /// bars already asked about that turned out to have no game page: they keep the small bubble
    @State private var noGamePage: Set<String> = []
    @State private var gameTask: Task<Void, Never>?

    /// the first card of the screen, where a tap in Also Trending brings the screen back to
    private static let topID = "detail.top"
    /// the Matchup Overview card, where the main card's Matchup tile scrolls to
    private static let matchupID = "detail.matchup"

    init(row: Prop, side: Side, siblings: [Prop]) {
        _m = StateObject(wrappedValue: DetailModel(row: row, side: side))
        self.siblings = siblings
    }

    /// Team Breakdown is offered when it has something to show: team records and rankings, a projected
    /// lineup, or an injury report.
    private var hasTeamInfo: Bool {
        m.teamCompare(ref.teamTable(m.row.sport)) != nil || m.lineups.contains { $0 != nil } || !ref.injuries(for: m.row).isEmpty
    }

    /// One tab per stat this player has on the board for the same game, most-used props first. On a hockey card hits,
    /// blocked shots and face-off wins come last, in that order, with a sportsbook's line or as tabs of his own
    /// (OwnLine.swift): the same place every time.
    private var statTabs: [Prop] {
        var seen = Set<String>()
        let all = m.props(orElse: siblings)
        let unique = (m.row.own || all.contains { $0.stat == m.row.stat } ? all : [m.row] + all).filter { seen.insert($0.stat).inserted }
        let sorted = unique.sorted { a, b in
            let ra = Fmt.statSortKey(a.stat, sport: m.row.sport), rb = Fmt.statSortKey(b.stat, sport: m.row.sport)
            return ra != rb ? ra < rb : Fmt.prettyStat(a.stat) < Fmt.prettyStat(b.stat)
        }
        var own = m.ownProps(board: all)
        if m.row.own, !own.contains(where: { $0.stat == m.row.stat }) { own.append(m.row) }   // the tab on screen stays
        var byStat: [String: Prop] = [:]
        for p in sorted + own where byStat[p.stat] == nil { byStat[p.stat] = p }
        return OwnLine.order(board: sorted.map(\.stat), own: own.map(\.stat), sport: m.row.sport).compactMap { byStat[$0] }
    }

    /// A tap on a bar: the small bubble shows at once, the way it always has, and the game's page follows when the
    /// server has one. A bar with no page behind it (an old meeting, a game not loaded yet) just keeps the bubble.
    private func openGame(_ args: GamePageArgs, bar: Int) -> Bool {
        let key = [args.sport, args.player, args.date, args.opp, args.window, String(args.newer)].joined(separator: "|")
        if noGamePage.contains(key) { return false }
        m.selected = bar
        gameTask?.cancel()
        gameTask = Task {
            let page = GamePageModel(args: args)
            await page.load()
            if Task.isCancelled { return }
            if page.game != nil {
                gamePage = GameRoute(model: page)
            } else if page.phase == .ready {
                noGamePage.insert(key)   // answered, and there is none; a request that failed is asked again on the next tap
            }
        }
        return true
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(spacing: 12) {
                StatisticsCard(m: m, siblings: siblings, onMatchup: {
                    // hockey and college have a Matchup page; elsewhere the tile brings the Matchup Overview card into view
                    if m.row.sport == "NHL" || m.row.sport == "NCAAB" { showMatchup = true }
                    else { withAnimation { proxy.scrollTo(DetailView.matchupID, anchor: .top) } }
                }, onPosRank: { showPosRank = true }, onGame: { openGame($0, bar: $1) }, onFilters: { showFilters = true })
                    .id(DetailView.topID)
                // Hockey: the shot chart sits right under the main card and Shot Outcomes right under the chart, ahead of
                // everything else on the card (asked for 2026-12-31).
                if m.row.sport == "NHL", let h = m.hockey {
                    HockeyShotChartCard(h: h, m: m, name: m.displayName)
                    HockeyOutcomesCard(h: h, name: m.displayName, m: m) { showMatchup = true }
                }
                // Matchup Overview sits right under the main card, above Also Trending, on every sport's card that has it
                MatchupCard(m: m)
                    .id(DetailView.matchupID)
                AlsoTrendingCard(m: m, siblings: siblings) { prop, side in
                    m.show(prop, side: side)
                    withAnimation { proxy.scrollTo(DetailView.topID, anchor: .top) }
                }
                CollegeFilterCard(m: m)
                SoccerFilterCard(m: m)
                FormCard(m: m)
                GameLogCard(m: m)
                ShotChartCard(m: m)
                MatchupInsightsCard(m: m)
                DefenseToolCard(m: m)
                OppStatCard(m: m)
                // the books sit right above Line Movement on every sport's card: prices, then how they moved
                BooksCard(m: m)
                LineMoveCard(m: m)
                TrendsCard(m: m)
                PlayedCard(m: m)
                TeammatesCard(m: m)
                RosterInsightsCard(m: m)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 30)
        }
        }
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .background(Theme.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .loudBack()
        .toolbar {
            // Team Breakdown and the My Picks star are two buttons, each with a background of its own. In one group,
            // or side by side with nothing between them, iOS 26 draws both inside a single capsule, which reads as
            // one button; the fixed gap is what tells it to draw two.
            if hasTeamInfo {
                // records, projected lineup, injuries and rankings live behind this button
                ToolbarItem(placement: .topBarTrailing) {
                    TeamInfoButton(plain: true) { showTeamInfo = true }
                }
                if #available(iOS 26.0, *) {
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                }
            }
            // a star is a pick, saved on the side this screen is showing. A tab of his own has no star: there is no
            // sportsbook's line to grade a pick against.
            if !m.row.own {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await board.toggleWatch(m.row, side: m.side) }
                    } label: {
                        Image(systemName: board.isWatched(m.row) ? "star.fill" : "star")
                    }
                    .tint(Theme.star)
                    .accessibilityLabel(board.isWatched(m.row) ? "Remove from My Picks" : "Add to My Picks")
                }
            }
        }
        .task { await m.load() }
        .navigationDestination(isPresented: $showMatchup) {
            if m.row.sport == "NCAAB", let c = m.college { CollegeMatchupPage(m: m, c: c).loudBack() }
            else if let h = m.hockey { HockeyMatchupPage(m: m, h: h).loudBack() }
        }
        .navigationDestination(isPresented: $showPosRank) {
            if let c = m.posRank { PosRankPage(card: c, ownName: m.displayName).loudBack() }
        }
        .navigationDestination(item: $collegeTeam) { CollegeTeamPage(key: $0.key).loudBack() }
        .navigationDestination(item: $gamePage) { GamePage(model: $0.model).loudBack() }
        .sheet(isPresented: $showTeamInfo) { TeamInfoSheet(m: m) }
        .sheet(isPresented: $showFilters) { GameFiltersSheet(m: m) }
        .playerLinks(closing: $showTeamInfo)
    }

    // MARK: The part that stays put

    /// "NOP @ TOR · Dec 28, 8:30 PM CT"
    private var gameLine: String {
        let teams = [m.row.team, m.row.matchupText].filter { !$0.isEmpty }.joined(separator: " ")
        return [teams, Fmt.gameTime(m.row.gameTime)].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var header: some View {
        VStack(spacing: 8) {
            VStack(spacing: 2) {
                // his photo when the card has one (hockey, college basketball), the initials disc otherwise and while it loads
                HockeyHeadshot(name: m.row.player, url: m.photo, size: 50)
                    .overlay(alignment: .bottomTrailing) {
                        if let logo = ref.logo(for: m.row) ?? m.soccer?.club?.logoURL {
                            LogoView(url: logo, size: 20)
                                .padding(2)
                                .background(Theme.panel, in: Circle())
                                .offset(x: 8, y: 3)
                        }
                    }
                    .padding(.bottom, 3)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(m.displayName)
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                    if let pos = m.positionTag {
                        Text(pos)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.mute)
                            .accessibilityLabel("Position \(pos)")
                    }
                }
                Text("\(Fmt.initialName(m.displayName)) - \(Fmt.prettyStat(m.row.stat))")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.mute)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if m.row.sport == "NCAAB", let c = m.college, !c.ownShort.isEmpty {
                    // the team's name opens its Team page
                    HStack(spacing: 4) {
                        Button { collegeTeam = CollegeTeamRoute(key: c.ownKey) } label: {
                            HStack(spacing: 2) {
                                Text(c.ownShort).fontWeight(.semibold)
                                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold))
                            }
                            .foregroundStyle(Theme.link)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(c.ownName). Opens the team page.")
                        .accessibilityIdentifier("college.team.link")
                        Text([m.row.matchupText, Fmt.gameTime(m.row.gameTime)].filter { !$0.isEmpty }.joined(separator: " · "))
                            .foregroundStyle(Theme.mute)
                    }
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                } else if !gameLine.isEmpty {
                    Text(gameLine)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.mute)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                if let g = board.groupPicks[m.row.groupKey], g.n > 0 {
                    Text("Starred by \(g.who.joined(separator: ", "))")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.mute)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 14)

            WindowBar(m: m) { showFilters = true }
                .padding(.horizontal, 14)

            if statTabs.count > 1 {
                UnderlineTabs(tabs: statTabs.map { TextTab(id: $0.stat, title: Fmt.shortStat($0.stat, sport: m.row.sport), spoken: Fmt.prettyStat($0.stat)) },
                              selection: m.row.stat) { stat in
                    // a stat opens on its regular line; the alternates are one tap away on the card
                    let all = m.props(orElse: siblings)
                    // (a stat no sportsbook posts opens as a tab of his own, on the line he last set)
                    guard let exact = all.first(where: { $0.stat == stat && $0.isMain }) ?? all.first(where: { $0.stat == stat })
                        ?? m.ownProps(board: all).first(where: { $0.stat == stat }) else { return }
                    m.show(exact, side: board.filters.side(for: exact))
                }
            }
            Rectangle().fill(Theme.line.opacity(0.7)).frame(height: 1)
        }
        .padding(.top, 2)
        .background(Theme.bg.ignoresSafeArea(edges: .top))
    }
}

// MARK: - The bar that picks which games are counted

struct WindowBar: View {
    @ObservedObject var m: DetailModel
    let onFilters: () -> Void
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                ForEach(DetailModel.windowKeys, id: \.self) { key in
                    let on = m.window == key
                    Button {
                        withAnimation(.snappy(duration: 0.24)) { m.window = key }
                    } label: {
                        Text(m.shortLabel(key))
                            .font(.system(size: 13, weight: .bold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundStyle(on ? Theme.onAccent : Theme.mute)
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .background {
                                if on {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(Theme.accent)
                                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.rim, lineWidth: Theme.edgeWidth))
                                        .matchedGeometryEffect(id: "window", in: pill)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("\(m.label(key)) \(Fmt.pct(m.rate(for: key)))")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(3)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.edge, lineWidth: Theme.edgeWidth))
            .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
            .sensoryFeedback(.selection, trigger: m.window)

            if m.canFilter {
                Button(action: onFilters) {
                    Image(systemName: "slider.vertical.3")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(m.filtersActive ? Theme.onAccent : Theme.text)
                        .frame(width: 44, height: 38)
                        .chipFill(RoundedRectangle(cornerRadius: 12, style: .continuous), on: m.filtersActive)
                        .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
                        .overlay(alignment: .topTrailing) {
                            if m.filterCount > 0 {
                                Text("\(m.filterCount)")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(minWidth: 16, minHeight: 16)
                                    .background(Theme.bad, in: Circle())
                                    .offset(x: 5, y: -5)
                            }
                        }
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(m.filterCount == 0 ? "Game Filters" : "Game Filters, \(m.filterCount) on")
            }
        }
    }
}

// MARK: - Statistics

/// The numbers for the chosen prop and games: the hit rate and average for the window that is
/// selected, the hit rate of every other window, and the game-by-game chart.
struct StatisticsCard: View {
    @ObservedObject var m: DetailModel
    let siblings: [Prop]
    /// opens the NHL Matchup page, from the tile beside the hit rate
    var onMatchup: () -> Void = {}
    /// opens the NHL Pos Rank screen, from the tile beside Matchup
    var onPosRank: () -> Void = {}
    /// asks for the page of the game behind a bar (NHL, NBA and NFL); false when that bar is known to have none
    var onGame: (GamePageArgs, Int) -> Bool = { _, _ in false }
    /// opens the filters sheet, from All Filters in the Filter By row
    var onFilters: () -> Void = {}
    @EnvironmentObject private var ref: RefData

    /// Every line the board has for this stat and player, lowest first: the regular line and its alternates.
    private var lines: [Prop] {
        var seen = Set<String>()
        let all = m.props(orElse: siblings)
        return (all.contains { $0.id == m.row.id } ? all : [m.row] + all)
            .filter { $0.stat == m.row.stat && $0.line != nil && seen.insert($0.lineText).inserted }
            .sorted { ($0.line ?? 0) < ($1.line ?? 0) }
    }

    private func rateColor(_ v: Double?) -> Color {
        guard let v else { return Theme.mute }
        return v >= 70 ? Theme.good : v >= 50 ? Theme.mid : Theme.bad
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            titleRow
            linePicker
            PillSegmented(options: [PillOption(value: Side.over, title: "Over \(m.row.lineText)"),
                                    PillOption(value: Side.under, title: "Under \(m.row.lineText)")],
                          selection: $m.side)
            if m.row.own { OwnLineStepper(m: m) }
            headline
            otherWindows
            if let thin = thinSampleNote {
                Text(thin)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.mid)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // the pro cards say this under their Filter By row, with Clear All in its heading
            if m.filtersActive, !m.filterByOn {
                HStack {
                    Text("Game filters on: \(m.baseGames.count) of \(Fmt.games(m.data.games.count)) this season.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.mute)
                    Spacer(minLength: 8)
                    Button("Clear All") { m.clearFilters() }.font(.system(size: 13, weight: .medium))
                }
            }
            if !m.loaded {
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            } else if m.bars.isEmpty {
                Text("No game history for this player and stat\(m.window == "H2H" ? " against this opponent" : m.filtersActive ? " with these filters" : "").")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.mute)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                let dots = m.secondaryDots
                BarChart(bars: m.bars, line: m.line, side: m.side, sport: m.row.sport, selected: $m.selected,
                         dots: dots?.values, dotsTop: dots?.top ?? 1) { i in
                    guard let args = m.gameArgs(bar: i, siblings: m.props(orElse: siblings), info: m.info("gamePage")) else { return false }
                    return onGame(args, i)
                }
                if let dots {
                    // what the dots over the bars are: the Secondary Chart's stat, on a scale of its own
                    HStack(spacing: 6) {
                        Circle().fill(Theme.text).frame(width: 7, height: 7)
                        Text("\(dots.label), dots on their own scale (0 to \(Fmt.num(dots.top)))")
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.mute)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("filterby.legend")
                }
                if let i = m.selected, i < m.bars.count { tip(m.bars[i]) }
            }
            // Filter By sits under the chart it filters, and stays when the filters leave no game to draw
            if m.filterByOn, m.canFilter {
                Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1)
                FilterByRow(m: m, openSheet: onFilters)
            }
        }
        .card()
    }

    /// The stat, tagged when the line on screen is an alternate.
    private var titleRow: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(Fmt.prettyStat(m.row.stat))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if m.row.own { TagText(text: "YOUR LINE").accessibilityIdentifier("ownline.tag") } else if !m.row.isMain { TagText(text: "ALT LINE") }
            Spacer(minLength: 0)
        }
        // an overlay, so the "i" never makes the row taller
        .padding(.trailing, 30)
        // (a tab of his own has its own card: the line is the user's to set, and two windows have no games)
        .overlay(alignment: .trailing) { InfoButton(ref: m.info(m.row.own ? "statsOwn" : "stats")) }
    }

    /// The line switcher: the regular line and every alternate the board has for this stat. The
    /// hit rates, chart and prices follow whichever one is chosen.
    @ViewBuilder
    private var linePicker: some View {
        let all = lines
        if all.count > 1 {
            HStack(spacing: 10) {
                Text("Line").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.mute)
                if all.count <= 4 {
                    PillSegmented(options: all.map { PillOption(value: $0.id, title: lineName($0), spoken: lineSpoken($0)) },
                                  selection: Binding(get: { m.row.id }, set: { id in
                                      if let p = all.first(where: { $0.id == id }) { m.show(p, side: m.side, keepFilters: true) }
                                  }),
                                  compact: true)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(all) { p in
                                ChipButton(title: lineName(p), selected: p.id == m.row.id, small: true) {
                                    m.show(p, side: m.side, keepFilters: true)
                                }
                                .accessibilityLabel(lineSpoken(p))
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
    }

    // (the line of a tab of his own is set with OwnLineStepper, under this file's Statistics card)

    /// "1.5 Main" for the regular line, the bare number for an alternate.
    private func lineName(_ p: Prop) -> String { p.isMain ? "\(p.lineText) Main" : p.lineText }
    private func lineSpoken(_ p: Prop) -> String { p.isMain ? "\(p.lineText), the main line" : "\(p.lineText), an alternate line" }

    /// The window that is selected: its hit rate on the left, the average and median on the right,
    /// and for an NHL skater the Matchup tile at the far right.
    private var headline: some View {
        let tile: AnyView? = {
            // (a tab of his own for a stat no club table has, face-off wins, gets no Matchup tile)
            if m.row.sport == "NHL", let h = m.hockey, !(m.row.own && HockeyStat.of(prop: m.row.stat) == nil) {
                return AnyView(HockeyMatchupTile(m: m, h: h, action: onMatchup))
            }
            if m.row.sport == "NCAAB", let c = m.college, c.tileGrade(prop: m.row.stat, over: m.side == .over) != nil {
                return AnyView(CollegeMatchupTile(m: m, c: c, action: onMatchup))
            }
            // every other sport the defense tables grade (basketball): the Matchup Overview card's own letter
            if m.row.sport != "NCAAB", let info = MatchupCard.graded(m, ref) {
                return AnyView(DefenseMatchupTile(info: info, side: m.side, action: onMatchup))
            }
            return nil
        }()
        // a goalie has no Matchup tile but still has the Pos Rank tile
        let rankTile: PosRankCard? = m.row.sport == "NHL" ? m.posRank : nil
        return HStack(alignment: tile == nil && rankTile == nil ? .lastTextBaseline : .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(m.shortLabel(m.window)) Hit Rate")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.mute)
                Text(Fmt.pct(m.pct))
                    .font(.system(size: 30, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(rateColor(m.pct))
                    .contentTransition(.numericText())
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if tile != nil || posRank != nil || rankTile != nil {
                // on a narrow phone the two numbers stack, so the tile never crowds them
                ViewThatFits(in: .horizontal) {
                    averageAndMedian(stacked: false)
                    averageAndMedian(stacked: true)
                }
            } else {
                averageAndMedian(stacked: false)
            }
            // the same order as the website: Pos Rank, then Matchup in the corner where it has always been
            if let rankTile { PosRankTile(card: rankTile, action: onPosRank) }
            if let tile { tile }
        }
    }

    /// A college player's rank among the players of his position in the prop's stat.
    private var posRank: (rank: Int, of: Int)? {
        m.row.sport == "NCAAB" ? m.college?.posRank(prop: m.row.stat) : nil
    }

    private func averageAndMedian(stacked: Bool) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 2)) : AnyLayout(HStackLayout(spacing: 5))
        let core = layout {
            avgMed
            if !stacked { Text("·").foregroundStyle(Theme.mute) }
            med
        }
        .font(.system(size: 14))
        .monospacedDigit()
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Average \(m.average.map { Fmt.f1($0) } ?? "none"), median \(m.median.map { Fmt.num($0) } ?? "none")")
        return VStack(alignment: .trailing, spacing: 2) {
            core
            if let r = posRank, let pos = m.college?.pos { CollegePosRank(rank: r.rank, total: r.of, pos: pos) }
        }
    }

    private var avgMed: some View {
        HStack(spacing: 5) {
            Text(m.average.map { Fmt.f1($0) } ?? "–").fontWeight(.bold).foregroundStyle(Theme.text)
            Text("Avg").foregroundStyle(Theme.mute)
        }
    }

    private var med: some View {
        HStack(spacing: 5) {
            Text(m.median.map { Fmt.num($0) } ?? "–").fontWeight(.bold).foregroundStyle(Theme.text)
            Text("Med").foregroundStyle(Theme.mute)
        }
    }

    /// Every other window with its hit rate. A tap switches to it.
    private var otherWindows: some View {
        let keys = DetailModel.windowKeys.filter { $0 != m.window }
        return HStack(spacing: 0) {
            ForEach(Array(keys.enumerated()), id: \.element) { i, key in
                if i > 0 { Rectangle().fill(Theme.line.opacity(0.6)).frame(width: 1, height: 26) }
                Button {
                    withAnimation(.snappy(duration: 0.24)) { m.window = key }
                } label: {
                    VStack(spacing: 2) {
                        Text(m.shortLabel(key))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.mute)
                        Text(Fmt.pct(m.rate(for: key)))
                            .font(.system(size: 14, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(rateColor(m.rate(for: key)))
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("\(m.label(key)) \(Fmt.pct(m.rate(for: key)))")
                .accessibilityHint("Shows these games.")
            }
        }
        .padding(.vertical, 8)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1) }
    }

    /// With only a handful of games this season, every rate from L5 to the season is the same few
    /// games. Say so, and point at last season when the app has it.
    private var thinSampleNote: String? {
        let n = m.data.games.count
        guard m.loaded, n > 0, n < 5 else { return nil }
        let season = m.shortLabel("Season")
        var s = n == 1 ? "Only 1 game this season, so L5 through \(season) all come from that one game."
                       : "Only \(n) games this season, so L5 through \(season) all come from those \(n) games."
        if !m.data.prev.isEmpty { s += m.data.prev.count == 1 ? " Last season's 1 game is under \(m.shortLabel("Prev"))." : " Last season's \(m.data.prev.count) games are under \(m.shortLabel("Prev"))." }
        return s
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
                Text(m.window == "Prev" ? "Last Season" : "Game").fontWeight(.semibold)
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
                    Text("Opponent Rank").foregroundStyle(Theme.mute)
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

// MARK: - The line of a tab of his own

/// Under Over and Under on a tab of his own (hockey's hits, blocked shots and face-off wins): a minus, the line and a
/// plus in one bar, half a point a press and never under 0.5, and the sentence that says why the line is his to set.
struct OwnLineStepper: View {
    @ObservedObject var m: DetailModel

    private var line: Double { m.row.line ?? OwnLine.floor }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Line").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.mute)
                HStack(spacing: 2) {
                    arrow("minus", label: "Lower the line by half a point", id: "ownline.minus", on: OwnLine.canLower(line)) { m.stepOwnLine(up: false) }
                    Text(m.row.lineText)
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.onAccent)
                        .contentTransition(.numericText())
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Theme.accent)
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.rim, lineWidth: Theme.edgeWidth))
                                .shadow(color: .black.opacity(0.14), radius: 2, y: 1)
                        }
                        .accessibilityLabel("Your line, \(m.row.lineText)")
                        .accessibilityIdentifier("ownline.value")
                    arrow("plus", label: "Raise the line by half a point", id: "ownline.plus", on: true) { m.stepOwnLine(up: true) }
                }
                .padding(3)
                .background(Theme.chip, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.line.opacity(0.5), lineWidth: 1))
                .sensoryFeedback(.selection, trigger: line)
            }
            Text(OwnLine.note)
                .font(.system(size: 12))
                .foregroundStyle(Theme.mute)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("ownline.note")
        }
    }

    private func arrow(_ symbol: String, label: String, id: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.mute.opacity(on ? 1 : 0.35))
                .frame(maxWidth: .infinity, minHeight: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(!on)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

// MARK: - Chart

/// The scale down the side of a bar chart.
enum ChartScale {
    /// Guide lines at round steps (1, 2, 5, 10 and so on), with the top one at or above `peak`.
    static func make(peak: Double) -> (step: Double, top: Double) {
        let p = max(peak, 1)
        let step: Double
        if p <= 1.5 {
            step = 0.5
        } else if p <= 6 {
            step = 1
        } else {
            let raw = p / 6
            let magnitude = pow(10, floor(log10(raw)))
            let f = raw / magnitude
            step = (f <= 1 ? 1 : f <= 2 ? 2 : f <= 5 ? 5 : 10) * magnitude
        }
        return (step, max((p / step).rounded(.up) * step, step))
    }

    /// 0, step, 2 x step … up to the top.
    static func ticks(_ scale: (step: Double, top: Double)) -> [Double] {
        Array(stride(from: 0, through: scale.top + scale.step / 2, by: scale.step))
    }
}

struct BarChart: View {
    /// oldest to newest
    let bars: [GameVal]
    let line: Double
    let side: Side
    /// for showing opponents with the abbreviations used everywhere else ("GSW", not "GS")
    let sport: String
    @Binding var selected: Int?
    /// A second stat drawn over the bars as a line of dots, one number (or none) for each bar, on a scale of its own
    /// that runs from 0 to `dotsTop`.
    var dots: [Double?]? = nil
    var dotsTop: Double = 1
    /// Called first when a bar is tapped; true when it opened something (the game page), so the bar is not selected.
    var open: (Int) -> Bool = { _ in false }

    /// zero up to the top guide line
    private let plot: CGFloat = 168
    /// room over the tallest bar for its value
    private let headroom: CGFloat = 18
    /// the scale down the left side
    private let gutter: CGFloat = 26

    private var height: CGFloat { plot + headroom }
    private var spacing: CGFloat { bars.count > 30 ? 1 : bars.count > 12 ? 2 : 4 }
    /// One or two games shouldn't stretch into a wall of colour: a few bars keep a normal width.
    private var barWidth: CGFloat { bars.count < 6 ? 56 : .infinity }
    private var showLabels: Bool { bars.count <= 12 && bars.contains { !$0.meta.isEmpty } }
    private var scale: (step: Double, top: Double) { ChartScale.make(peak: max(bars.map(\.value).max() ?? 0, line)) }

    private func wins(_ v: Double) -> Bool { side == .over ? v > line : v < line }
    private func y(_ value: Double, _ top: Double) -> CGFloat { height - CGFloat(value / top) * plot }

    var body: some View {
        let s = scale
        let ticks = ChartScale.ticks(s)
        let lineY = y(line, s.top)
        VStack(spacing: 4) {
            HStack(alignment: .top, spacing: 4) {
                // the scale: one number per guide line, and the prop's own line marked on it
                ZStack {
                    ForEach(ticks, id: \.self) { t in
                        if abs(y(t, s.top) - lineY) > 10 {
                            Text(Fmt.num(t))
                                .font(.system(size: 9))
                                .monospacedDigit()
                                .foregroundStyle(Theme.mute)
                                .position(x: gutter / 2, y: y(t, s.top))
                        }
                    }
                    Text(Fmt.num(line))
                        .font(.system(size: 10, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(Theme.rule)
                        .padding(.horizontal, 2)
                        .frame(width: gutter)
                        .position(x: gutter / 2, y: lineY)
                }
                .frame(width: gutter, height: height)
                .accessibilityHidden(true)

                ZStack(alignment: .bottom) {
                    // guide lines, and a tint for where a game counts as a hit and where it misses
                    Canvas { ctx, size in
                        let w = size.width
                        let over = CGRect(x: 0, y: headroom, width: w, height: max(lineY - headroom, 0))
                        let under = CGRect(x: 0, y: lineY, width: w, height: max(size.height - lineY, 0))
                        ctx.fill(Path(side == .over ? over : under), with: .color(Theme.good.opacity(0.08)))
                        ctx.fill(Path(side == .over ? under : over), with: .color(Theme.bad.opacity(0.05)))
                        for t in ticks {
                            var p = Path()
                            p.move(to: CGPoint(x: 0, y: y(t, s.top)))
                            p.addLine(to: CGPoint(x: w, y: y(t, s.top)))
                            ctx.stroke(p, with: .color(Theme.mute.opacity(t == 0 ? 0.5 : 0.3)),
                                       style: StrokeStyle(lineWidth: 1, dash: t == 0 ? [] : [2, 3]))
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                    HStack(alignment: .bottom, spacing: spacing) {
                        ForEach(Array(bars.enumerated()), id: \.offset) { i, g in
                            bar(i, g, s.top)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .animation(.spring(duration: 0.4, bounce: 0.12), value: bars)

                    // the secondary stat: a dot at the middle of each bar that has a number, joined by a line
                    if let dots, dots.count == bars.count, dotsTop > 0 {
                        Canvas { ctx, size in
                            let n = CGFloat(bars.count)
                            // the bars share the width (a few bars keep a normal width and sit in the middle)
                            let each = min(barWidth, (size.width - spacing * (n - 1)) / n)
                            let left = (size.width - (each * n + spacing * (n - 1))) / 2
                            func point(_ i: Int, _ v: Double) -> CGPoint {
                                CGPoint(x: left + CGFloat(i) * (each + spacing) + each / 2, y: height - CGFloat(min(v, dotsTop) / dotsTop) * plot)
                            }
                            var path = Path(), started = false
                            for (i, v) in dots.enumerated() {
                                guard let v else { continue }
                                if started { path.addLine(to: point(i, v)) } else { path.move(to: point(i, v)); started = true }
                            }
                            ctx.stroke(path, with: .color(Theme.text.opacity(0.7)), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                            let r: CGFloat = bars.count > 30 ? 2 : bars.count > 12 ? 2.8 : 3.6
                            for (i, v) in dots.enumerated() {
                                guard let v else { continue }
                                let c = point(i, v), dot = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
                                ctx.fill(dot, with: .color(Theme.text))
                                ctx.stroke(dot, with: .color(Theme.panel), lineWidth: 1)
                            }
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }

                    // the prop's line
                    Canvas { ctx, size in
                        var p = Path()
                        p.move(to: CGPoint(x: 0, y: lineY))
                        p.addLine(to: CGPoint(x: size.width, y: lineY))
                        ctx.stroke(p, with: .color(Theme.rule), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .frame(height: height)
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
                        .frame(maxWidth: barWidth)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.leading, gutter + 4)
            }
            Text("oldest ← games → newest")
                .font(.system(size: 11))
                .foregroundStyle(Theme.mute)
                .padding(.leading, gutter + 4)
        }
    }

    private func bar(_ i: Int, _ g: GameVal, _ top: Double) -> some View {
        let win = wins(g.value)
        let radius: CGFloat = bars.count > 30 ? 1 : bars.count > 12 ? 3 : 5
        return VStack(spacing: 2) {
            if bars.count <= 20 {
                Text(Fmt.num(g.value))
                    .font(.system(size: bars.count > 10 ? 9 : 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(win ? Theme.good : Theme.bad)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: 1, bottomTrailingRadius: 1, topTrailingRadius: radius, style: .continuous)
                .fill(win ? Theme.good : Theme.bad)
                .frame(height: max(2, CGFloat(g.value / top) * plot))
        }
        .frame(maxWidth: barWidth, maxHeight: .infinity, alignment: .bottom)
        .opacity(selected == nil || selected == i ? 1 : 0.35)
        .contentShape(Rectangle())
        .onTapGesture { if !open(i) { selected = selected == i ? nil : i } }
        .accessibilityElement()
        .accessibilityLabel("\(g.date) \(g.isAway ? "at" : "versus") \(Teams.display(g.opp, sport: sport)): \(Fmt.num(g.value)), \(win ? "hit" : "missed")")
    }
}

// MARK: - Game filters

/// Opened from the button at the end of the window bar.
struct GameFiltersSheet: View {
    @ObservedObject var m: DetailModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            if m.filterByOn {
                // the pro cards: every filter in a section that folds open, and two buttons under them. The sheet's own
                // View button closes it, so the heading carries no button of its own.
                Text("Filter By")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 22)
                    .padding(.bottom, 12)
                    .accessibilityAddTraits(.isHeader)
                ScrollView {
                    FilterByPanel(m: m)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 16)
                }
                FilterByButtons(m: m) { dismiss() }
            } else {
                SheetHeader(title: "Game Filters") { dismiss() }
                ScrollView {
                    GameFiltersCard(m: m)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 24)
                }
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        // Minimum Minutes is a number pad, which has no key that puts the keyboard away
        .keyboardDoneBar()
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

struct GameFiltersCard: View {
    @ObservedObject var m: DetailModel
    @EnvironmentObject private var ref: RefData

    @FocusState private var minutesFocused: Bool

    private var hasDvP: Bool { ref.dvp[m.row.sport.lowercased()] != nil && m.position != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if m.soccerAdapter {
                // soccer: Venue, Competition and the Stat Filter
                SoccerFilterControls(m: m)
            } else if m.collegeAdapter {
                // college: the same chips as the "Filter By" card, all of them
                CollegeChipFlow(m: m, all: true)
            } else {
                PillSegmented(options: [PillOption(value: "", title: "All Games"), PillOption(value: "Home", title: "Home"), PillOption(value: "Away", title: "Away")],
                              selection: $m.homeAway)
            }
            if m.isBasketball && m.card != nil && !m.collegeAdapter {
                Toggle("Back-to-Back Only", isOn: $m.b2bOnly)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.text)
                    .tint(Theme.accent)
                HStack {
                    Text("Minimum Minutes").font(.system(size: 14)).foregroundStyle(Theme.text)
                    Spacer()
                    TextField(m.averageMinutes.map { "avg \($0)" } ?? "any", text: $m.minMinutes)
                        .keyboardType(.numberPad)
                        .focused($minutesFocused)
                        .numberPadInUse(minutesFocused)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 90)
                }
                if hasDvP {
                    HStack {
                        Text("Opponent's Defense").font(.system(size: 14)).foregroundStyle(Theme.text)
                        Spacer()
                        Picker("Opponent's Defense", selection: $m.dvpTier) {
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
                        Text("Without Teammate").font(.system(size: 14)).foregroundStyle(Theme.text)
                        Spacer()
                        Picker("Without Teammate", selection: $m.without) {
                            Text("Anyone").tag("")
                            ForEach(m.mateOptions) { mate in Text(mate.player).tag(mate.player) }
                        }
                        .labelsHidden()
                    }
                }
            }
            HStack {
                Text(m.filtersActive ? "Showing \(m.baseGames.count) of \(Fmt.games(m.data.games.count)) this season."
                     : m.data.games.count == 1 ? "Showing the only game this season." : "Showing all \(m.data.games.count) games this season.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.mute)
                Spacer()
                if m.filtersActive {
                    Button("Clear All") { m.clearFilters() }.font(.system(size: 13, weight: .medium))
                }
            }
            Text("Filters apply to L5, L10, L20 and this season. H2H and last season always show every game.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.mute)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .card()
    }
}

// MARK: - Books

struct BooksCard: View {
    @ObservedObject var m: DetailModel
    @EnvironmentObject private var prefs: Prefs

    var body: some View {
        if !m.row.prices.isEmpty {
            let best = m.row.priceInfo(m.side)
            VStack(spacing: 0) {
                CardTitle(text: "Books", info: m.info("books"))
                HStack {
                    Spacer()
                    Text("OVER").frame(width: 64, alignment: .trailing)
                    Text("UNDER").frame(width: 64, alignment: .trailing)
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.mute)
                .padding(.top, 6)
                ForEach(m.row.prices) { bp in
                    let isBest = best?.book == bp.book && (best?.count ?? 0) > 1
                    HStack {
                        Text(Books.name(bp.book)).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text)
                        if isBest { TagText(text: "BEST", color: Theme.ok) }
                        Spacer()
                        price(bp.over, strong: m.side == .over)
                        price(bp.under, strong: m.side == .under)
                    }
                    .padding(.vertical, 9)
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
        // the same games as the headline hit rate: the window that is selected, after the game filters
        let sample = m.sample.map(\.value)
        let enough = m.window == "H2H" || m.window == "Prev" ? !sample.isEmpty : sample.count >= 4
        if enough, m.row.line != nil {
            let hits = sample.filter { m.wins($0) }.count
            // The last-5 trend is left to the Recent Trends card when that card covers this stat, and it
            // only means "the last 5 games" when no filter is hiding some of them.
            let covered = m.card?.extra[m.row.stat] != nil || m.logTrends.contains { $0.key == m.row.stat }
            let recent = m.filtersActive || covered ? [] : Array(m.data.games.prefix(10).map(\.value))
            let a5 = Fmt.mean(Array(recent.prefix(5)))
            let rest = Array(recent.dropFirst(5))
            let before = Fmt.mean(rest)
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(text: "Form", info: m.info("form"))
                Text("\(Fmt.lastName(m.displayName)) has gone **\(m.side.label.lowercased()) \(m.row.lineText)** in **\(hits) of \(count(sample.count))**\(basis).")
                if recent.count >= 6, abs(a5 - before) / (before == 0 ? 1 : abs(before)) >= 0.12 {
                    Text("Averaging **\(Fmt.f1(a5))** over the last 5, \(a5 > before ? "up" : "down") from **\(Fmt.f1(before))** before that.")
                }
            }
            .font(.system(size: 14))
            .foregroundStyle(Theme.text)
            .card()
        }
    }

    /// "the last 10" for the recent windows, a plain "32" for a whole season or a head-to-head record.
    private func count(_ n: Int) -> String {
        ["L5", "L10", "L20"].contains(m.window) ? "the last \(n)" : "\(n)"
    }

    /// What those games are, so the sentence says what the number is based on.
    private var basis: String {
        let games = m.sample.count == 1 ? "game" : "games"
        let filtered = m.filtersActive ? " that match your filters" : ""
        switch m.window {
        case "H2H":
            return " \(games) against \(opponent)"
        case "Prev":
            return " \(games) last season"
        case "Season":
            return " \(games) this season\(filtered)"
        default:
            return m.filtersActive ? " \(games)\(filtered)" : ""
        }
    }

    /// "the Cavaliers", or the school's own name for college games.
    private var opponent: String {
        let p = m.row
        if p.sport == "NCAAB" || p.sport == "WNCAAB" || Soccer.isSport(p.sport) { return p.opponentName }
        let nick = p.opp.trimmingCharacters(in: .whitespaces)
        guard let initial = nick.first else { return "this opponent" }
        return "the " + (nick.lowercased() == "blazers" ? "Trail Blazers" : initial.uppercased() + nick.dropFirst())
    }
}
