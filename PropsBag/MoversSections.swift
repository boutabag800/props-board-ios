import SwiftUI
import Charts

// MARK: - Market Movers: the sections made from /api/movers and ESPN's injury feed
// The screen is MoversView.swift; the contract is props-board-site/tests/movers_contract.md.

/// Ice time is sent in minutes with decimals; the screen shows a clock.
enum IceClock {
    /// 13.3 -> "13:18"
    static func text(_ minutes: Double) -> String {
        let s = max(0, Int((minutes * 60).rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
    /// 5.4 -> "+5:24"
    static func jump(_ minutes: Double) -> String {
        let s = Int((abs(minutes) * 60).rounded())
        return (minutes < 0 ? "-" : "+") + String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// One line of Injury News.
struct InjuryNews: Identifiable {
    let id: String
    let name: String
    /// the name as the API stores it
    let rawName: String
    let team: String
    let pos: String
    let status: String
    let reason: String
    let opponent: String
    let gameTime: Date?
    let reported: Date?
    /// 0 Out, 1 Doubtful, 2 Questionable, 3 Day-To-Day
    let order: Int
    let prop: Prop?
    /// he has a prop on the board even though it is not among the loaded rows
    let onBoard: Bool
}

extension MoversModel {
    /// Players listed Out, Doubtful, Questionable or Day-To-Day on a team with a game on the board, from the injury data
    /// Team Breakdown already loads. Out first, then the others; inside a status the newest report first.
    func injuryNews(_ ref: RefData) -> [InjuryNews] {
        guard let sport = loadedSport, let teams = ref.injuries[sport], !rows.isEmpty else { return [] }
        let listed = Set((ref.boardPlayers[sport]?.players ?? []).map { Fmt.norm($0.name) })
        // each game once, with its start; each team's board abbreviation from its own props
        var games: [String: Date?] = [:]
        var abbr: [String: String] = [:]
        for p in rows {
            if games[p.game] == nil { games[p.game] = p.gameTime }
            let full = p.teamName.lowercased()
            if !full.isEmpty, abbr[full] == nil { abbr[full] = p.team }
        }
        func short(_ name: String) -> String {
            abbr[name.lowercased()] ?? String((name.split(separator: " ").last ?? "").prefix(3)).uppercased()
        }
        var out: [InjuryNews] = []
        for t in teams {
            let me = t.name.lowercased()
            guard let g = games.keys.sorted().first(where: { game in
                game.components(separatedBy: " @ ").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.contains(me)
            }) else { continue }
            let sides = g.components(separatedBy: " @ ").map { $0.trimmingCharacters(in: .whitespaces) }
            guard let foe = sides.first(where: { $0.lowercased() != me }) else { continue }
            for inj in t.injuries {
                let s = inj.status.lowercased()
                let order = s.contains("out") ? 0 : s.contains("doubt") ? 1 : s.contains("question") ? 2 : s.contains("day") ? 3 : -1
                guard order >= 0 else { continue }
                let prop = rows.filter { Fmt.norm($0.player) == Fmt.norm(inj.name) }.min { Fmt.statRank($0.stat) < Fmt.statRank($1.stat) }
                out.append(InjuryNews(id: t.name + "|" + inj.name, name: Fmt.playerName(inj.name), rawName: prop?.player ?? inj.name, team: short(t.name), pos: inj.pos, status: inj.status,
                                      reason: inj.reason, opponent: short(foe), gameTime: games[g] ?? nil, reported: inj.date, order: order, prop: prop,
                                      onBoard: prop != nil || listed.contains(Fmt.norm(inj.name))))
            }
        }
        return out.sorted {
            if $0.order != $1.order { return $0.order < $1.order }
            if $0.reported != $1.reported { return ($0.reported ?? .distantPast) > ($1.reported ?? .distantPast) }
            return $0.id < $1.id
        }
    }
}

extension MoversView {
    private func stat(_ raw: String) -> String { Fmt.prettyStat(raw) }

    private func key(_ r: MoverRow) -> MoversModel.OpenKey {
        MoversModel.OpenKey(player: r.player, stat: r.stat, line: r.line, game: r.game, side: r.side)
    }

    /// Wraps a whole block (an odds row, a line card, a featured card) as ONE button for VoiceOver: a loaded prop opens at once,
    /// otherwise a tap asks the server (see `open`). With neither, the block is plain.
    @ViewBuilder
    private func tapTarget<C: View>(_ prop: Prop?, side: Side = .over, fallback: MoversModel.OpenKey?, label: String, @ViewBuilder _ content: () -> C) -> some View {
        if let prop {
            NavigationLink(value: PropLink(prop: prop, side: side)) { content() }.buttonStyle(.plain)
                .accessibilityElement(children: .ignore).accessibilityLabel(label).accessibilityHint("Opens the player card").accessibilityAddTraits(.isButton)
        } else if let fallback {
            Button { open(fallback) } label: { content() }.buttonStyle(.plain)
                .accessibilityElement(children: .ignore).accessibilityLabel(label).accessibilityHint("Opens the player card").accessibilityAddTraits(.isButton)
        } else {
            content().accessibilityElement(children: .ignore).accessibilityLabel(label)
        }
    }

    // MARK: Most Researched

    func researchedSection(_ tabs: [ResearchTab]) -> some View {
        let tab = tabs.first { $0.key == researchTab } ?? tabs[0]
        return section("Most Researched", "The props people here opened most today and yesterday.") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(tabs) { t in
                        ChipButton(title: t.label, selected: t.key == tab.key, small: true) { researchTab = t.key }
                            .frame(minHeight: 44)
                    }
                }
            }
            ForEach(tab.rows) { r in
                let prop = model.prop(player: r.player, stat: r.stat, line: r.line, game: r.game)
                let move = r.move ?? 0
                moverRow(prop, player: r.player, title: r.name,
                         detail: "\(stat(r.stat)) \(Fmt.num(r.line)) · \(r.team)",
                         value: move == 0 ? "" : "\(abs(move))", caption: move == 0 ? "" : (abs(move) == 1 ? "place" : "places"),
                         color: move > 0 ? Theme.good : Theme.bad, lead: Fmt.ordinal(r.rank),
                         icon: move > 0 ? "arrow.up" : move < 0 ? "arrow.down" : nil,
                         fallback: .init(player: r.player, stat: r.stat, line: r.line, game: r.game, side: .over))
            }
        }
    }

    // MARK: Odds Movement

    func oddsSection(_ odds: [OddsMove]) -> some View {
        section("Odds Movement", "The Over price now against the first price that book posted.") {
            ForEach(Array(odds.enumerated()), id: \.element.id) { i, o in
                oddsRow(o, index: i)
            }
        }
    }

    private func oddsRow(_ o: OddsMove, index i: Int) -> some View {
        let prop = model.prop(player: o.player, stat: o.stat, line: o.line, game: o.game)
        let k = MoversModel.OpenKey(player: o.player, stat: o.stat, line: o.line, game: o.game, side: .over)
        let waiting = model.opening == k.id
        let better = (Odds.decimal(o.now) ?? 0) > (Odds.decimal(o.open) ?? 0)
        let color = better ? Theme.good : Theme.bad
        let words = "Number \(i + 1). \(o.name), \(Fmt.num(o.line)) \(stat(o.stat)), \(Books.name(o.book)). Over price now \(prefs.price(o.now)), \(better ? "better" : "worse") than the opening price of \(prefs.price(o.open))."
        return VStack(alignment: .leading, spacing: 8) {
            tapTarget(prop, fallback: k, label: words) {
                HStack(spacing: 10) {
                    Text("\(i + 1)").font(.system(size: 13, weight: .bold)).monospacedDigit().foregroundStyle(Theme.mute).frame(minWidth: 18, alignment: .leading)
                    PlayerFace(name: o.player, sport: model.loadedSport ?? "", team: o.team, size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(o.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(2).multilineTextAlignment(.leading)
                        Text("\(Fmt.num(o.line)) \(stat(o.stat)) · \(Books.name(o.book))").font(.system(size: 12)).foregroundStyle(Theme.mute).lineLimit(2).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 6)
                    if i > 0 { OddsSpark(move: o, color: color).frame(width: 52, height: 26) }
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(prefs.price(o.now)).font(.system(size: 16, weight: .bold)).monospacedDigit().foregroundStyle(color)
                        Text("Open \(prefs.price(o.open))").font(.system(size: 10)).foregroundStyle(Theme.mute)
                    }
                    if waiting {
                        ProgressView().controlSize(.small).frame(width: 11)
                    } else {
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.mute.opacity(0.6))
                    }
                }
                .padding(.vertical, 3)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            if i == 0 { OddsStepChart(move: o, color: color) }
        }
    }

    // MARK: Line Movement

    func linesSection(_ lines: [LineMove]) -> some View {
        section("Line Movement", "Lines that have moved since a book first posted them.") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 3), spacing: 8) {
                ForEach(lines) { m in lineCell(m) }
            }
        }
    }

    @ViewBuilder
    private func lineCell(_ m: LineMove) -> some View {
        let prop = model.prop(player: m.player, stat: m.stat, line: m.to, game: m.game)
        let k = MoversModel.OpenKey(player: m.player, stat: m.stat, line: m.to, game: m.game, side: .over)
        let up = m.to > m.from
        tapTarget(prop, fallback: k, label: "\(m.name), \(stat(m.stat)). Line \(up ? "rose" : "fell") from \(Fmt.num(m.from)) to \(Fmt.num(m.to)).") {
            VStack(spacing: 4) {
                PlayerFace(name: m.player, sport: model.loadedSport ?? "", team: m.team, size: 34)
                Text(Fmt.initialName(m.name)).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Text(stat(m.stat)).font(.system(size: 11)).foregroundStyle(Theme.mute).lineLimit(2).multilineTextAlignment(.center)
                    .frame(minHeight: 28, alignment: .top)
                Text("\(Fmt.num(m.from)) → \(Fmt.num(m.to))").font(.system(size: 12, weight: .bold)).monospacedDigit()
                    .foregroundStyle(up ? Theme.good : Theme.bad)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background((up ? Theme.good : Theme.bad).opacity(0.15), in: Capsule())
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.vertical, 8).padding(.horizontal, 4)
            .background(Theme.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
    }

    // MARK: Featured cards: Heater Alert and Increased Usage

    private func featured(icon: String, title: String, sentence: String, caption: String? = nil, prop: Prop?, fallback: MoversModel.OpenKey?) -> some View {
        tapTarget(prop, fallback: fallback, label: [title, sentence, caption].compactMap { $0 }.joined(separator: ". ")) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon).font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.accent)
                    .frame(width: 40, height: 40)
                    .background(Theme.accent.opacity(0.16), in: Circle())
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.text).multilineTextAlignment(.leading)
                    Text(sentence).font(.system(size: 14)).foregroundStyle(Theme.text).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if let caption {
                        Text(caption).font(.system(size: 12)).foregroundStyle(Theme.mute).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if prop != nil || fallback != nil {
                        // the card itself is the one button; this is its label
                        HStack(spacing: 6) {
                            Text("Player Card")
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .accentFill(Capsule())
                        .padding(.top, 2)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.accent.opacity(0.35), lineWidth: 1))
            .contentShape(Rectangle())
        }
    }

    func heaterSection(_ r: MoverRow) -> some View {
        let games = r.of ?? 5
        let count = r.n ?? games
        let span = count >= games ? "in each of the last \(games) games" : "in \(count) of the last \(games) games"
        let sentence = "Over \(Fmt.num(r.line)) \(stat(r.stat)) \(span), averaging \(Fmt.f1(r.avg ?? 0))."
        var parts = [model.shortGame(r.game)]
        if let t = r.gameTime { parts.append(Fmt.compactTime(t)) }
        if !r.price.isEmpty { parts.append("Best Over \(prefs.price(r.price)) at \(Books.name(r.book))") }
        return section("Heater Alert", nil) {
            featured(icon: "flame.fill", title: r.name, sentence: sentence, caption: parts.filter { !$0.isEmpty }.joined(separator: " · "),
                     prop: model.prop(player: r.player, stat: r.stat, line: r.line, game: r.game),
                     fallback: .init(player: r.player, stat: r.stat, line: r.line, game: r.game, side: .over))
        }
    }

    func usageSection(_ card: UsageRow?, _ rows: [UsageRow]) -> some View {
        let ice = (card ?? rows.first)?.isIceTime ?? false
        func clock(_ v: Double) -> String { ice ? IceClock.text(v) : Fmt.f1(v) }
        return section("Increased Usage", ice ? "Ice time over the last 3 games against the season average." : "Minutes over the last 3 games against the season average.") {
            if let c = card {
                let prop = c.stat.flatMap { model.prop(player: c.player, stat: $0, line: c.line, game: "") } ?? model.anyProp(player: c.player)
                let base = "\(ice ? "Ice time is" : "Minutes are") up from \(clock(c.from)) to \(clock(c.to)) over the last 3 games"
                let sentence: String = {
                    if let s = c.stat, let l = c.line, let a = c.avg3 { return base + ", with \(Fmt.f1(a)) \(stat(s)) a game in that stretch against a line of \(Fmt.num(l))." }
                    return base + "."
                }()
                featured(icon: "chart.line.uptrend.xyaxis", title: c.name, sentence: sentence, prop: prop, fallback: .init(player: c.player, stat: nil, line: nil, game: c.game, side: .over))
            }
            ForEach(rows) { u in
                moverRow(model.anyProp(player: u.player), player: u.player, title: u.name,
                         detail: "\(ice ? "Ice Time" : "Minutes"): \(clock(u.from)) → \(clock(u.to))",
                         value: ice ? IceClock.jump(u.jump) : Fmt.signed(u.jump), caption: "Jump", color: Theme.good,
                         fallback: .init(player: u.player, stat: nil, line: nil, game: "", side: .over))
            }
        }
    }

    // MARK: Performers and streaks

    func performerSection(_ title: String, _ subtitle: String, _ rows: [MoverRow]) -> some View {
        section(title, subtitle) {
            ForEach(rows) { r in
                let pct = r.pct ?? 0
                moverRow(model.prop(player: r.player, stat: r.stat, line: r.line, game: r.game), player: r.player, side: r.side, title: r.name,
                         detail: "\(stat(r.stat)): \(r.side.letter) \(Fmt.num(r.line)) → \(Fmt.f1(r.avg ?? 0)) · \(prefs.price(r.price))",
                         value: (pct > 0 ? "+" : "") + String(format: "%.1f%%", pct), caption: "", color: pct >= 0 ? Theme.good : Theme.bad, fallback: key(r))
            }
        }
    }

    func streakSection(_ title: String, _ subtitle: String, _ rows: [MoverRow]) -> some View {
        section(title, subtitle) {
            ForEach(rows) { r in
                let hot = r.side == .over
                moverRow(model.prop(player: r.player, stat: r.stat, line: r.line, game: r.game), player: r.player, side: r.side, title: r.name,
                         detail: "\(stat(r.stat)): \(r.side.letter) \(Fmt.num(r.line)) → \(Fmt.f1(r.avg ?? 0)) · \(prefs.price(r.price))",
                         value: "\(r.n ?? 0)", caption: "Straight", color: hot ? Theme.good : Theme.bad, icon: hot ? "arrow.up" : "arrow.down", fallback: key(r))
            }
        }
    }

    // MARK: Target Defenses (hockey)

    func hockeyTargetsSection(_ list: [MoversModel.HockeyTarget]) -> some View {
        section("Target Defenses", "Tonight's weakest defenses against a position, with the best-hitting prop facing each.") {
            ForEach(list) { t in
                let who = PRPos.words[t.pos]?.plural ?? "players"
                // the club's code, as the basketball rows print theirs ("EDM vs centers · Shots On Goal")
                link(t.prop, title: "\(t.club) vs \(who) · \(PRStat.full(t.stat))",
                     detail: "\(t.prop.name) O \(t.prop.lineText) · L10 \(Fmt.pct(t.prop.hit["l10"]))",
                     value: Fmt.ordinal(t.rank), caption: "of \(t.count)", color: Theme.good, logo: ref.logo(team: t.club, sport: "NHL"))
            }
        }
    }

    // MARK: Injury News

    func injurySection(_ news: [InjuryNews]) -> some View {
        let shown = showAllInjuries ? news : Array(news.prefix(5))
        return section("Injury News", "Players listed out or in doubt on teams playing next, from ESPN's injury feed.") {
            ForEach(shown) { n in
                let line = "\(n.status) vs \(n.opponent)" + (n.reason.isEmpty ? "" : " · \(n.reason)")
                moverRow(n.prop, player: n.name, title: n.name,
                         detail: (n.pos.isEmpty ? n.team : "\(n.team) · \(n.pos)") + "\n" + line,
                         value: "", caption: "", color: Theme.text,
                         trailing: n.gameTime.map { Fmt.compactTime($0) },
                         fallback: n.onBoard ? .init(player: n.rawName, stat: nil, line: nil, game: "", side: .over) : nil)
            }
            if news.count > 5 {
                Button { withAnimation(.snappy(duration: 0.2)) { showAllInjuries.toggle() } } label: {
                    Text(showAllInjuries ? "Show Less" : "Show All")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.link)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Charts

/// The prices as payouts (decimal odds), oldest first, with their times.
private func oddsSeries(_ m: OddsMove) -> [(date: Date, value: Double)] {
    m.points.compactMap { p in
        guard let d = p.date, let v = Odds.decimal(p.price) else { return nil }
        return (d, v)
    }
}

/// A small line of the same prices, for the rows under the first.
struct OddsSpark: View {
    let move: OddsMove
    let color: Color

    var body: some View {
        let s = oddsSeries(move)
        if s.count >= 2 {
            Chart {
                ForEach(Array(s.enumerated()), id: \.offset) { _, p in
                    LineMark(x: .value("Time", p.date), y: .value("Payout", p.value))
                        .interpolationMethod(.stepEnd)
                        .foregroundStyle(color)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .accessibilityHidden(true)
        }
    }
}

/// The first row's chart: every saved price as a step line, a dashed line at the opening price, and the first and last
/// times under it in Central time.
struct OddsStepChart: View {
    let move: OddsMove
    let color: Color
    @EnvironmentObject private var prefs: Prefs

    var body: some View {
        let s = oddsSeries(move)
        if s.count >= 2 {
            let open = Odds.decimal(move.open) ?? s[0].value
            let values = s.map(\.value) + [open]
            let lo = values.min() ?? 1, hi = values.max() ?? 2
            let pad = max((hi - lo) * 0.2, 0.05)
            VStack(spacing: 4) {
                Chart {
                    RuleMark(y: .value("Open", open))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .foregroundStyle(Theme.mute.opacity(0.8))
                    ForEach(Array(s.enumerated()), id: \.offset) { _, p in
                        LineMark(x: .value("Time", p.date), y: .value("Payout", p.value))
                            .interpolationMethod(.stepEnd)
                            .foregroundStyle(color)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        PointMark(x: .value("Time", p.date), y: .value("Payout", p.value))
                            .foregroundStyle(color)
                            .symbolSize(24)
                    }
                }
                .chartYScale(domain: max(1.01, lo - pad)...(hi + pad))
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in
                        AxisGridLine().foregroundStyle(Theme.line.opacity(0.5))
                        AxisValueLabel {
                            if let d = v.as(Double.self) {
                                Text(prefs.price(Odds.american(fromDecimal: d))).font(.system(size: 10)).foregroundStyle(Theme.mute)
                            }
                        }
                    }
                }
                .frame(height: 110)
                HStack {
                    Text(Fmt.shortStamp(s.first?.date) + " CT")
                    Spacer()
                    Text(Fmt.shortStamp(s.last?.date) + " CT")
                }
                .font(.system(size: 10))
                .foregroundStyle(Theme.mute)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Over price from \(prefs.price(move.open)) to \(prefs.price(move.now))")
        }
    }
}
