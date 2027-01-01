import SwiftUI

// MARK: - College Team page
// One for every team in the index. Opened from the banner of the Matchup page, from a Past Games chip and
// from the player's team name at the top of a college card. Pushed onto the stack, so Back steps back one
// page at a time, to the same place.

@MainActor
final class CollegeTeamModel: ObservableObject {
    let key: String
    @Published private(set) var team: CollegeTeam?
    @Published private(set) var loaded = false
    /// this team's main-line props on today's board; nil until the board has answered
    @Published private(set) var props: [Prop]?

    init(key: String) { self.key = key }

    func load(side: String) async {
        await RefData.shared.ensureCollege()
        let t = await CollegeStore.shared.team(key)
        team = t
        loaded = true
        guard let t, props == nil else { return }
        var f = FilterState()
        f.sport = "NCAAB"
        f.team = t.ab
        f.lines = "main"
        f.sideMode = side
        if let r = try? await API.shared.props(f.query(sort: "hit_l10", dir: "desc")) {
            props = r.rows.filter { $0.team.lowercased() == t.ab.lowercased() }
        }
    }
}

/// A prop opened from the Team Props card.
struct CollegePropRoute: Hashable {
    let prop: Prop
    let siblings: [Prop]
}

struct CollegeTeamPage: View {
    let key: String
    @StateObject private var model: CollegeTeamModel
    @EnvironmentObject private var ref: RefData
    @EnvironmentObject private var board: BoardModel
    @State private var team: CollegeTeamRoute?
    @State private var prop: CollegePropRoute?

    init(key: String) {
        self.key = key
        _model = StateObject(wrappedValue: CollegeTeamModel(key: key))
    }

    private var index: CollegeIndex? { ref.collegeIndex }
    private var entry: CollegeTeamRef? { index?.teams[key] }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let entry {
                    CollegeBanner(name: model.team?.name ?? entry.name, conference: model.team?.conference ?? entry.conference,
                                  record: model.team?.recordText, color: model.team?.color ?? "", logoID: entry.id)
                }
                if let t = model.team, let index {
                    CollegePastGames(team: t, index: index) { team = CollegeTeamRoute(key: $0) }
                    CollegeTopPerformers(team: t, index: index)
                    CollegeTeamProps(team: t, props: model.props) { p, siblings in prop = CollegePropRoute(prop: p, siblings: siblings) }
                    CollegeDistribution(team: t)
                    CollegeDefenseBlock(team: t, index: index, propStat: nil, line: nil, startPos: nil, startStat: "pts",
                                        venue: "Away", info: collegeTeamInfo("cbDefense", t))
                    if let next = t.next, let day = College.parseStart(next.start).flatMap(College.centralDay) {
                        CollegeHealthCard(team: t, today: day, title: "Team Health", info: collegeTeamInfo("cbHealth", t))
                    }
                    CollegeInjuryInsights(team: t)
                } else if !model.loaded {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 30)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // the banner right under the header carries the full name, so the header shows the abbreviation
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(model.team?.ab ?? entry?.ab ?? "").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.text)
                    Text("Team").font(.system(size: 11)).foregroundStyle(Theme.mute)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(model.team?.name ?? entry?.name ?? ""), Team")
                .accessibilityAddTraits(.isHeader)
            }
        }
        .task { await model.load(side: board.filters.sideMode) }
        .navigationDestination(item: $team) { CollegeTeamPage(key: $0.key).loudBack() }
        .navigationDestination(item: $prop) { r in
            DetailView(row: r.prop, side: board.filters.side(for: r.prop), siblings: r.siblings)
        }
        .accessibilityIdentifier("college.team.page")
        .playerLinks()
    }
}

// MARK: - Top performers

struct CollegeTopPerformers: View {
    let team: CollegeTeam
    let index: CollegeIndex

    private static let leaders: [(key: String, title: String, prop: String)] = [("pts", "Points", "points"), ("reb", "Rebounds", "rebounds"), ("ast", "Assists", "assists")]

    private func leader(_ key: String) -> (player: CollegePlayer, avg: Double)? {
        guard let i = index.statIndex(key) else { return nil }
        var best: (player: CollegePlayer, avg: Double)?
        for p in team.players where p.games >= 3 {
            guard i < p.avg.count, let a = p.avg[i] else { continue }
            if best == nil || a > best!.avg { best = (p, a) }
        }
        return best
    }

    var body: some View {
        let rows = Self.leaders.compactMap { l in leader(l.key).map { (l, $0) } }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "Top Performers", info: collegeTeamInfo("cbTop", team))
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    HStack(spacing: 10) {
                        HockeyHeadshot(name: r.1.player.name, url: r.1.player.photoURL, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                PlayerLink(r.1.player.name, team: team.ab, sport: "NCAAB", stat: r.0.prop, own: "") { _ in
                                    Text(r.1.player.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                                }
                                .foregroundStyle(Theme.text)
                                if !r.1.player.pos.isEmpty {
                                    Text(r.1.player.pos).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.mute)
                                }
                            }
                            Text("\(r.0.title) · \(Fmt.f1(r.1.avg)) a game").font(.system(size: 13)).foregroundStyle(Theme.mute)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .card()
        }
    }
}

// MARK: - Team props

struct CollegeTeamProps: View {
    let team: CollegeTeam
    /// nil until the board has answered
    let props: [Prop]?
    let open: (Prop, [Prop]) -> Void
    @EnvironmentObject private var board: BoardModel
    @EnvironmentObject private var prefs: Prefs
    @State private var tab = "all"

    private static let tabs: [(id: String, title: String, stats: [String])] = [
        ("all", "All", []), ("pts", "Points", ["points"]), ("ast", "Assists", ["assists"]), ("reb", "Rebs", ["rebounds"]),
        ("tpm", "3PTM", ["threePointersMade"]), ("pra", "PRA", ["points+rebounds+assists"]), ("pr", "PR", ["points+rebounds"]),
        ("pa", "PA", ["points+assists"]), ("ra", "RA", ["rebounds+assists"]),
    ]

    var body: some View {
        if let props {
            let tabs = Self.tabs.filter { t in t.id == "all" ? !props.isEmpty : props.contains { t.stats.contains($0.stat) } }
            let current = tabs.first { $0.id == tab } ?? tabs.first
            let rows = props.filter { p in current.map { $0.id == "all" || $0.stats.contains(p.stat) } ?? false }
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "Team Props", info: collegeTeamInfo("cbProps", team))
                if props.isEmpty {
                    Text("No props for \(team.short) today.").font(.system(size: 13)).foregroundStyle(Theme.mute)
                } else {
                    UnderlineTabs(tabs: tabs.map { TextTab(id: $0.id, title: $0.title) }, selection: current?.id ?? "all", size: 13, spacing: 16, inset: 0) { tab = $0 }
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { i, p in
                            if i > 0 { Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1) }
                            row(p)
                        }
                    }
                }
            }
            .card()
        }
    }

    private func row(_ p: Prop) -> some View {
        let side = board.filters.side(for: p)
        let best = p.priceInfo(side)
        return Button {
            open(p, props.map { $0.filter { $0.game == p.game && $0.player == p.player } } ?? [p])
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    PlayerBadge(name: p.player, size: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(p.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                        Text("\(side.letter) \(p.lineText) \(Fmt.prettyStat(p.stat))").font(.system(size: 13)).foregroundStyle(Theme.mute).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    if let best {
                        HStack(spacing: 4) {
                            Text(Books.abbr(best.book)).foregroundStyle(Theme.mute)
                            Text(prefs.price(best.odds)).fontWeight(.semibold).foregroundStyle(Theme.text)
                        }
                        .font(.system(size: 13)).monospacedDigit()
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.mute)
                }
                HStack(spacing: 4) {
                    ForEach([("Season", "season"), ("H2H", "h2h"), ("L5", "l5"), ("L10", "l10"), ("L20", "l20")], id: \.1) { label, w in
                        VStack(spacing: 2) {
                            Text(label).font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.mute)
                            HitPill(value: p.rate(w, side: side), compact: true)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(p.name), \(side.label) \(p.lineText) \(Fmt.prettyStat(p.stat))"
                            + (best.map { ", best price \(prefs.price($0.odds)) at \(Books.name($0.book))" } ?? "")
                            + ", season \(Fmt.pct(p.rate("season", side: side))), head to head \(Fmt.pct(p.rate("h2h", side: side)))"
                            + ", last 5 \(Fmt.pct(p.rate("l5", side: side))), last 10 \(Fmt.pct(p.rate("l10", side: side))), last 20 \(Fmt.pct(p.rate("l20", side: side)))")
        .accessibilityHint("Opens this prop's card.")
    }
}

// MARK: - Offensive distribution

struct CollegeDistribution: View {
    let team: CollegeTeam
    @State private var stat = "pts"

    private static let tabs: [(key: String, title: String)] = [("pts", "Points"), ("reb", "Rebounds"), ("ast", "Assists"), ("tpm", "3PM")]
    private static let palette: [Color] = [Theme.accent, .blue, .orange, .purple, .pink, .teal]

    struct Slice: Identifiable {
        let id: Int
        let name: String
        let total: Double
        let share: Int
        let color: Color
    }

    /// The six largest season totals in the stat, and "Other" for the rest; shares that add up to 100.
    static func slices(team: CollegeTeam, stat: String) -> [Slice] {
        var totals: [(name: String, total: Double)] = []
        for p in team.players {
            var sum = 0.0
            for e in team.entries(of: p) { sum += e.line?.value(stat) ?? 0 }
            if sum > 0 { totals.append((p.name, sum)) }
        }
        totals.sort { $0.total > $1.total }
        let top = Array(totals.prefix(6))
        var parts = top
        let rest = totals.dropFirst(6).reduce(0.0) { $0 + $1.total }
        if rest > 0 { parts.append(("Other", rest)) }
        let shares = College.shares(parts.map { $0.total })
        var out: [Slice] = []
        for (i, p) in parts.enumerated() {
            let isOther = i >= top.count
            out.append(Slice(id: i, name: p.name, total: p.total, share: shares[i], color: isOther ? Theme.mute : palette[i % palette.count]))
        }
        return out
    }

    var body: some View {
        let slices = Self.slices(team: team, stat: stat)
        if !team.players.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(text: "Offensive Distribution", info: collegeTeamInfo("cbDist", team))
                PillSegmented(options: Self.tabs.map { PillOption(value: $0.key, title: $0.title) }, selection: $stat, compact: true)
                if slices.isEmpty {
                    Text("No \(Self.tabs.first { $0.key == stat }?.title ?? "") yet.").font(.system(size: 13)).foregroundStyle(Theme.mute)
                } else {
                    DistributionRing(slices: slices, label: Self.tabs.first { $0.key == stat }?.title ?? "")
                        .frame(maxWidth: .infinity)
                    VStack(spacing: 0) {
                        HStack {
                            Text("PLAYER").frame(maxWidth: .infinity, alignment: .leading)
                            Text("TOTAL").frame(width: 60, alignment: .trailing)
                            Text("SHARE").frame(width: 56, alignment: .trailing)
                        }
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.mute)
                        .padding(.bottom, 6)
                        .accessibilityHidden(true)
                        ForEach(slices) { s in
                            Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1)
                            HStack(spacing: 8) {
                                Circle().fill(s.color).frame(width: 10, height: 10).accessibilityHidden(true)
                                Text(s.name).lineLimit(1).foregroundStyle(Theme.text).frame(maxWidth: .infinity, alignment: .leading)
                                Text(College.thousands(Int(s.total.rounded()))).frame(width: 60, alignment: .trailing).foregroundStyle(Theme.text)
                                Text("\(s.share)%").frame(width: 56, alignment: .trailing).foregroundStyle(Theme.text)
                            }
                            .font(.system(size: 14)).monospacedDigit()
                            .padding(.vertical, 9)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(s.name), \(Fmt.num(s.total)), \(s.share) percent")
                        }
                    }
                }
            }
            .card()
            .accessibilityIdentifier("college.distribution")
        }
    }
}

/// A ring with one arc per slice, drawn in SwiftUI.
struct DistributionRing: View {
    let slices: [CollegeDistribution.Slice]
    let label: String

    var body: some View {
        let total = slices.reduce(0) { $0 + $1.total }
        let gap = slices.count > 1 ? 0.006 : 0
        // each arc starts where the one before it ended
        let fractions = slices.map { $0.total / total }
        let starts = fractions.indices.map { fractions[..<$0].reduce(0, +) }
        ZStack {
            ForEach(Array(slices.enumerated()), id: \.element.id) { i, s in
                let from = starts[i], to = starts[i] + s.total / total
                Circle()
                    .trim(from: from + gap / 2, to: max(from + gap / 2, to - gap / 2))
                    .stroke(s.color, style: StrokeStyle(lineWidth: 26, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
            }
            VStack(spacing: 0) {
                Text(College.thousands(Int(total.rounded()))).font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.text).monospacedDigit()
                Text(label).font(.system(size: 12)).foregroundStyle(Theme.mute)
            }
        }
        .padding(13)
        .frame(width: 190, height: 190)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) by player: " + slices.map { "\($0.name) \($0.share) percent" }.joined(separator: ", "))
    }
}

// MARK: - Injury insights

struct CollegeInjuryInsights: View {
    let team: CollegeTeam

    var body: some View {
        let missing = College.missing(team: team)
        if team.games.count >= 2 {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "Injury Insights", info: collegeTeamInfo("cbInjury", team))
                if missing.isEmpty {
                    Text("Everyone in the rotation played in the last game.").font(.system(size: 14)).foregroundStyle(Theme.text)
                } else {
                    ForEach(Array(missing.enumerated()), id: \.offset) { _, p in
                        let k = College.missedInARow(team.entries(of: p), boxed: team.boxed)
                        HStack(spacing: 10) {
                            HockeyHeadshot(name: p.name, url: p.photoURL, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(p.name) has missed \(k == 1 ? "the last game" : "the last \(k) games").")
                                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(detail(p)).font(.system(size: 12)).foregroundStyle(Theme.mute)
                            }
                            Spacer(minLength: 0)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .card()
        }
    }

    private func detail(_ p: CollegePlayer) -> String {
        let pts = p.avg.first.flatMap { $0 }
        return "\(Fmt.f1(p.minutes)) minutes" + (pts.map { " and \(Fmt.f1($0)) points" } ?? "") + " a game"
    }
}
