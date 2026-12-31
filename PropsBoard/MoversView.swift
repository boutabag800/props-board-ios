import SwiftUI

/// "Market Movers": shortlists worked out from the main lines of one league. Modelled on
/// props.cash's Market Movers panel (top performers, target defences) and Outlier's insights feed.
@MainActor
final class MoversModel: ObservableObject {
    @Published private(set) var rows: [Prop] = []
    @Published private(set) var loading = false
    @Published private(set) var errorText: String?
    @Published private(set) var loadedSport: String?
    private var seq = 0

    func load(sport: String) async {
        seq += 1
        let mine = seq
        loading = true
        defer { if mine == seq { loading = false } }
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
        } catch is CancellationError {
        } catch APIError.unauthorized {
        } catch {
            guard mine == seq else { return }
            errorText = error.localizedDescription
        }
    }

    struct Streak: Identifiable {
        let id: String
        let prop: Prop
        let side: Side
        let hits: Int
        let games: Int
        /// implied probability of the best price for that side
        let implied: Double
        /// hit share first, then the longer price: a streak at -120 says more than one at -400
        var score: Double { Double(hits) / Double(games) * 100 + Double(games) - implied * 10 }
    }

    /// The strongest recent run for each player, on either side: at least 80% of the last 5 to 10
    /// games. Props priced shorter than about -350 are left out; a 0.5 steals line that always
    /// hits isn't news.
    var streaks: [Streak] {
        var best: [String: Streak] = [:]
        for p in rows {
            for side in Side.allCases {
                // the rule is shared with the Also Trending card (GameLogMath.streak)
                let glProp = GameLogMath.Prop(stat: p.stat, line: p.line, isMain: p.isMain, spark: p.spark.map { Optional($0) }, books: p.books)
                guard let r = GameLogMath.streak(glProp, side: side == .over ? .over : .under) else { continue }
                let s = Streak(id: p.id + side.rawValue, prop: p, side: side, hits: r.hits, games: r.games, implied: r.implied)
                if let current = best[p.player], current.score >= s.score { continue }
                best[p.player] = s
            }
        }
        return Array(best.values.sorted { $0.score != $1.score ? $0.score > $1.score : $0.id < $1.id }.prefix(12))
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
    }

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

    struct Hot: Identifiable {
        let id: String
        let prop: Prop
        let z: Double
        let past: Double
    }

    /// Players running well past their line lately (last-5 average, in standard deviations of their own games).
    var runningHot: [Hot] {
        let list = rows.compactMap { p -> Hot? in
            guard let z = p.formZ(.over), z >= 0.85, let avg = p.avgL5, let ln = p.line else { return nil }
            return Hot(id: p.id, prop: p, z: z, past: avg - ln)
        }
        return Array(list.sorted { $0.z > $1.z }.prefix(10))
    }
}

/// A prop plus the side to open it on (a streak can be an Under).
struct PropLink: Hashable {
    let prop: Prop
    let side: Side
}

struct MoversView: View {
    @EnvironmentObject private var board: BoardModel
    @EnvironmentObject private var ref: RefData
    @EnvironmentObject private var prefs: Prefs
    @StateObject private var model = MoversModel()
    @State private var sport: String?

    private var current: String { sport ?? (board.filters.sport.isEmpty ? (board.sportTabs.first ?? "") : board.filters.sport) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(board.sportTabs, id: \.self) { s in
                                ChipButton(title: Teams.sportName(s), logo: Teams.leagueLogo(s), selected: current == s) { sport = s }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 4)
                    }
                    if model.loading && model.rows.isEmpty {
                        ProgressView().padding(40)
                    } else if let e = model.errorText, model.rows.isEmpty {
                        Text(e).font(.system(size: 14)).foregroundStyle(Theme.bad).padding(40)
                    } else if model.rows.isEmpty {
                        Text("No main lines on the board for this league right now.")
                            .font(.system(size: 14)).foregroundStyle(Theme.mute).padding(40)
                    } else {
                        sections.padding(.horizontal, 14)
                    }
                }
                .padding(.bottom, 24)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Market Movers")
            .refreshable { await model.load(sport: current) }
            .navigationDestination(for: PropLink.self) { l in
                DetailView(row: l.prop, side: l.side, siblings: model.rows.filter { $0.player == l.prop.player && $0.game == l.prop.game })
            }
            .task(id: current) {
                if model.loadedSport != current { await model.load(sport: current) }
            }
        }
    }

    @ViewBuilder
    private var sections: some View {
        let streaks = model.streaks, performers = model.performers, targets = model.targets(ref)
        let prices = model.bestPrices, hot = model.runningHot

        if !streaks.isEmpty {
            section("Hot Streaks", "Hit in at least 8 of every 10 recent games, one per player. Lines priced shorter than about -350 are left out.") {
                ForEach(streaks) { s in
                    link(s.prop, side: s.side, title: s.prop.name, detail: "\(s.side.letter) \(s.prop.lineText) \(Fmt.prettyStat(s.prop.stat)) · \(s.prop.team) \(s.prop.matchupText)",
                         value: "\(s.hits) of \(s.games)", caption: s.side == .over ? "cleared" : "stayed under", color: Theme.good)
                }
            }
        }
        if !performers.isEmpty {
            section("Top Performers", "Average L10 hit rate across each player's main lines.") {
                ForEach(performers) { p in
                    link(p.best, title: p.best.name, detail: "\(p.strong) of \(p.count) lines at 70%+ · best: O \(p.best.lineText) \(Fmt.prettyStat(p.best.stat))",
                         value: Fmt.pct(p.average), caption: "L10 Avg", color: p.average >= 70 ? Theme.good : Theme.text)
                }
            }
        }
        if !targets.isEmpty {
            section("Target Defenses", "Tonight's weakest defenses against a position, with the best-hitting prop facing each.") {
                ForEach(targets) { t in
                    link(t.prop, title: "\(Teams.display(t.oppKey, sport: "NBA")) vs \(t.pos == "G" ? "guards" : t.pos == "F" ? "forwards" : "centers") · \(Fmt.prettyStat(t.stat))",
                         detail: "\(t.prop.name) O \(t.prop.lineText) · L10 \(Fmt.pct(t.prop.hit["l10"])) · allows \(Fmt.f1(t.value)) a game",
                         value: Fmt.ordinal(t.rank), caption: "of \(t.count)", color: Theme.good, logo: ref.logo(team: t.oppKey, sport: "NBA"))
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
        if !hot.isEmpty {
            section("Running Hot", "Last-5 average well past the line. The market often moves on this, so treat it as a shortlist.") {
                ForEach(hot) { h in
                    link(h.prop, title: h.prop.name, detail: "O \(h.prop.lineText) \(Fmt.prettyStat(h.prop.stat)) · L5 avg \(Fmt.f1(h.prop.avgL5 ?? 0))",
                         value: Fmt.signed(h.past), caption: "past the line", color: Theme.good)
                }
            }
        }
        if streaks.isEmpty && performers.isEmpty && targets.isEmpty && prices.isEmpty && hot.isEmpty {
            Text("Nothing stands out on this league's board right now.")
                .font(.system(size: 14)).foregroundStyle(Theme.mute).padding(40)
        }
    }

    /// A section opens with a real title and, under it, its sentence as a subtitle. The subtitle's
    /// size is a set share of the title's, so the two stay in proportion if the title changes.
    private enum Heading {
        static let title: CGFloat = 20
        static let subtitle: CGFloat = (title * 0.7).rounded()
    }

    /// The heading sits in its own tinted box across the top of the card, with a line under it,
    /// so it reads as apart from the rows below.
    private func section<Content: View>(_ title: String, _ subtitle: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: Heading.title, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .font(.system(size: Heading.subtitle))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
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

    private func link(_ prop: Prop, side: Side = .over, title: String, detail: String, value: String, caption: String, color: Color, logo: URL? = nil) -> some View {
        NavigationLink(value: PropLink(prop: prop, side: side)) {
            HStack(spacing: 10) {
                if let logo {
                    LogoView(url: logo, size: 30).frame(width: 32, height: 32)
                } else {
                    PlayerBadge(name: prop.player, size: 32)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                        .lineLimit(2).multilineTextAlignment(.leading)
                    Text(detail).font(.system(size: 12)).foregroundStyle(Theme.mute).lineLimit(2).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(value).font(.system(size: 16, weight: .bold)).monospacedDigit().foregroundStyle(color)
                    Text(caption).font(.system(size: 10)).foregroundStyle(Theme.mute)
                }
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.mute.opacity(0.6))
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
