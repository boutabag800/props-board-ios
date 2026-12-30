import SwiftUI

private func note(_ text: String) -> some View {
    Text(text)
        .font(.system(size: 12))
        .foregroundStyle(Theme.mute)
        .frame(maxWidth: .infinity, alignment: .leading)
}

// MARK: - Matchup (defence vs position)

struct MatchupCard: View {
    @ObservedObject var m: DetailModel
    @EnvironmentObject private var ref: RefData

    private struct RankRow: Identifiable {
        let id: String
        let label: String
        let rank: Int
        let count: Int
    }

    private static let stats = [("points", "Points"), ("rebounds", "Rebounds"), ("assists", "Assists"),
                                ("threePointersMade", "3-pointers"), ("blocks", "Blocks"), ("steals", "Steals")]

    private func rows(_ opp: String, _ pos: String) -> [RankRow] {
        MatchupCard.stats.compactMap { key, label in
            ref.rank(sport: m.row.sport, stat: key, pos: pos, teamKey: opp)
                .map { RankRow(id: key, label: label, rank: $0.rank, count: $0.count) }
        }
    }

    var body: some View {
        if let opp = m.row.oppKey, let pos = m.position,
           let table = ref.dvp[m.row.sport.lowercased()], table.teams[opp] != nil {
            let ranks = rows(opp, pos)
            let core = ranks.filter { ["points", "rebounds", "assists"].contains($0.id) }
            // The big grade is for this prop's own stat and side, so it matches the board.
            // The overall grade (points, rebounds and assists together) is quoted underneath.
            let own = m.matchup
            let overall = core.isEmpty ? nil : MatchupInfo(pos: pos, oppKey: opp, rank: Int(Fmt.mean(core.map { Double($0.rank) }).rounded()), count: core[0].count, value: 0)
            let grade = (own ?? overall)?.grade(for: m.side) ?? "–"
            let group = pos == "G" ? "guards" : pos == "F" ? "forwards" : "centers"
            let oppName = Teams.display(opp, sport: m.row.sport)

            VStack(alignment: .leading, spacing: 12) {
                CardTitle(text: "Matchup Overview", info: m.info("matchup"))
                HStack(alignment: .center) {
                    VStack(spacing: 4) {
                        PlayerBadge(name: m.row.player, size: 36)
                        Text(Fmt.lastName(m.displayName)).font(.system(size: 13, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 0) {
                        Text(grade).font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.gold)
                        Text("Matchup Grade").font(.system(size: 11)).foregroundStyle(Theme.mute)
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 4) {
                        LogoView(url: ref.logo(team: opp, sport: m.row.sport), size: 36)
                        Text(oppName).font(.system(size: 13, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .foregroundStyle(Theme.text)

                if own != nil, let overall {
                    note("Graded for \(Fmt.prettyStat(m.row.stat)) on the \(m.side.label.lowercased()). Across points, rebounds and assists together, \(oppName) is \(overall.grade(for: m.side)) for \(group).")
                }

                // The ranks behind the grade, for every position and for the team as a whole, are in the
                // defense card that follows this one.
                if let recent = table.recent[opp], !recent.isEmpty {
                    Text("\(oppName) Past Games").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(recent.prefix(5).enumerated()), id: \.offset) { _, g in
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 4) {
                                        Text(g.won ? "W" : "L").fontWeight(.bold).foregroundStyle(g.won ? Theme.good : Theme.bad)
                                        Text("\(Int(g.pointsFor))-\(Int(g.pointsAgainst)) \(g.home ? "vs" : "@") \(Teams.display(g.opp, sport: m.row.sport))")
                                            .foregroundStyle(Theme.text)
                                    }
                                    Text(String(g.date.dropFirst(5)).replacingOccurrences(of: "-", with: "/")).foregroundStyle(Theme.mute)
                                }
                                .font(.system(size: 12))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                        }
                    }
                }
            }
            .card()
        }
    }
}

// MARK: - Key defense tool

/// How the opponent defends the stats behind this prop. One tab for the team as a whole and one
/// for each position group the defense tables have; every row gives the league rank and the amount
/// allowed per game.
struct DefenseToolCard: View {
    @ObservedObject var m: DetailModel
    @EnvironmentObject private var ref: RefData
    /// nil until a tab is tapped: the card opens on the player's own position group
    @State private var picked: String?

    private static let overallTab = "Overall"
    private static let base: [(key: String, label: String)] = [
        ("points", "Points"), ("rebounds", "Rebounds"), ("assists", "Assists"),
        ("threePointersMade", "Three Pointers Made"), ("steals", "Steals"), ("blocks", "Blocks"),
    ]
    /// Tab order. The tables group players as guards, forwards and centers; finer positions are
    /// shown the same way if the tables ever carry them.
    private static let order = ["PG", "SG", "G", "SF", "PF", "F", "C"]
    private static let groupNames = ["G": "guards", "F": "forwards", "C": "centers", "PG": "point guards", "SG": "shooting guards",
                                     "SF": "small forwards", "PF": "power forwards"]

    private struct Row: Identifiable {
        let id: String
        let label: String
        let rank: Int
        let count: Int
        let value: Double
        /// one of the stats this prop is made of
        let own: Bool
    }

    private func rows(_ opp: String, _ tab: String) -> [Row] {
        let sport = m.row.sport
        func find(_ stat: String) -> (rank: Int, count: Int, value: Double)? {
            tab == Self.overallTab ? ref.overall(sport: sport, stat: stat, teamKey: opp)
                                   : ref.rank(sport: sport, stat: stat, pos: tab, teamKey: opp)
        }
        let parts = m.row.stat.split(separator: "+").map(String.init)
        let covered = !parts.isEmpty && parts.allSatisfy { RefData.statKeys.contains($0) }
        var own: [Row] = [], rest: [Row] = []
        // a combined prop leads with the combined number, then the stats it is made of
        if covered, parts.count > 1, let r = find(m.row.stat) {
            own.append(Row(id: m.row.stat, label: "\(Fmt.prettyStat(m.row.stat)) Allowed", rank: r.rank, count: r.count, value: r.value, own: true))
        }
        for (key, label) in Self.base {
            guard let r = find(key) else { continue }
            let mine = covered && parts.contains(key)
            let row = Row(id: key, label: "\(label) Allowed", rank: r.rank, count: r.count, value: r.value, own: mine)
            if mine { own.append(row) } else { rest.append(row) }
        }
        return own + rest
    }

    /// +1 when the rank helps the side on screen, -1 when it works against it. A defense that allows a
    /// lot (a high rank number) helps an Over and hurts an Under.
    private func tone(_ r: Row) -> Int {
        let weak = Double(r.rank) >= Double(r.count) * 2 / 3 ? 1 : Double(r.rank) <= Double(r.count) / 3 ? -1 : 0
        return m.side == .under ? -weak : weak
    }

    var body: some View {
        if let opp = m.row.oppKey, let table = ref.dvp[m.row.sport.lowercased()], let byPos = table.teams[opp] {
            let positions = Self.order.filter { byPos[$0] != nil }
            let tabs = [Self.overallTab] + positions
            let own = m.position.flatMap { positions.contains($0) ? $0 : nil }
            let current = picked.flatMap { tabs.contains($0) ? $0 : nil } ?? own ?? Self.overallTab
            let list = rows(opp, current)
            let oppName = Teams.display(opp, sport: m.row.sport)

            VStack(alignment: .leading, spacing: 8) {
                CardTitle(text: "Key \(oppName) \(Fmt.prettyStat(m.row.stat)) Defense", info: m.info("defense"))
                UnderlineTabs(tabs: tabs.map { tab in
                                  TextTab(id: tab, title: tab == Self.overallTab ? tab : "vs \(tab)",
                                          spoken: tab == Self.overallTab ? "Overall" : "Versus \(Self.groupNames[tab] ?? tab)")
                              },
                              selection: current, size: 14, spacing: 18, inset: 2) { picked = $0 }
                VStack(spacing: 0) {
                    HStack {
                        Text("Stat (Per Game)").frame(maxWidth: .infinity, alignment: .leading)
                        Text("Rank").frame(width: 52)
                        Text("Value").frame(width: 56, alignment: .trailing)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.mute)
                    .padding(.vertical, 7)
                    ForEach(list) { r in
                        HStack {
                            Text(r.label)
                                .font(.system(size: 14, weight: r.own ? .semibold : .regular))
                                .foregroundStyle(r.own ? Theme.text : Theme.mute)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            RankBadge(rank: r.rank, tone: tone(r)).frame(width: 52)
                            Text(Fmt.f1(r.value))
                                .font(.system(size: 14, weight: r.own ? .semibold : .regular))
                                .monospacedDigit()
                                .foregroundStyle(r.own ? Theme.text : Theme.mute)
                                .frame(width: 56, alignment: .trailing)
                        }
                        .padding(.vertical, 8)
                        .overlay(alignment: .top) { Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1) }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 10)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .animation(.snappy(duration: 0.2), value: current)

                note(current == Self.overallTab
                     ? "What \(oppName) allows per game to all players, over \(table.games) league games this season. Rank 1 allows the fewest. Green helps the \(m.side.label), red works against it."
                     : "What \(Self.groupNames[current] ?? current) put up per game against \(oppName). Rank 1 allows the fewest. Green helps the \(m.side.label), red works against it.")
            }
            .card()
        }
    }
}

// MARK: - How the opponent has defended this stat

struct OppStatCard: View {
    @ObservedObject var m: DetailModel

    /// the card names the opponent its own way
    private func oppInfo(_ name: String) -> InfoRef {
        var ref = m.info("oppStat")
        ref.ctx.opp = name
        return ref
    }

    var body: some View {
        let others = m.opp.rows.filter { $0.player != m.row.player }
        if !others.isEmpty, m.row.line != nil {
            let sport = m.row.sport
            let rows = others
                .sorted { (Fmt.seasonDate($0.mt, sport: sport) ?? .distantPast) > (Fmt.seasonDate($1.mt, sport: sport) ?? .distantPast) }
                .prefix(8)
            let n = Int(m.opp.n ?? Double(others.count))
            let avg = m.opp.avg ?? Fmt.mean(others.map(\.val))
            let beat = Int((m.side == .under ? m.opp.under : m.opp.over) ?? Double(others.filter { m.wins($0.val) }.count))
            let oppName = !m.opp.opp.isEmpty ? Teams.display(m.opp.opp, sport: sport) : (m.row.oppKey.map { Teams.display($0, sport: sport) } ?? m.row.opp.capitalized)
            let stat = Fmt.prettyStat(m.row.stat)

            VStack(alignment: .leading, spacing: 8) {
                CardTitle(text: "How \(oppName) has defended \(stat)", info: oppInfo(oppName))
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    HStack {
                        PlayerLink(r.player, sport: sport, stat: m.row.stat, own: m.row.player) { _ in
                            Text(Fmt.playerName(r.player)).font(.system(size: 14)).lineLimit(1)
                        }
                        .foregroundStyle(Theme.text)
                        Spacer()
                        Text(r.mt.split(separator: "|").first.map(String.init) ?? "")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.mute)
                            .frame(width: 44, alignment: .trailing)
                        Text(Fmt.f1(r.val))
                            .font(.system(size: 14, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.text)
                            .frame(width: 44, alignment: .trailing)
                        Image(systemName: m.wins(r.val) ? "checkmark" : "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(m.wins(r.val) ? Theme.good : Theme.bad)
                            .frame(width: 18)
                    }
                }
                note("\(n) player-games against \(oppName) this season, averaging \(Fmt.f1(avg)). \(beat) of them (\(Int((100 * Double(beat) / Double(max(n, 1))).rounded()))%) cleared \(m.row.lineText) on the \(m.side.label.lowercased()). The list shows the most recent; the totals cover every game. Measured against this prop's line, because past lines for other players aren't stored.")
            }
            .card()
        }
    }
}

// MARK: - Line movement

struct LineMoveCard: View {
    @ObservedObject var m: DetailModel
    @EnvironmentObject private var prefs: Prefs

    var body: some View {
        if !m.history.isEmpty {
            let snaps = m.lineSnapshots
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(text: "Line Movement", info: m.info("lineMove"))
                if snaps.count < 2 {
                    note("Only one snapshot so far. The line is recorded every few hours, so movement appears once there are at least two.")
                } else {
                    let first = snaps[0].line, last = snaps[snaps.count - 1].line, net = last - first
                    let lo = snaps.map(\.line).min() ?? first, hi = snaps.map(\.line).max() ?? first
                    note("Consensus line across books, \(net == 0 ? "unchanged so far" : "\(net > 0 ? "up" : "down") \(Fmt.num(abs(net))) since recording began"). Recorded every few hours, so the history only goes back to the first snapshot.")
                    HStack(alignment: .top, spacing: 6) {
                        VStack {
                            if hi == lo {
                                Spacer()
                                Text(Fmt.num(hi))
                                Spacer()
                            } else {
                                Text(Fmt.num(hi))
                                Spacer()
                                Text(Fmt.num(lo))
                            }
                        }
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(Theme.mute)
                        StepLine(values: snaps.map(\.line))
                    }
                    .frame(height: 76)
                    .accessibilityElement()
                    .accessibilityLabel("Line moved from \(Fmt.num(first)) to \(Fmt.num(last))")
                    let changes = Array(m.lineChanges.prefix(8))
                    if changes.isEmpty {
                        note("No change recorded yet across the books tracked.")
                    } else {
                        ForEach(changes) { c in
                            HStack {
                                Text(Fmt.shortStamp(c.when)).font(.system(size: 12)).foregroundStyle(Theme.mute).frame(width: 92, alignment: .leading)
                                Text(Books.abbr(c.book)).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text)
                                Spacer()
                                Text(Fmt.num(c.line)).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.text)
                                if c.delta != 0 {
                                    Text("\(c.delta > 0 ? "▲" : "▼") \(Fmt.num(abs(c.delta)))")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(c.delta > 0 ? Theme.good : Theme.bad)
                                }
                                Text(c.odds == nil ? "–" : prefs.price(c.odds))
                                    .font(.system(size: 13))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.mute)
                                    .frame(width: 56, alignment: .trailing)
                            }
                        }
                    }
                }
            }
            .card()
        }
    }
}

/// A stepped line: the value holds until the next snapshot, then jumps.
struct StepLine: View {
    let values: [Double]

    var body: some View {
        GeometryReader { geo in
            let lo = values.min() ?? 0, hi = values.max() ?? 1
            let span = hi - lo
            let h = geo.size.height, w = geo.size.width
            // a line that never moved sits in the middle instead of on the floor
            let y: (Double) -> CGFloat = { span == 0 ? h / 2 : 6 + CGFloat(1 - ($0 - lo) / span) * (h - 12) }
            let x: (Int) -> CGFloat = { values.count < 2 ? 0 : CGFloat($0) / CGFloat(values.count - 1) * w }
            Path { p in
                guard let first = values.first else { return }
                p.move(to: CGPoint(x: x(0), y: y(first)))
                for i in 1..<max(values.count, 1) {
                    p.addLine(to: CGPoint(x: x(i), y: y(values[i - 1])))
                    p.addLine(to: CGPoint(x: x(i), y: y(values[i])))
                }
            }
            .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        }
    }
}

// MARK: - Basketball extras

struct TrendsCard: View {
    @ObservedObject var m: DetailModel

    private static let basketballLabels = [("minutes", "Minutes", "minutes"), ("points", "Points", "points"),
                                           ("assists", "Assists", "assists"), ("threePointersMade", "3PTM", "3PM")]

    /// the tabs of the sport: Minutes, Shots, SOT and Assists for soccer
    private var labels: [(String, String, String)] {
        Soccer.isSport(m.row.sport) ? Soccer.trendLabels.map { ($0.key, $0.tab, $0.unit) } : Self.basketballLabels
    }

    var body: some View {
        if let card = m.card, let series = card.extra[m.trend]?.games, series.count >= 6 {
            let v = Array(series.map(\.value).reversed())
            let n = v.count
            let last5 = Fmt.mean(Array(v.suffix(5))), before = Fmt.mean(Array(v.prefix(n - 5)))
            let top = max(v.max() ?? 1, 1)
            let unit = labels.first { $0.0 == m.trend }?.2 ?? m.trend

            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "Recent Trends", info: m.info("trends"))
                Picker("Trend", selection: $m.trend) {
                    ForEach(labels.filter { card.extra[$0.0] != nil }, id: \.0) { l in Text(l.1).tag(l.0) }
                }
                .pickerStyle(.segmented)
                // two averages that round to the same number are neither up nor down
                Text(Fmt.f1(last5) == Fmt.f1(before)
                     ? "\(Fmt.lastName(m.displayName)) is averaging **\(Fmt.f1(last5))** \(unit) over the last 5 games, the same as over the first \(n - 5) games of the season."
                     : "\(Fmt.lastName(m.displayName)) is averaging **\(Fmt.f1(last5))** \(unit) over the last 5 games, \(last5 > before ? "up" : "down") from **\(Fmt.f1(before))** over the first \(n - 5) games of the season.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.text)
                GeometryReader { geo in
                    let h = geo.size.height
                    ZStack(alignment: .topLeading) {
                        HStack(alignment: .bottom, spacing: n > 40 ? 1 : 2) {
                            ForEach(Array(v.enumerated()), id: \.offset) { i, val in
                                RoundedRectangle(cornerRadius: 1.5)
                                    .fill(i >= n - 5 ? Theme.good : Theme.mute.opacity(0.45))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: max(1, CGFloat(val / top) * h))
                            }
                        }
                        .frame(height: h, alignment: .bottom)
                        Rectangle().fill(Theme.text.opacity(0.7))
                            .frame(height: 1.5)
                            .offset(y: h - CGFloat(before / top) * h)
                    }
                }
                .frame(height: 110)
                .accessibilityHidden(true)
                note("\(n) games · \(Fmt.f1(Fmt.mean(v))) \(unit) per game. The line marks the average before the last 5.")
            }
            .card()
        }
    }
}

struct PlayedCard: View {
    @ObservedObject var m: DetailModel
    private static let seasonGames = ["NBA": 82, "WNBA": 44, "NCAAB": 31, "WNCAAB": 31]

    var body: some View {
        let team = m.teamGames
        if team.count >= 5 {
            let played = team.filter { $0.played }.count
            let left = m.scheduledLeft ?? max((PlayedCard.seasonGames[m.row.sport] ?? team.count) - team.count, 0)
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(text: "Games Played", info: m.info("played"))
                Text("**\(m.displayName)** · \(played)/\(team.count) team games played")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.text)
                // one list, so every dot has its own id in the grid: played, missed, then still to come
                let dots: [Bool?] = team.map { Optional($0.played) } + Array(repeating: nil, count: left)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 9), spacing: 4)], alignment: .leading, spacing: 4) {
                    ForEach(Array(dots.enumerated()), id: \.offset) { _, d in
                        Circle()
                            .fill(d.map { $0 ? Theme.good : Theme.bad } ?? Theme.mute.opacity(0.25))
                            .frame(width: 9, height: 9)
                    }
                }
                .accessibilityHidden(true)
                note("Green = played, red = missed (a team game with no stats for the player), grey = still to come.")
            }
            .card()
        }
    }
}

struct TeammatesCard: View {
    @ObservedObject var m: DetailModel

    var body: some View {
        let rows = m.mateSplits
        if !rows.isEmpty {
            let stat = Fmt.prettyStat(m.row.stat)
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(text: "Teammates when \(m.displayName) \(m.side == .over ? "goes over" : "stays under") \(m.row.lineText) \(stat)", info: m.info("teammates"))
                ForEach(rows) { r in
                    HStack(spacing: 10) {
                        PlayerBadge(name: r.player, size: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            PlayerLink(r.player, team: m.row.team, sport: m.row.sport, stat: m.row.stat, own: m.row.player) { _ in
                                Text(Fmt.playerName(r.player)).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            }
                            .foregroundStyle(Theme.text)
                            Text("\(Fmt.f1(r.averageIn)) in these games vs \(Fmt.f1(r.averageAll)) overall")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.mute)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(r.pct)%").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text)
                            let top = max(r.recent.max() ?? 1, r.averageAll, 1)
                            HStack(alignment: .bottom, spacing: 1) {
                                ForEach(Array(r.recent.enumerated()), id: \.offset) { _, q in
                                    Rectangle()
                                        .fill(q >= r.averageAll ? Theme.good : Theme.bad)
                                        .frame(width: 5, height: max(4, CGFloat(q / top) * 24))
                                }
                            }
                            .frame(height: 24, alignment: .bottom)
                        }
                    }
                }
                note("Teammate \(stat.lowercased()) in the \(m.hitGameCount) games where \(Fmt.lastName(m.displayName)) \(m.side == .over ? "cleared" : "stayed under") \(m.row.lineText). % = games at or above that teammate's own season average.")
            }
            .card()
        }
    }
}

struct RosterInsightsCard: View {
    @ObservedObject var m: DetailModel
    @EnvironmentObject private var ref: RefData

    var body: some View {
        let rows = m.outSplits
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(text: "\(m.row.team) Roster Insights", info: m.info("roster"))
                ForEach(rows) { r in
                    HStack(spacing: 10) {
                        PlayerBadge(name: r.player, size: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                PlayerLink(r.player, team: m.row.team, sport: m.row.sport, stat: m.row.stat, own: m.row.player) { _ in
                                    Text(r.player).font(.system(size: 14, weight: .semibold))
                                }
                                .foregroundStyle(Theme.text)
                                TagText(text: "OUT", color: Theme.bad)
                            }
                            Text("\(Fmt.lastName(m.displayName)) \(Fmt.f1(r.with)) to \(Fmt.f1(r.without)) \(Fmt.prettyStat(m.row.stat)), \(r.gamesWithout) games without")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.mute)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .card()
        }
    }
}

// MARK: - Injuries and lineups

struct InjuryCard: View {
    @ObservedObject var m: DetailModel
    @EnvironmentObject private var ref: RefData
    /// The team whose list is on screen. nil until a team is tapped: the card opens on the player's own team.
    @State private var picked: String?

    /// A team's logo from its full name: the player's own team, or (NBA) the other one by nickname.
    private func logo(_ name: String) -> URL? {
        if name.lowercased() == m.row.teamName.lowercased() { return ref.logo(for: m.row) }
        if m.row.sport == "NBA", let key = Teams.nbaNick[Fmt.lastToken(name)] {
            return ref.logo(team: Teams.display(key, sport: "NBA"), sport: "NBA")
        }
        return ref.logo(team: nil, sport: m.row.sport, name: name)
    }

    /// The name on a team's half of the toggle: the nickname for the NBA, the full name elsewhere.
    private func short(_ name: String) -> String {
        guard m.row.sport == "NBA", let key = Teams.nbaNick[Fmt.lastToken(name)] else { return name }
        return Teams.nickname(key, sport: "NBA")
    }

    var body: some View {
        let listed = ref.injuries(for: m.row)
        if !listed.isEmpty {
            let me = Fmt.norm(m.row.player)
            let mine = m.row.teamName.lowercased()
            // both teams in the game get a half of the toggle, also the one with nobody on the report
            let sides = m.row.game.components(separatedBy: " @ ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let names = sides.count == 2 ? sides : listed.map(\.name)
            let teams: [(name: String, injuries: [InjuryItem])] = names.map { name in
                (name, listed.first { $0.name.lowercased() == name.lowercased() }?.injuries ?? [])
            }
            let current = teams.first { $0.name == picked } ?? teams.first { $0.name.lowercased() == mine } ?? teams[0]
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "Injury Report", info: m.info("injuries"))
                // one team at a time, switched with the toggle
                if teams.count > 1 {
                    PillSegmented(options: teams.map { PillOption(value: $0.name, title: short($0.name), logo: logo($0.name), spoken: $0.name) },
                                  selection: Binding(get: { current.name }, set: { picked = $0 }),
                                  compact: true)
                } else {
                    Text(current.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.mute)
                }
                if current.injuries.isEmpty {
                    note("No injuries reported for the \(current.name).")
                }
                ForEach(Array(current.injuries.prefix(12).enumerated()), id: \.offset) { _, inj in
                    let out = inj.status.lowercased().contains("out")
                    HStack(alignment: .top, spacing: 8) {
                        Text(inj.status)
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .foregroundStyle(out ? Theme.bad : Theme.mid)
                            .background(out ? Theme.loBg : Theme.mdBg, in: RoundedRectangle(cornerRadius: 5))
                        VStack(alignment: .leading, spacing: 1) {
                            PlayerLink(inj.name, sport: m.row.sport, stat: m.row.stat, own: m.row.player) { _ in
                                Text(inj.name).font(.system(size: 14, weight: .semibold))
                            }
                            .foregroundStyle(Fmt.norm(inj.name) == me ? Theme.gold : Theme.text)
                            // ESPN sometimes sends the status again as the note ("questionable"): that adds nothing
                            if !inj.comment.isEmpty, inj.comment.lowercased() != inj.status.lowercased() {
                                Text(Fmt.clipped(inj.comment, to: 130)).font(.system(size: 12)).foregroundStyle(Theme.mute)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
                note("From ESPN's public injury feed.")
            }
            .animation(.snappy(duration: 0.2), value: current.name)
            .card()
        }
    }
}

struct LineupCard: View {
    @ObservedObject var m: DetailModel

    private func isMe(_ p: LineupPlayer) -> Bool {
        let me = Fmt.norm(m.row.player)
        return ([p.name] + p.aliases).contains { n in
            let k = Fmt.norm(n)
            return k == me || k.replacingOccurrences(of: "(jr|sr|iii|ii)$", with: "", options: .regularExpression) == me
        }
    }

    var body: some View {
        let teams = m.lineups
        if teams.contains(where: { $0 != nil }) {
            let names = m.row.game.components(separatedBy: " @ ")
            let known = teams.compactMap { $0 }
            let inLineup = known.contains { ($0.offense + $0.defense).contains(where: isMe) }
            let when = known.first?.asof.map { Fmt.monthDay($0) } ?? ""
            let how = known.contains { $0.kind == "lines" } ? "Lines inferred from each team's last game by ice time (as of \(when))"
                : known.contains { $0.kind == "depth" } ? "Depth-chart starters (first string at each spot)"
                : "Starters from each team's last game (as of \(when))"

            VStack(alignment: .leading, spacing: 8) {
                CardTitle(text: "Projected Lineup", info: m.info("lineup"))
                HStack(alignment: .top, spacing: 10) {
                    ForEach(0..<2, id: \.self) { i in
                        column(i < teams.count ? teams[i] : nil, fallback: i < names.count ? names[i] : "")
                    }
                }
                note("\(how). \(m.displayName) is \(inLineup ? "" : "not ")in the projected lineup. Not a confirmed lineup.")
            }
            .card()
        }
    }

    private func column(_ team: LineupTeam?, fallback: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(team.map { $0.team.isEmpty ? fallback : Teams.display($0.team, sport: m.row.sport) } ?? fallback)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.mute)
                .lineLimit(1)
            if let team {
                if !team.defense.isEmpty { Text("OFFENSE").font(.system(size: 10)).foregroundStyle(Theme.mute) }
                ForEach(Array(team.offense.enumerated()), id: \.offset) { _, p in player(p, team: team.team) }
                if !team.defense.isEmpty {
                    Text("DEFENSE").font(.system(size: 10)).foregroundStyle(Theme.mute).padding(.top, 4)
                    ForEach(Array(team.defense.enumerated()), id: \.offset) { _, p in player(p, team: team.team) }
                }
            } else {
                Text("No lineup yet").font(.system(size: 12)).foregroundStyle(Theme.mute)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func player(_ p: LineupPlayer, team: String?) -> some View {
        HStack(spacing: 6) {
            Text(p.pos)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.mid)
                .frame(minWidth: 24)
                .padding(.vertical, 2)
                .background(Theme.mdBg, in: RoundedRectangle(cornerRadius: 5))
            PlayerLink(p.name, aliases: p.aliases, team: team, sport: m.row.sport, stat: m.row.stat, own: m.row.player) { _ in
                Text(p.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isMe(p) ? Theme.gold : Theme.text)
        }
    }
}
