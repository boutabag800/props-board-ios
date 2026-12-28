import SwiftUI

private func rankColor(_ rank: Int, of count: Int) -> Color {
    if Double(rank) >= Double(count) * 2 / 3 { return Theme.good }
    if Double(rank) <= Double(count) / 3 { return Theme.bad }
    return Theme.text
}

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
    private static let vsStats = [("points", "Points", "PTS"), ("rebounds", "Rebounds", "REB"),
                                  ("assists", "Assists", "AST"), ("threePointersMade", "3PM", "3PM")]

    private func rows(_ opp: String, _ pos: String) -> [RankRow] {
        MatchupCard.stats.compactMap { key, label in
            ref.rank(sport: m.row.sport, stat: key, pos: pos, teamKey: opp)
                .map { RankRow(id: key, label: label, rank: $0.rank, count: $0.count) }
        }
    }

    var body: some View {
        if let opp = m.row.oppKey, let pos = m.position,
           let table = ref.dvp[m.row.sport.lowercased()], let allowed = table.teams[opp] {
            let ranks = rows(opp, pos)
            let core = ranks.filter { ["points", "rebounds", "assists"].contains($0.id) }
            // The big grade is for this prop's own stat and side, so it matches the board.
            // The overall grade (points, rebounds and assists together) is quoted underneath.
            let own = m.matchup
            let overall = core.isEmpty ? nil : MatchupInfo(pos: pos, oppKey: opp, rank: Int(Fmt.mean(core.map { Double($0.rank) }).rounded()), count: core[0].count, value: 0)
            let grade = (own ?? overall)?.grade(for: m.side) ?? "–"
            let points = allowed.values.reduce(0) { $0 + ($1["points"] ?? 0) }
            let group = pos == "G" ? "guards" : pos == "F" ? "forwards" : "centers"
            let oppName = Teams.display(opp, sport: m.row.sport)

            VStack(alignment: .leading, spacing: 12) {
                CardTitle(text: "Matchup overview")
                HStack(alignment: .center) {
                    VStack(spacing: 4) {
                        PlayerBadge(name: m.row.player, size: 36)
                        Text(Fmt.lastName(m.row.name)).font(.system(size: 13, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 0) {
                        Text(grade).font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.gold)
                        Text("Matchup grade").font(.system(size: 11)).foregroundStyle(Theme.mute)
                        if let own {
                            Text("\(Fmt.ordinal(own.rank)) of \(own.count)").font(.system(size: 11)).foregroundStyle(Theme.mute)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 4) {
                        LogoView(url: ref.logo(team: opp, sport: m.row.sport), size: 36)
                        Text(oppName).font(.system(size: 13, weight: .semibold))
                        Text("\(Fmt.f1(points)) pts allowed").font(.system(size: 11)).foregroundStyle(Theme.mute)
                    }
                    .frame(maxWidth: .infinity)
                }
                .foregroundStyle(Theme.text)

                if own != nil, let overall {
                    note("Graded for \(Fmt.prettyStat(m.row.stat)) on the \(m.side.label.lowercased()). Across points, rebounds and assists together, \(oppName) is \(overall.grade(for: m.side)) for \(group).")
                }

                Text("Matchup favorability").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                note("Allowed to \(group), ranked 1st (fewest) to \(Fmt.ordinal(ranks.first?.count ?? 30)) (most). A longer bar means the defense gives up more, which helps an Over and hurts an Under.")
                ForEach(ranks) { r in
                    VStack(spacing: 3) {
                        HStack {
                            Text(r.label.uppercased()).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.text)
                            Spacer()
                            Text("RANK: \(Fmt.ordinal(r.rank).uppercased())")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(rankColor(m.side == .under ? r.count + 1 - r.rank : r.rank, of: r.count))
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Theme.fill)
                                Capsule().fill(Theme.gold.opacity(0.85))
                                    .frame(width: geo.size.width * CGFloat(r.rank) / CGFloat(max(r.count, 1)))
                            }
                        }
                        .frame(height: 10)
                    }
                    .accessibilityElement(children: .combine)
                }

                if let recent = table.recent[opp], !recent.isEmpty {
                    Text("\(oppName) past games").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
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

                versus(opp: opp, oppName: oppName, pos: pos, group: group)
                note("\(table.games) games this season.")
            }
            .card()
        }
    }

    /// What players at this position did against the opponent in its recent games.
    @ViewBuilder
    private func versus(opp: String, oppName: String, pos: String, group: String) -> some View {
        if let games = ref.vs[m.row.sport.lowercased()]?.vs[opp]?[pos], !games.isEmpty {
            let shown = Array(games.prefix(8))
            let unit = MatchupCard.vsStats.first { $0.0 == m.vsStat }?.2 ?? "PTS"
            let avg = Fmt.mean(shown.map { $0.stats[m.vsStat] ?? 0 })
            Text("Recent games vs \(oppName)").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
            note("What \(group) did against \(oppName): \(Fmt.f1(avg)) \(unit) on average over \(shown.count) games.")
            Picker("Stat", selection: $m.vsStat) {
                ForEach(MatchupCard.vsStats, id: \.0) { s in Text(s.1).tag(s.0) }
            }
            .pickerStyle(.segmented)
            ForEach(Array(shown.enumerated()), id: \.offset) { _, g in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(g.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                        Text("\(Teams.display(g.team, sport: m.row.sport)) · \(String(g.date.dropFirst(5)).replacingOccurrences(of: "-", with: "/")) · \(Int(g.minutes)) min")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.mute)
                    }
                    Spacer()
                    Text(Fmt.num(g.stats[m.vsStat] ?? 0)).font(.system(size: 20, weight: .bold)).monospacedDigit().foregroundStyle(Theme.text)
                    Text(unit).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.mute)
                }
                .padding(.vertical, 2)
            }
        }
    }
}

// MARK: - How the opponent has defended this stat

struct OppStatCard: View {
    @ObservedObject var m: DetailModel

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
                CardTitle(text: "How \(oppName) has defended \(stat)")
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    HStack {
                        Text(Fmt.playerName(r.player)).font(.system(size: 14)).foregroundStyle(Theme.text).lineLimit(1)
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
                CardTitle(text: "Line movement")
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

// MARK: - Shot zones (NBA)

struct ZonesCard: View {
    @ObservedObject var m: DetailModel

    private static let names = ["Rim", "Paint", "Mid-range", "Corner 3", "Above-the-break 3"]
    private static let places = ["at the rim", "in the paint", "from mid-range", "from the corners", "from above-the-break 3"]

    var body: some View {
        if let pz = m.zones?.player, pz.zones.count == 5, pz.zones.allSatisfy({ $0.count >= 2 }) {
            let total = max(pz.zones.reduce(0) { $0 + $1[1] }, 1)
            let defense = m.zones?.defense?.zones ?? []
            let oppName = m.row.oppKey.map { Teams.display($0, sport: m.row.sport) } ?? m.row.opp.capitalized
            let top = (0..<5).sorted { pz.zones[$0][1] > pz.zones[$1][1] }.prefix(2)

            VStack(alignment: .leading, spacing: 8) {
                CardTitle(text: defense.count == 5 ? "Shot zones · colour = opponent defense" : "Shot zones")
                ForEach(0..<5, id: \.self) { i in
                    let made = pz.zones[i][0], att = pz.zones[i][1]
                    let rank = defense.count == 5 && defense[i].count >= 4 ? Int(defense[i][3]) : nil
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(rank.map { $0 <= 10 ? Theme.good : $0 >= 21 ? Theme.bad : Theme.mute } ?? Theme.mute.opacity(0.4))
                            .frame(width: 5, height: 28)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(ZonesCard.names[i]).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                            Text("\(Int((100 * att / total).rounded()))% of shots").font(.system(size: 12)).foregroundStyle(Theme.mute)
                        }
                        Spacer()
                        if let rank, defense[i].count >= 3 {
                            Text("\(oppName) allows \(Fmt.f1(defense[i][2] * 100))% (\(Fmt.ordinal(rank)))")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.mute)
                        }
                        Text(att > 0 ? "\(Int((100 * made / att).rounded()))%" : "–")
                            .font(.system(size: 16, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.text)
                            .frame(width: 46, alignment: .trailing)
                    }
                }
                if defense.count == 5 {
                    note("Green = weak defense in that zone (allows a top-10 percentage), red = strong.")
                }
                ForEach(Array(top), id: \.self) { i in
                    let share = Int((100 * pz.zones[i][1] / total).rounded())
                    let pct = pz.zones[i][1] > 0 ? Int((100 * pz.zones[i][0] / pz.zones[i][1]).rounded()) : 0
                    Text("**\(share)%** of \(Fmt.lastName(m.row.name))'s shots come \(ZonesCard.places[i]) (\(pct)% FG).")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.text)
                }
                if let u = pz.usage, let min = pz.minutes, let gp = pz.gamesPlayed {
                    Text("Usage **\(Fmt.f1(u * 100))%** · **\(Fmt.f1(min))** min/game over \(Int(gp)) games.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.text)
                }
            }
            .card()
        }
    }
}

// MARK: - Basketball extras

struct TrendsCard: View {
    @ObservedObject var m: DetailModel

    private static let labels = [("minutes", "Minutes", "minutes"), ("points", "Points", "points"),
                                 ("assists", "Assists", "assists"), ("threePointersMade", "3PTM", "3PM")]

    var body: some View {
        if let card = m.card, let series = card.extra[m.trend]?.games, series.count >= 6 {
            let v = Array(series.map(\.value).reversed())
            let n = v.count
            let last5 = Fmt.mean(Array(v.suffix(5))), before = Fmt.mean(Array(v.prefix(n - 5)))
            let top = max(v.max() ?? 1, 1)
            let unit = TrendsCard.labels.first { $0.0 == m.trend }?.2 ?? m.trend

            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "Recent trends")
                Picker("Trend", selection: $m.trend) {
                    ForEach(TrendsCard.labels.filter { card.extra[$0.0] != nil }, id: \.0) { l in Text(l.1).tag(l.0) }
                }
                .pickerStyle(.segmented)
                Text("\(Fmt.lastName(m.row.name)) is averaging **\(Fmt.f1(last5))** \(unit) over the last 5 games, \(last5 >= before ? "up" : "down") from **\(Fmt.f1(before))** over the first \(n - 5) games of the season.")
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
            let left = max((PlayedCard.seasonGames[m.row.sport] ?? team.count) - team.count, 0)
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(text: "Games played")
                Text("**\(m.row.name)** · \(played)/\(team.count) team games played")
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
                CardTitle(text: "Teammates when \(m.row.name) \(m.side == .over ? "goes over" : "stays under") \(m.row.lineText) \(stat)")
                ForEach(rows) { r in
                    HStack(spacing: 10) {
                        PlayerBadge(name: r.player, size: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(Fmt.playerName(r.player)).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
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
                note("Teammate \(stat.lowercased()) in the \(m.hitGameCount) games where \(Fmt.lastName(m.row.name)) \(m.side == .over ? "cleared" : "stayed under") \(m.row.lineText). % = games at or above that teammate's own season average.")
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
                CardTitle(text: "\(m.row.team) roster insights")
                ForEach(rows) { r in
                    HStack(spacing: 10) {
                        PlayerBadge(name: r.player, size: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(r.player).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                                TagText(text: "OUT", color: Theme.bad)
                            }
                            Text("\(Fmt.lastName(m.row.name)) \(Fmt.f1(r.with)) to \(Fmt.f1(r.without)) \(Fmt.prettyStat(m.row.stat)), \(r.gamesWithout) games without")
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

    var body: some View {
        let teams = ref.injuries(for: m.row)
        if !teams.isEmpty {
            let me = Fmt.norm(m.row.player)
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(text: "Injury report")
                ForEach(Array(teams.enumerated()), id: \.offset) { _, team in
                    Text(team.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.mute)
                    if team.injuries.isEmpty {
                        note("No injuries reported")
                    }
                    ForEach(Array(team.injuries.prefix(10).enumerated()), id: \.offset) { _, inj in
                        let out = inj.status.lowercased().contains("out")
                        HStack(alignment: .top, spacing: 8) {
                            Text(inj.status)
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .foregroundStyle(out ? Theme.bad : Theme.mid)
                                .background(out ? Theme.loBg : Theme.mdBg, in: RoundedRectangle(cornerRadius: 5))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(inj.name)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Fmt.norm(inj.name) == me ? Theme.gold : Theme.text)
                                if !inj.comment.isEmpty {
                                    Text(String(inj.comment.prefix(130))).font(.system(size: 12)).foregroundStyle(Theme.mute)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                note("From ESPN's public injury feed.")
            }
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
                CardTitle(text: "Projected lineup")
                HStack(alignment: .top, spacing: 10) {
                    ForEach(0..<2, id: \.self) { i in
                        column(i < teams.count ? teams[i] : nil, fallback: i < names.count ? names[i] : "")
                    }
                }
                note("\(how). \(m.row.name) is \(inLineup ? "" : "not ")in the projected lineup. Not a confirmed lineup.")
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
                ForEach(Array(team.offense.enumerated()), id: \.offset) { _, p in player(p) }
                if !team.defense.isEmpty {
                    Text("DEFENSE").font(.system(size: 10)).foregroundStyle(Theme.mute).padding(.top, 4)
                    ForEach(Array(team.defense.enumerated()), id: \.offset) { _, p in player(p) }
                }
            } else {
                Text("No lineup yet").font(.system(size: 12)).foregroundStyle(Theme.mute)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func player(_ p: LineupPlayer) -> some View {
        HStack(spacing: 6) {
            Text(p.pos)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.mid)
                .frame(minWidth: 24)
                .padding(.vertical, 2)
                .background(Theme.mdBg, in: RoundedRectangle(cornerRadius: 5))
            Text(p.name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isMe(p) ? Theme.gold : Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}
