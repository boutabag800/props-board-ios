import SwiftUI

/// "Market Movers": shortlists worked out from the main lines of one league. Modelled on
/// props.cash's Market Movers panel (top performers, target defences) and Outlier's insights feed.
@MainActor
final class MoversModel: ObservableObject {
    @Published private(set) var rows: [Prop] = []
    @Published private(set) var loading = false
    @Published private(set) var errorText: String?
    @Published private(set) var loadedSport: String?
    /// The server-made sections (/api/movers); nil while it loads, and when the call failed.
    @Published private(set) var answer: MoversAnswer?
    private var seq = 0
    /// the row being looked up for a tap (nil when none), and the alert for a prop that is gone
    @Published private(set) var opening: String?
    @Published var notFound = false
    /// rows fetched for a tap: they join the board's own rows as the card's siblings
    private(set) var extra: [Prop] = []
    /// NHL only: the five position tables (C, L, R, D, G), loaded when the NHL chip is chosen
    @Published private(set) var hockeyTables: [String: PRTable] = [:]

    func load(sport: String) async {
        seq += 1
        let mine = seq
        // a new league starts from placeholders: nothing of the last one stays on screen
        if loadedSport != sport {
            rows = []; answer = nil; errorText = nil; loadedSport = nil; extra = []; hockeyTables = [:]
        }
        loading = true
        defer { if mine == seq { loading = false } }
        let server = Task { try? await API.shared.movers(sport: sport) }
        var q: [(String, String)] = [("alt", "main"), ("side", "over"), ("sort", "hit_l10"), ("dir", "desc"), ("limit", "500")]
        if !sport.isEmpty { q.insert(("sport", sport), at: 0) }
        do {
            let r = try await API.shared.props(q)
            guard mine == seq else { return }
            var seen = Set<String>()
            rows = r.rows.filter { seen.insert($0.id).inserted }
            loadedSport = sport
            errorText = r.error
            for s in Set(rows.map(\.sport)) { await RefData.shared.ensureDvP(s) }
            await RefData.shared.ensureInjuries(sport)
            await RefData.shared.ensurePlayers(sport)
            if sport == "NHL" { await loadHockeyTables(mine) }
        } catch is CancellationError {
        } catch APIError.unauthorized {
        } catch {
            guard mine == seq else { return }
            errorText = error.localizedDescription
        }
        let a = await server.value
        guard mine == seq else { return }
        answer = a
    }

    /// The board's row for a server row: the same player, stat and line (and game, when the row names one).
    func prop(player: String, stat: String, line: Double?, game: String) -> Prop? {
        rows.first { $0.player == player && $0.stat == stat && $0.line == line && (game.isEmpty || $0.game == game) }
    }

    /// Reads the position tables; one that fails to load is just missing.
    private func loadHockeyTables(_ mine: Int) async {
        await RefData.shared.ensureNHL()
        var out: [String: PRTable] = [:]
        for pos in PRPos.order {
            if let t = await PosRankCache.shared.table(pos) { out[pos] = t }
        }
        guard mine == seq else { return }
        hockeyTables = out
    }

    /// The board's abbreviation for a team named in a game title ("Toronto Raptors" -> "TOR"), when a prop knows it.
    func abbreviation(of teamName: String) -> String {
        let me = teamName.lowercased()
        return rows.first { $0.teamName.lowercased() == me }?.team ?? String((teamName.split(separator: " ").last ?? "").prefix(3)).uppercased()
    }

    /// "New Orleans Pelicans @ Toronto Raptors" -> "NOP @ TOR"
    func shortGame(_ game: String) -> String {
        let parts = game.components(separatedBy: " @ ").map { $0.trimmingCharacters(in: .whitespaces) }
        return parts.count == 2 ? "\(abbreviation(of: parts[0])) @ \(abbreviation(of: parts[1]))" : game
    }

    /// What a tap needs to find the board's row for a server row.
    struct OpenKey: Hashable {
        let player: String
        /// nil: any main line of the player
        let stat: String?
        let line: Double?
        let game: String
        let side: Side
        var id: String { [player, stat ?? "", line.map { Fmt.num($0) } ?? "", game, side.rawValue].joined(separator: "|") }
    }

    /// The row for a key when it is among the loaded rows.
    func loaded(_ k: OpenKey) -> Prop? {
        if let stat = k.stat { return prop(player: k.player, stat: stat, line: k.line, game: k.game) }
        return anyProp(player: k.player)
    }

    /// Asks the server for the player's rows (the board's own search, on the row's side, every line) and picks the one the key names.
    func resolve(_ k: OpenKey) async -> Prop? {
        guard opening == nil else { return nil }
        opening = k.id
        defer { opening = nil }
        var q: [(String, String)] = [("search", k.player), ("side", k.side.rawValue), ("sort", "game_time"), ("dir", "asc"), ("limit", "500")]
        if let s = loadedSport, !s.isEmpty { q.insert(("sport", s), at: 0) }
        guard let r = try? await API.shared.props(q) else { return nil }
        let same = r.rows.filter { $0.player == k.player }
        let known = Set(extra.map(\.id))
        extra += same.filter { !known.contains($0.id) }
        let pool = same.filter { (k.stat == nil || $0.stat == k.stat) && (k.line == nil || $0.line == k.line) && (k.game.isEmpty || $0.game == k.game) }
        if k.stat == nil { return (pool.filter(\.isMain).isEmpty ? pool : pool.filter(\.isMain)).min { Fmt.statRank($0.stat) < Fmt.statRank($1.stat) } }
        return pool.first
    }

    /// Any main line of a player, the first by the board's own stat order, for rows that name no stat.
    func anyProp(player: String) -> Prop? {
        rows.filter { $0.player == player }.min { Fmt.statRank($0.stat) < Fmt.statRank($1.stat) }
    }

    struct Performer: Identifiable {
        let id: String
        let best: Prop
        let average: Double
        let strong: Int
        let count: Int
    }

    /// Players whose props are hitting across the board: average L10 hit rate over three or more lines.
    var performers: [Performer] {
        let grouped = Dictionary(grouping: rows.filter { $0.hit["l10"] != nil }, by: \.player)
        let list = grouped.compactMap { name, props -> Performer? in
            guard props.count >= 3, let best = props.max(by: { ($0.hit["l10"] ?? 0) < ($1.hit["l10"] ?? 0) }) else { return nil }
            let rates = props.compactMap { $0.hit["l10"] }
            return Performer(id: name, best: best, average: Fmt.mean(rates), strong: rates.filter { $0 >= 70 }.count, count: props.count)
        }
        return Array(list.sorted { $0.average != $1.average ? $0.average > $1.average : $0.id < $1.id }.prefix(8))
    }

    struct Target: Identifiable {
        let id: String
        let oppKey: String
        let pos: String
        let stat: String
        let rank: Int
        let count: Int
        let value: Double
        let prop: Prop
        var sport = "NBA"
    }

    /// Football's Target Defenses stats by group
    private static let footballTargetStats = ["QB": ["passing_yards", "passing_touchdowns"], "RB": ["rushing_yards", "receiving_receptions"],
                                              "WR": ["receiving_yards", "receiving_receptions"], "TE": ["receiving_yards", "receiving_receptions"]]

    /// Tonight's softest spots: a defence in the bottom five against a position for a stat, paired
    /// with the best-hitting prop that faces it.
    func targets(_ ref: RefData) -> [Target] {
        let nba = rows.filter { $0.sport == "NBA" }
        var out: [Target] = []
        for opp in Set(nba.compactMap(\.oppKey)) {
            for pos in ["G", "F", "C"] {
                for stat in ["points", "rebounds", "assists", "threePointersMade"] {
                    guard let r = ref.rank(sport: "NBA", stat: stat, pos: pos, teamKey: opp), r.rank > r.count - 5 else { continue }
                    let facing = nba.filter { $0.oppKey == opp && $0.stat == stat && ref.position(of: $0.player, sport: "NBA") == pos }
                    guard let prop = facing.max(by: { ($0.hit["l10"] ?? -1) < ($1.hit["l10"] ?? -1) }) else { continue }
                    out.append(Target(id: "\(opp)|\(pos)|\(stat)", oppKey: opp, pos: pos, stat: stat, rank: r.rank, count: r.count, value: r.value, prop: prop))
                }
            }
        }
        // football, on the NFL chip only and once the table has loaded: the same rule over its groups and stats
        if loadedSport == "NFL", ref.dvp["nfl"] != nil {
            let nfl = rows.filter { $0.sport == "NFL" }
            for opp in Set(nfl.compactMap(\.oppKey)) {
                for pos in DefenseGroups.football.tabOrder {
                    for stat in MoversModel.footballTargetStats[pos] ?? [] {
                        guard let r = ref.rank(sport: "NFL", stat: stat, pos: pos, teamKey: opp), r.rank > r.count - 5 else { continue }
                        let facing = nfl.filter { $0.oppKey == opp && $0.stat == stat && ref.position(of: $0.player, sport: "NFL") == pos }
                        guard let prop = facing.max(by: { ($0.hit["l10"] ?? -1) < ($1.hit["l10"] ?? -1) }) else { continue }
                        out.append(Target(id: "NFL|\(opp)|\(pos)|\(stat)", oppKey: opp, pos: pos, stat: stat, rank: r.rank, count: r.count, value: r.value, prop: prop, sport: "NFL"))
                    }
                }
            }
        }
        return Array(out.sorted { $0.rank != $1.rank ? $0.rank > $1.rank : $0.id < $1.id }.prefix(8))
    }

    struct HockeyTarget: Identifiable {
        let id: String
        let club: String
        let pos: String
        /// the rank table's stat ("sog")
        let stat: String
        let rank: Int
        let count: Int
        let prop: Prop
    }

    /// Hockey's weakest defenses playing next: a club in the bottom five of the league in what it allows to a position
    /// (the position tables' `dvp` ranks, 1 = fewest), with the best-hitting board prop of a player at that position facing it.
    /// The tables hold a rank per club and no per-game average, so no average is shown.
    func hockeyTargets(_ ref: RefData) -> [HockeyTarget] {
        guard loadedSport == "NHL", let league = ref.nhlLeague, !hockeyTables.isEmpty else { return [] }
        let nhl = rows.filter { $0.sport == "NHL" }
        var club: [String: String] = [:]
        for p in nhl where club[p.opponentName] == nil { if let c = league.code(matching: p.opponentName) { club[p.opponentName] = c } }
        var out: [HockeyTarget] = []
        for (pos, t) in hockeyTables {
            var names = Set<String>()
            for pl in t.pl { names.insert(prFold(pl.n)); (t.al[String(pl.id)] ?? []).forEach { names.insert($0) } }
            for st in PRStat.offered(t) {
                guard let boardNames = PRStat.board[st], let si = t.stats.firstIndex(of: st) else { continue }
                let ranks: [String: Int] = t.dvp.compactMapValues { $0.count > si ? $0[si] : nil }
                // the size of the league the ranks run over: the clubs listed, or the lowest rank when a club is missing
                let count = max(ranks.count, ranks.values.max() ?? 0)
                guard count >= 10 else { continue }
                for (code, rank) in ranks where rank > count - 5 {
                    let facing = nhl.filter { boardNames.contains($0.stat) && club[$0.opponentName] == code && names.contains(prFold($0.player)) }
                    guard let prop = facing.max(by: { ($0.hit["l10"] ?? -1) < ($1.hit["l10"] ?? -1) }) else { continue }
                    out.append(HockeyTarget(id: "\(code)|\(pos)|\(st)", club: code, pos: pos, stat: st, rank: rank, count: count, prop: prop))
                }
            }
        }
        return Array(out.sorted { $0.rank != $1.rank ? $0.rank > $1.rank : $0.id < $1.id }.prefix(8))
    }

    struct Priced: Identifiable {
        let id: String
        let prop: Prop
        let price: PriceInfo
    }

    /// Props where one book is clearly out of line with the rest: best price at least 2 points better than the median.
    var bestPrices: [Priced] {
        let list = rows.compactMap { p -> Priced? in
            guard let info = p.priceInfo(.over), info.gap >= 0.02 else { return nil }
            return Priced(id: p.id, prop: p, price: info)
        }
        return Array(list.sorted { $0.price.gap > $1.price.gap }.prefix(10))
    }
}

/// A prop plus the side to open it on (a streak can be an Under).
struct PropLink: Hashable {
    let prop: Prop
    let side: Side
}

struct MoversView: View {
    @EnvironmentObject var board: BoardModel
    @EnvironmentObject var ref: RefData
    @EnvironmentObject var prefs: Prefs
    @StateObject var model = MoversModel()
    @State private var sport: String?
    /// Most Researched goes back to Trends whenever the league changes
    @State var researchTab = "trends"
    @State var showAllInjuries = false
    @State private var path = NavigationPath()

    private var current: String { sport ?? (board.filters.sport.isEmpty ? (board.sportTabs.first ?? "") : board.filters.sport) }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    // The sport chips are the list's pinned header: they sit under the large title at the top and stay
                    // under the bar while the list scrolls, so the sport can be changed from anywhere. (A top
                    // safe-area inset is not used: under a collapsing large title the bar draws over it.)
                    LazyVStack(spacing: 12, pinnedViews: [.sectionHeaders]) {
                        Color.clear.frame(height: 0).id("top")
                        Section {
                            if model.loading && model.rows.isEmpty {
                                placeholders.padding(.horizontal, 14)
                            } else if let e = model.errorText, model.rows.isEmpty, model.answer == nil {
                                Text(e).font(.system(size: 14)).foregroundStyle(Theme.bad).padding(40)
                            } else {
                                sections.padding(.horizontal, 14)
                            }
                        } header: {
                            sportChips
                        }
                    }
                    .padding(.bottom, 24)
                }
                .background(Theme.bg.ignoresSafeArea())
                .navigationTitle("Market Movers")
                .refreshable { await model.load(sport: current) }
                .onChange(of: current) { _, _ in
                    researchTab = "trends"
                    showAllInjuries = false
                    proxy.scrollTo("top", anchor: .top)
                }
            }
            .navigationDestination(for: PropLink.self) { l in
                DetailView(row: l.prop, side: l.side, siblings: siblings(for: l.prop))
            }
            .alert("Prop Not Found", isPresented: $model.notFound) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("This prop is no longer on the board.")
            }
            .task(id: current) {
                if model.loadedSport != current { await model.load(sport: current) }
            }
        }
    }

    /// One chip per sport on the board, on the screen's own background so rows pass under it cleanly.
    private var sportChips: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(board.sportTabs, id: \.self) { s in
                        ChipButton(title: Teams.sportName(s), logo: Teams.leagueLogo(s), selected: current == s) { sport = s }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            Rectangle().fill(Theme.line.opacity(0.5)).frame(height: 1)
        }
        .background(Theme.bg)
    }

    private func siblings(for p: Prop) -> [Prop] {
        var seen = Set<String>()
        return (model.rows + model.extra).filter { $0.player == p.player && $0.game == p.game && seen.insert($0.id).inserted }
    }

    /// A tap on a row whose prop was not among the loaded rows: ask the server, then open the card as a loaded row does.
    func open(_ k: MoversModel.OpenKey) {
        guard model.opening == nil else { return }
        Task {
            if let p = await model.resolve(k) { path.append(PropLink(prop: p, side: k.side)) } else { model.notFound = true }
        }
    }

    /// Grey blocks in the shape of the sections while a league loads.
    private var placeholders: some View {
        VStack(spacing: 12) {
            ForEach(0..<4, id: \.self) { _ in
                section("Section Title", "One sentence that says what this section shows.") {
                    ForEach(0..<3, id: \.self) { _ in
                        HStack(spacing: 10) {
                            Circle().frame(width: 32, height: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Player Name").font(.system(size: 15, weight: .semibold))
                                Text("Points: 24.5 to 27.0").font(.system(size: 12))
                            }
                            Spacer()
                            Text("+12.4%").font(.system(size: 16, weight: .bold))
                        }
                    }
                }
            }
        }
        .redacted(reason: .placeholder)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }

    @ViewBuilder
    private var sections: some View {
        let a = model.answer
        let performers = model.performers, targets = model.targets(ref), prices = model.bestPrices, hockeyTargets = model.hockeyTargets(ref)
        let news = model.injuryNews(ref)
        let heater = a?.heater
        // the heater's prop is shown once: not again as an over performer or a hot streak
        let notHeater: (MoverRow) -> Bool = { r in !(heater.map { $0.player == r.player && $0.stat == r.stat && $0.line == r.line } ?? false) }
        let over = (a?.over ?? []).filter(notHeater), hot = (a?.hot ?? []).filter(notHeater)
        let under = a?.under ?? [], cold = a?.cold ?? []
        let card = a?.usageCard
        let usageRows = (a?.usageRows ?? []).filter { $0.player != card?.player }
        let tabs = a?.tabs ?? [], lines = a?.lines ?? [], odds = a?.odds ?? []
        let hasUsage = card != nil || !usageRows.isEmpty

        if !performers.isEmpty {
            section("Top Performers", "Average L10 hit rate across each player's main lines.") {
                ForEach(performers) { p in
                    link(p.best, title: p.best.name, detail: "\(p.strong) of \(p.count) lines at 70%+ · best: O \(p.best.lineText) \(Fmt.prettyStat(p.best.stat))",
                         value: Fmt.pct(p.average), caption: "L10 Avg", color: p.average >= 70 ? Theme.good : Theme.text)
                }
            }
        }
        if !tabs.isEmpty { researchedSection(tabs) }
        if !odds.isEmpty { oddsSection(odds) }
        if !lines.isEmpty { linesSection(lines) }
        if let heater { heaterSection(heater) }
        if !news.isEmpty { injurySection(news) }
        if !over.isEmpty { performerSection("Over Performers", "Last-5 average at least 10 percent above the line.", over) }
        if !hot.isEmpty { streakSection("Hot Streaks", "Games in a row over the line, from 5. Prices shorter than -350 are left out.", hot) }
        if hasUsage { usageSection(card, usageRows) }
        if !under.isEmpty { performerSection("Under Performers", "Last-5 average at least 10 percent below the line.", under) }
        if !cold.isEmpty { streakSection("Cold Streaks", "Games in a row under the line, from 5. Prices shorter than -350 are left out.", cold) }
        if !hockeyTargets.isEmpty { hockeyTargetsSection(hockeyTargets) }
        if !targets.isEmpty {
            section("Target Defenses", "Tonight's weakest defenses against a position, with the best-hitting prop facing each.") {
                ForEach(targets) { t in
                    link(t.prop, title: "\(Teams.display(t.oppKey, sport: t.sport)) vs \(DefenseGroups.spec(t.sport)?.word(t.pos) ?? t.pos) · \(Fmt.prettyStat(t.stat))",
                         detail: "\(t.prop.name) O \(t.prop.lineText) · L10 \(Fmt.pct(t.prop.hit["l10"])) · allows \(Fmt.f1(t.value)) a game",
                         value: Fmt.ordinal(t.rank), caption: "of \(t.count)", color: Theme.good, logo: ref.logo(team: t.oppKey, sport: t.sport))
                }
            }
        }
        if !prices.isEmpty {
            section("Best Prices", "One book is at least 2 points better than the middle of the market.") {
                ForEach(prices) { p in
                    link(p.prop, title: p.prop.name, detail: "O \(p.prop.lineText) \(Fmt.prettyStat(p.prop.stat)) · \(Books.name(p.price.book)) \(prefs.price(p.price.odds)) · \(p.price.count) books",
                         value: "+" + Fmt.f1(p.price.gap * 100), caption: "points", color: Theme.ok)
                }
            }
        }
        if performers.isEmpty && tabs.isEmpty && odds.isEmpty && lines.isEmpty && heater == nil && news.isEmpty && over.isEmpty && hot.isEmpty
            && !hasUsage && under.isEmpty && cold.isEmpty && targets.isEmpty && hockeyTargets.isEmpty && prices.isEmpty {
            Text(model.errorText ?? "Nothing stands out on this league's board right now.")
                .font(.system(size: 14)).foregroundStyle(model.errorText == nil ? Theme.mute : Theme.bad).padding(40)
        }
    }

    /// A section opens with a real title and, under it, its sentence as a subtitle. The subtitle's
    /// size is a set share of the title's, so the two stay in proportion if the title changes.
    private enum Heading {
        static let title: CGFloat = 20
        static let subtitle: CGFloat = (title * 0.7).rounded()
    }

    /// The heading sits in its own tinted box across the top of the card, with a line under it,
    /// so it reads as apart from the rows below. A section with no sentence (Heater Alert) has the title alone.
    func section<Content: View>(_ title: String, _ subtitle: String?, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: Heading.title, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: Heading.subtitle))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            // the chip tint with the soft fill over it: deeper than the page in the light theme,
            // lighter than the card in the dark one, so the box shows in both
            .background { ZStack { Theme.chip; Theme.fill } }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: Card.radius, topTrailingRadius: Card.radius, style: .continuous))
            Rectangle().fill(Theme.line).frame(height: 1)
            // 10 between the rows, as before
            VStack(alignment: .leading, spacing: 10) { content() }
                .padding(12)
        }
        .card(0)
    }

    func link(_ prop: Prop, side: Side = .over, title: String, detail: String, value: String, caption: String, color: Color, logo: URL? = nil) -> some View {
        moverRow(prop, player: prop.player, side: side, title: title, detail: detail, value: value, caption: caption, color: color, logo: logo)
    }

    /// What VoiceOver reads for a row: rank, name, the numbers in words, then what a tap does.
    private func spoken(lead: String?, title: String, detail: String, value: String, caption: String, icon: String?) -> String {
        let said = detail.replacingOccurrences(of: "→", with: "to").replacingOccurrences(of: " · ", with: ", ").replacingOccurrences(of: "\n", with: ". ")
        let move = icon == "arrow.up" ? "up " : icon == "arrow.down" ? "down " : ""
        let num = value.isEmpty && icon == nil ? nil : move + value
        return [lead.map { "Number \($0)" }, title, said.isEmpty ? nil : said, num, caption.isEmpty ? nil : caption]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ". ")
    }

    /// One row. With a board prop it opens that player's card on `side`. Without one, and with a `fallback`, it is still a
    /// button: a tap asks the server for the row (a spinner stands in for the chevron meanwhile). With neither it is plain text.
    /// `lead` (a rank) sits before the badge, `icon` (an arrow) before the value.
    func moverRow(_ prop: Prop?, player: String, side: Side = .over, title: String, detail: String, value: String, caption: String,
                  color: Color, logo: URL? = nil, lead: String? = nil, icon: String? = nil, trailing: String? = nil,
                  fallback: MoversModel.OpenKey? = nil) -> some View {
        let waiting = fallback.map { model.opening == $0.id } ?? false
        let tappable = prop != nil || fallback != nil
        let words = spoken(lead: lead, title: title, detail: detail, value: value, caption: caption, icon: icon)
        let body = HStack(spacing: 10) {
            if let lead {
                Text(lead).font(.system(size: 13, weight: .bold)).monospacedDigit().foregroundStyle(Theme.mute)
                    .frame(minWidth: 26, alignment: .leading)
            }
            if let logo {
                LogoView(url: logo, size: 30).frame(width: 32, height: 32)
            } else {
                PlayerFace(name: player, sport: model.loadedSport ?? "", team: prop?.team ?? "", size: 32)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                    .lineLimit(2).multilineTextAlignment(.leading)
                if !detail.isEmpty {
                    Text(detail).font(.system(size: 12)).foregroundStyle(Theme.mute).lineLimit(3).multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 6)
            if !value.isEmpty || icon != nil {
                VStack(alignment: .trailing, spacing: 0) {
                    HStack(spacing: 3) {
                        if let icon { Image(systemName: icon).font(.system(size: 12, weight: .bold)) }
                        if !value.isEmpty { Text(value).font(.system(size: 16, weight: .bold)).monospacedDigit() }
                    }
                    .foregroundStyle(color)
                    if !caption.isEmpty { Text(caption).font(.system(size: 10)).foregroundStyle(Theme.mute) }
                }
            }
            if let trailing {
                Text(trailing).font(.system(size: 11)).foregroundStyle(Theme.mute).multilineTextAlignment(.trailing)
            }
            if waiting {
                ProgressView().controlSize(.small).frame(width: 11)
            } else if tappable {
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.mute.opacity(0.6))
            }
        }
        .padding(.vertical, 3)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        return Group {
            if let prop {
                NavigationLink(value: PropLink(prop: prop, side: side)) { body }.buttonStyle(.plain)
                    .accessibilityElement(children: .ignore).accessibilityLabel(words).accessibilityHint("Opens the player card")
                    .accessibilityAddTraits(.isButton)
            } else if let fallback {
                Button { open(fallback) } label: { body }.buttonStyle(.plain)
                    .accessibilityElement(children: .ignore).accessibilityLabel(words).accessibilityHint("Opens the player card")
                    .accessibilityAddTraits(.isButton)
            } else {
                body.accessibilityElement(children: .ignore).accessibilityLabel(words)
            }
        }
    }
}
