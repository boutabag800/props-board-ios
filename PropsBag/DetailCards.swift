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
    /// opens the page of a game from its Past Games chip
    @StateObject private var opener = GameOpener()

    var body: some View {
        if let opp = m.row.oppKey, let pos = m.position, let spec = DefenseGroups.spec(m.row.sport),
           let table = ref.dvp[m.row.sport.lowercased()], table.teams[opp] != nil {
            // The big grade is for this prop's own stat and side, so it matches the board.
            // The overall grade (the group's three main stats together) is quoted underneath.
            let own = m.matchup
            let overall = MatchupCard.overall(m, ref)
            // the same matchup the small tile on the main card grades (`graded`), so the two letters always agree
            let grade = MatchupCard.graded(m, ref)?.grade(for: m.side) ?? "–"
            let group = spec.word(pos)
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
                    note("Graded for \(Fmt.prettyStat(m.row.stat)) on the \(m.side.label.lowercased()). Across \(spec.mainList(pos)) together, \(oppName) is \(overall.grade(for: m.side)) for \(group).")
                }

                // The ranks behind the grade, for every position and for the team as a whole, are in the
                // defense card further down the screen.
                if let recent = table.recent[opp], !recent.isEmpty {
                    Text("\(oppName) Past Games").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(recent.prefix(5).enumerated()), id: \.offset) { _, g in
                                pastChip(g)
                            }
                        }
                    }
                }
            }
            .card()
            .gameOpener(opener)
        }
    }

    /// One past game of the opponent. With the game's id (the jobs' tables from 2026-12-31 on) it opens that game's page.
    @ViewBuilder
    private func pastChip(_ g: RecentGame) -> some View {
        let day = String(g.date.dropFirst(5)).replacingOccurrences(of: "-", with: "/")
        let score = "\(Int(g.pointsFor))-\(Int(g.pointsAgainst)) \(g.home ? "vs" : "@") \(Teams.display(g.opp, sport: m.row.sport))"
        let body = HStack(spacing: 6) {
            // the result and its date are centered on each other, so the chip reads the same from both sides
            VStack(alignment: .center, spacing: 1) {
                HStack(spacing: 4) {
                    Text(g.won ? "W" : "L").fontWeight(.bold).foregroundStyle(g.won ? Theme.good : Theme.bad)
                    Text(score).foregroundStyle(Theme.text)
                }
                Text(day).foregroundStyle(Theme.mute)
            }
            if g.id != nil {
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.mute.opacity(0.6))
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        if let id = g.id {
            Button { opener.open(sport: m.row.sport, id: id) } label: { body.contentShape(Rectangle()) }
                .buttonStyle(PressStyle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(g.won ? "Won" : "Lost") \(score), \(day)")
                .accessibilityHint("Opens the game page")
                .accessibilityAddTraits(.isButton)
        } else {
            body
        }
    }
}

extension MatchupCard {
    /// The group's three main stats together: the mean rank, nil when the tables rank none of them for this player and opponent.
    static func overall(_ m: DetailModel, _ ref: RefData) -> MatchupInfo? {
        guard let opp = m.row.oppKey, let pos = m.position, let spec = DefenseGroups.spec(m.row.sport) else { return nil }
        let core = (spec.mainStats[pos] ?? []).compactMap { ref.rank(sport: m.row.sport, stat: $0, pos: pos, teamKey: opp) }
        guard let first = core.first else { return nil }
        return MatchupInfo(pos: pos, oppKey: opp, rank: Int(Fmt.mean(core.map { Double($0.rank) }).rounded()), count: first.count, value: 0)
    }

    /// The matchup this card grades: the prop's own stat when the defense tables rank it, else the group's three main
    /// stats together. nil when the tables have nothing for this player and opponent. The ONE place the letter is decided:
    /// the Matchup Overview card and the main card's Matchup tile both read it.
    static func graded(_ m: DetailModel, _ ref: RefData) -> MatchupInfo? {
        guard let opp = m.row.oppKey, m.position != nil,
              let table = ref.dvp[m.row.sport.lowercased()], table.teams[opp] != nil else { return nil }
        if let own = m.matchup { return own }
        return overall(m, ref)
    }
}

/// The matchup grade on the main card, for a sport graded from the defense-vs-position tables: the letter the
/// Matchup Overview card prints, in the ring tile hockey and college use. A tap brings that card into view.
struct DefenseMatchupTile: View {
    let info: MatchupInfo
    let side: Side
    let action: () -> Void

    private var grade: String { info.grade(for: side) }
    /// the rank as the side on screen sees it: a weak defense (high rank) fills the ring for an Over
    private var fill: Double { Double(side == .under ? info.count + 1 - info.rank : info.rank) / Double(max(info.count, 1)) }
    private var color: Color {
        switch grade.first {
        case "A", "B": return Theme.good
        case "C": return Theme.mid
        case "D", "F": return Theme.bad
        default: return Theme.mute
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    Circle().stroke(Theme.mute.opacity(0.25), lineWidth: 4)
                    Circle().trim(from: 0, to: min(max(fill, 0), 1))
                        .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(grade).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text)
                }
                .frame(width: 38, height: 38)
                HStack(spacing: 2) {
                    Text("Matchup")
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                }
                .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.mute)
            }
            .tileInsets()
            .background(Theme.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.line.opacity(0.5), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Matchup grade \(grade). Shows the Matchup Overview card.")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("matchup.grade.tile")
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

    private struct Row: Identifiable {
        let id: String
        let label: String
        let rank: Int
        let count: Int
        let value: Double
        /// one of the stats this prop is made of
        let own: Bool
    }

    private func rows(_ opp: String, _ tab: String, _ spec: DefenseSpec) -> [Row] {
        let sport = m.row.sport
        func find(_ stat: String) -> (rank: Int, count: Int, value: Double)? {
            tab == Self.overallTab ? ref.overall(sport: sport, stat: stat, teamKey: opp)
                                   : ref.rank(sport: sport, stat: stat, pos: tab, teamKey: opp)
        }
        let parts = spec.parts(m.row.stat)
        let covered = !parts.isEmpty && parts.allSatisfy { spec.statKeys.contains($0) }
        var own: [Row] = [], rest: [Row] = []
        // a combined prop leads with the combined number, then the stats it is made of
        if covered, parts.count > 1, let r = find(m.row.stat) {
            own.append(Row(id: m.row.stat, label: "\(Fmt.prettyStat(m.row.stat)) Allowed", rank: r.rank, count: r.count, value: r.value, own: true))
        }
        for (key, label) in spec.rows(for: tab).map({ ($0.key, $0.label) }) {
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
        if let opp = m.row.oppKey, let spec = DefenseGroups.spec(m.row.sport),
           let table = ref.dvp[m.row.sport.lowercased()], let byPos = table.teams[opp], spec.hasOverall || !byPos.isEmpty {
            let positions = spec.tabOrder.filter { byPos[$0] != nil }
            let tabs = (spec.hasOverall ? [Self.overallTab] : []) + positions
            let own = m.position.flatMap { positions.contains($0) ? $0 : nil }
            let current = picked.flatMap { tabs.contains($0) ? $0 : nil } ?? own ?? tabs.first ?? Self.overallTab
            let list = rows(opp, current, spec)
            let oppName = Teams.display(opp, sport: m.row.sport)

            VStack(alignment: .leading, spacing: 8) {
                CardTitle(text: "Key \(oppName) \(Fmt.prettyStat(m.row.stat)) Defense", info: m.info("defense"))
                UnderlineTabs(tabs: tabs.map { tab in
                                  TextTab(id: tab, title: tab == Self.overallTab ? tab : "vs \(tab)",
                                          spoken: tab == Self.overallTab ? "Overall" : "Versus \(spec.words[tab] ?? tab)")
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
                     : "What \(spec.words[current] ?? current) put up per game against \(oppName). Rank 1 allows the fewest. Green helps the \(m.side.label), red works against it.")
            }
            .card()
        }
    }
}

// MARK: - How the opponent has defended this stat

struct OppStatCard: View {
    @ObservedObject var m: DetailModel
    @EnvironmentObject private var ref: RefData

    /// Football: the most recent players of this player's group against the defense, from the vs table (`dvp:nflvs`),
    /// with the prop's own stat as the number. nil when the table is not there, or the stat is not one it carries.
    private var footballRows: (rows: [OppStatRow], group: String)? {
        guard m.row.sport == "NFL", let opp = m.row.oppKey, let pos = m.position,
              DefenseGroups.football.statKeys.contains(m.row.stat),
              let games = ref.vs["nfl"]?.vs[opp]?[pos] else { return nil }
        let rows = games.filter { Fmt.norm($0.name) != Fmt.norm(m.row.player) }.prefix(12).map { g -> OppStatRow in
            let d = g.date.split(separator: "-")
            let tag = d.count == 3 ? "\(Int(d[1]) ?? 0)/\(Int(d[2]) ?? 0)|vs|\(opp)" : "|vs|\(opp)"
            return OppStatRow(player: g.name, val: g.stats[m.row.stat] ?? 0, mt: tag)
        }
        return rows.isEmpty ? nil : (Array(rows), pos)
    }

    /// the card names the opponent its own way
    private func oppInfo(_ name: String) -> InfoRef {
        var ref = m.info("oppStat")
        ref.ctx.opp = name
        return ref
    }

    var body: some View {
        let fb = footballRows
        let others = fb?.rows ?? m.opp.rows.filter { $0.player != m.row.player }
        if !others.isEmpty, m.row.line != nil {
            let sport = m.row.sport
            let rows = others
                .sorted { (Fmt.seasonDate($0.mt, sport: sport) ?? .distantPast) > (Fmt.seasonDate($1.mt, sport: sport) ?? .distantPast) }
                .prefix(8)
            let n = fb != nil ? others.count : Int(m.opp.n ?? Double(others.count))
            let avg = fb != nil ? Fmt.mean(others.map(\.val)) : (m.opp.avg ?? Fmt.mean(others.map(\.val)))
            let beat = fb != nil ? others.filter { m.wins($0.val) }.count : Int((m.side == .under ? m.opp.under : m.opp.over) ?? Double(others.filter { m.wins($0.val) }.count))
            let oppName = !m.opp.opp.isEmpty ? Teams.display(m.opp.opp, sport: sport) : (m.row.oppKey.map { Teams.display($0, sport: sport) } ?? m.row.opp.capitalized)
            let stat = Fmt.prettyStat(m.row.stat)

            VStack(alignment: .leading, spacing: 8) {
                // the info card explains the season list, which the football list is not: no info button there
                CardTitle(text: "How \(oppName) has defended \(stat)", info: fb == nil ? oppInfo(oppName) : nil)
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
                if let fb {
                    // counted from exactly the rows shown
                    note(FootballNote.text(values: rows.map(\.val), win: { m.wins($0) }, over: m.side == .over, line: m.row.lineText,
                                           opp: oppName, group: DefenseGroups.football.word(fb.group)))
                } else {
                    note("\(n) player-games against \(oppName) this season, averaging \(Fmt.f1(avg)). \(beat) of them (\(Int((100 * Double(beat) / Double(max(n, 1))).rounded()))%) cleared \(m.row.lineText) on the \(m.side.label.lowercased()). The list shows the most recent; the totals cover every game. Measured against this prop's line, because past lines for other players aren't stored.")
                }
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

    /// One tab: the stat's key, the tab's words, the word for the stat in the sentence, and his numbers oldest first.
    private struct Tab {
        let key: String
        let title: String
        let unit: String
        let values: [Double]
    }

    /// The tabs the card has. Basketball and soccer read the card's own series; football and hockey read the Game
    /// Log's lists (the stats of his props tonight first).
    private var tabs: [Tab] {
        if m.isBasketball || Soccer.isSport(m.row.sport) {
            guard let card = m.card else { return [] }
            return labels.compactMap { l in
                card.extra[l.0].map { Tab(key: l.0, title: l.1, unit: l.2, values: Array($0.games.map(\.value).reversed())) }
            }
        }
        return m.logTrends.map { Tab(key: $0.key, title: Fmt.shortStat($0.key), unit: Fmt.prettyStat($0.key).lowercased(), values: $0.values) }
    }

    var body: some View {
        let all = tabs
        // basketball and soccer open on the tab that is chosen (Minutes at first); football and hockey, which have no
        // Minutes, open on the stat of the prop on screen
        let chosen = all.first { $0.key == m.trend } ?? (m.isBasketball || Soccer.isSport(m.row.sport) ? nil : all.first)
        if let tab = chosen, tab.values.count >= 6 {
            let v = tab.values
            let n = v.count
            let last5 = Fmt.mean(Array(v.suffix(5))), before = Fmt.mean(Array(v.prefix(n - 5)))
            let top = max(v.max() ?? 1, 1)
            let unit = tab.unit

            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "Recent Trends", info: m.info("trends"))
                Picker("Trend", selection: Binding(get: { tab.key }, set: { m.trend = $0 })) {
                    ForEach(all, id: \.key) { t in Text(t.title).tag(t.key) }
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

extension DetailModel {
    /// Football and hockey: the stats Recent Trends can show, each with his numbers oldest first, from the Game Log's
    /// lists. The prop on screen comes first, then his other props tonight, then the log's other columns; four at
    /// most, and only stats with six games or more (the card compares the last five with the games before them).
    var logTrends: [(key: String, values: [Double])] {
        guard filterByOn, !isBasketball, let gl = gameLog else { return [] }
        var order = [row.stat] + family.map(\.stat)
        for c in GLColumns.bundled?.set(forSport: row.sport) ?? [] { order += c.names }
        var seen = Set<String>(), out: [(key: String, values: [Double])] = []
        for key in order where seen.insert(key).inserted {
            let values = Array((gl.stats[key] ?? []).compactMap { $0 }.reversed())
            if values.count >= 6 { out.append((key, values)) }
            if out.count == 4 { break }
        }
        return out
    }
}

struct PlayedCard: View {
    @ObservedObject var m: DetailModel
    private static let seasonGames = ["NBA": 82, "WNBA": 44, "NCAAB": 31, "WNCAAB": 31, "NFL": 17, "NHL": 82]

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
