import SwiftUI

// MARK: - College Matchup page
// Opens from the Matchup tile of a college card. Pushed onto the player card's navigation stack, so the
// system back button is the way out. The Team page (CollegeTeam.swift) shares its Past Games, Team
// Defense and Health cards.

/// A Team page that is ready to push.
struct CollegeTeamRoute: Hashable, Identifiable {
    let key: String
    let id = UUID()
}

/// Display names of the stats the tables carry.
enum CollegeStat {
    /// the menu's order and names
    static let menu: [(key: String, title: String)] = [
        ("pts", "Points"), ("ast", "Assists"), ("reb", "Rebounds"), ("tpm", "3PTM"), ("pra", "Pts + Reb + Ast"),
        ("pr", "Pts + Reb"), ("pa", "Pts + Ast"), ("ra", "Reb + Ast"), ("tov", "Turnovers"),
    ]
    /// the DEF table's columns
    static let columns: [(key: String, title: String)] = [
        ("pts", "PTS"), ("ast", "AST"), ("reb", "REB"), ("tpm", "3PTM"), ("pra", "PRA"), ("pr", "PR"), ("pa", "PA"), ("ra", "RA"), ("tov", "TOV"),
    ]

    static func title(_ key: String) -> String { menu.first { $0.key == key }?.title ?? key.uppercased() }

    /// "Pts" in "13.3 Pts/G"
    static func unit(_ key: String) -> String {
        ["pts": "Pts", "reb": "Reb", "ast": "Ast", "tpm": "3PTM", "pra": "PRA", "pr": "PR", "pa": "PA", "ra": "RA", "tov": "TOV"][key] ?? key.uppercased()
    }
}

struct CollegeMatchupPage: View {
    @ObservedObject var m: DetailModel
    let c: CollegeContext
    @State private var team: CollegeTeamRoute?

    private var statKey: String? { College.statKey(prop: m.row.stat) }

    /// the day of the game, in Central time like every time in the app
    private var today: Int? {
        if let t = m.row.gameTime { return College.centralDay(t) }
        return c.opp?.next.flatMap { College.parseStart($0.start) }.flatMap(College.centralDay)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let r = c.oppRef {
                    CollegeBanner(name: c.oppName, conference: r.conference, record: c.opp?.recordText, color: c.oppColor, logoID: r.id) {
                        team = CollegeTeamRoute(key: r.key)
                    }
                }
                if let opp = c.opp {
                    CollegePastGames(team: opp, index: c.index) { team = CollegeTeamRoute(key: $0) }
                }
                CollegeOverviewCard(m: m, c: c)
                if let opp = c.opp, let key = statKey {
                    CollegeDefenseBlock(team: opp, index: c.index, propStat: key, line: m.row.line, startPos: c.pos, startStat: key,
                                        venue: c.oppDefenseVenue, info: m.collegeInfo("cbDefense"))
                }
                if let opp = c.opp, let today {
                    CollegeHealthCard(team: opp, today: today, title: "Opponent Health", info: m.collegeInfo("cbHealth"))
                }
                HockeyOddsCard(m: m)
                CollegeGameOddsCard(m: m, c: c)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 30)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text("\(m.displayName) vs \(c.oppAb)").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.text)
                    Text("Matchup").font(.system(size: 11)).foregroundStyle(Theme.mute)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
        }
        .navigationDestination(item: $team) { CollegeTeamPage(key: $0.key).loudBack() }
        .accessibilityIdentifier("college.matchup.page")
        // a pushed page does not take the environment of the page it was pushed from, so it has its own
        .playerLinks()
    }
}

// MARK: - Past games

/// The team's latest 8 games, newest first. A chip whose other team is in the index opens that team's page.
struct CollegePastGames: View {
    let team: CollegeTeam
    let index: CollegeIndex
    let onOpen: (String) -> Void

    var body: some View {
        let games = Array(team.games.suffix(8).reversed())
        if !games.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("PAST GAMES").font(.system(size: 11, weight: .semibold)).tracking(0.6).foregroundStyle(Theme.mute)
                    .accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(games.enumerated()), id: \.offset) { _, g in
                            if index.teams[g.oppKey] != nil {
                                Button { onOpen(g.oppKey) } label: { chip(g) }
                                    .buttonStyle(PressStyle())
                                    .accessibilityHint("Opens that team's page.")
                            } else {
                                chip(g)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func chip(_ g: CollegeGame) -> some View {
        let home = g.venue == "h"
        let mine = (ab: team.ab, id: team.id, score: g.own)
        let other = (ab: g.oppAb, id: index.teams[g.oppKey]?.id ?? "", score: g.theirs)
        let top = home ? other : mine, bottom = home ? mine : other
        func line(_ t: (ab: String, id: String, score: Int), _ won: Bool) -> some View {
            HStack(spacing: 5) {
                CollegeLogo(id: t.id, size: 15)
                Text(t.ab).frame(width: 44, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
                Text("\(t.score)").frame(width: 24, alignment: .trailing)
            }
            .font(.system(size: 13, weight: won ? .bold : .regular)).monospacedDigit()
            .foregroundStyle(won ? Theme.text : Theme.mute)
        }
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                line(top, top.score > bottom.score)
                line(bottom, bottom.score > top.score)
            }
            VStack(alignment: .trailing, spacing: 2) {
                Text("Final")
                Text(g.label)
            }
            .font(.system(size: 10)).foregroundStyle(Theme.mute)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.edge, lineWidth: Theme.edgeWidth))
        .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(top.ab) \(top.score), \(bottom.ab) \(bottom.score), Final, \(g.label)")
    }
}

// MARK: - Matchup overview

struct CollegeOverviewCard: View {
    @ObservedObject var m: DetailModel
    let c: CollegeContext

    private static let bars: [(key: String, title: String)] = [("pts", "Points"), ("ast", "Assists"), ("tpm", "3-Pointers Made"), ("reb", "Rebounds")]

    private var statKey: String? { College.statKey(prop: m.row.stat) }

    var body: some View {
        if let key = statKey, let oppKey = c.oppKey, let si = c.index.statIndex(key) {
            let rows: [(title: String, rank: Int)] = Self.bars.compactMap { b in
                guard let i = c.index.statIndex(b.key), let r = c.index.rank(team: oppKey, pos: c.pos, stat: i) else { return nil }
                return (b.title, r.rank)
            }
            let mine = c.player.flatMap { si < $0.avg.count ? $0.avg[si] : nil }
            let allowed = c.opp.flatMap { si < $0.def.count ? $0.def[si]?.value : nil }
            VStack(spacing: 12) {
                HockeyCardTitle(text: "Matchup Overview")
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        HockeyHeadshot(name: m.displayName, url: c.player?.photoURL, size: 52)
                        Text(m.displayName).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text)
                            .lineLimit(2).minimumScaleFactor(0.8)
                        if let mine {
                            Text("\(Fmt.f1(mine)) \(CollegeStat.unit(key))/G").font(.system(size: 12)).foregroundStyle(Theme.mute)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    Text("VS").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.mute).padding(.top, 18)
                    VStack(alignment: .trailing, spacing: 4) {
                        CollegeLogoDisc(id: c.oppRef?.id ?? "", size: 52)
                        Text(c.oppName).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text)
                            .multilineTextAlignment(.trailing).lineLimit(2).minimumScaleFactor(0.8)
                        if let allowed {
                            Text("\(Fmt.f1(allowed)) \(CollegeStat.unit(key)) Allowed").font(.system(size: 12)).foregroundStyle(Theme.mute)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .accessibilityElement(children: .combine)
                }
                if !rows.isEmpty {
                    Text("Matchup Favorability")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(spacing: 10) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, r in bar(r.title, r.rank) }
                    }
                }
                HStack(alignment: .center) {
                    Text("NCAAM · Regular Season · \(c.index.season)")
                        .font(.system(size: 11)).foregroundStyle(Theme.mute)
                    Spacer(minLength: 8)
                    InfoButton(ref: m.collegeInfo("cbMatchup"), size: 36)
                }
            }
            .card()
        }
    }

    private func bar(_ title: String, _ rank: Int) -> some View {
        let third = College.third(rank: rank, of: c.n)
        let fill = CGFloat(min(max(Double(rank) / Double(max(c.n, 1)), 0), 1))
        return VStack(spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text("Rank: \(Fmt.ordinal(rank))")
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.mute)
            GeometryReader { geo in
                ZStack(alignment: .trailing) {
                    RoundedRectangle(cornerRadius: 4).fill(Theme.fill)
                    RoundedRectangle(cornerRadius: 4).fill(third.color).frame(width: geo.size.width * fill)
                }
            }
            .frame(height: 22)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(c.oppAb) ranks \(Fmt.ordinal(rank)) of \(c.n), \(third.spoken)")
    }
}

// MARK: - Team defense: recent games against it, and its DEF table

/// "<AB> Team Defense": what opposing players did against the team lately, and where the team ranks in what it allows.
/// On the Matchup page it starts on the player's position and the prop's stat; on a Team page on All Positions and Points.
struct CollegeDefenseBlock: View {
    let team: CollegeTeam
    let index: CollegeIndex
    /// the stat behind the prop on screen, for the arrows; nil on a Team page
    let propStat: String?
    let line: Double?
    let venue: String
    let info: InfoRef
    @State private var pos: String?
    @State private var stat: String
    @State private var shown = 5

    init(team: CollegeTeam, index: CollegeIndex, propStat: String?, line: Double?, startPos: String?, startStat: String, venue: String, info: InfoRef) {
        self.team = team
        self.index = index
        self.propStat = propStat
        self.line = line
        self.venue = venue
        self.info = info
        _pos = State(initialValue: College.posIndex(startPos) > 0 ? startPos?.uppercased() : nil)
        _stat = State(initialValue: startStat)
    }

    private static let positions: [(key: String?, title: String)] = [(nil, "All Positions"), ("G", "Guards"), ("F", "Forwards"), ("C", "Centers")]

    private var posTitle: String { Self.positions.first { $0.key == pos }?.title ?? "All Positions" }
    private var rows: [CollegeVs] { team.vs.filter { pos == nil || $0.pos == pos } }

    var body: some View {
        if !team.vs.isEmpty || team.def.contains(where: { $0 != nil }) {
            VStack(alignment: .leading, spacing: 12) {
                Text("\(team.ab) Team Defense").font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.trailing, 30)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // an overlay, so the "i" never makes the row taller
                    .overlay(alignment: .trailing) { InfoButton(ref: info) }
                recent
                table
            }
            .card()
        }
    }

    // MARK: recent games

    private var recent: some View {
        let list = rows
        let visible = Array(list.prefix(shown))
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Recent Games Vs").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                Menu {
                    ForEach(Self.positions, id: \.title) { p in
                        Button { pos = p.key; shown = 5 } label: {
                            if p.key == pos { Label(p.title, systemImage: "checkmark") } else { Text(p.title) }
                        }
                    }
                } label: { MenuPill(title: posTitle) }
                .accessibilityLabel("Position: \(posTitle)")
                .accessibilityIdentifier("college.defense.position")
                Menu {
                    ForEach(CollegeStat.menu, id: \.key) { s in
                        Button { stat = s.key; shown = 5 } label: {
                            if s.key == stat { Label(s.title, systemImage: "checkmark") } else { Text(s.title) }
                        }
                    }
                } label: { MenuPill(title: CollegeStat.title(stat)) }
                .accessibilityLabel("Stat: \(CollegeStat.title(stat))")
                .accessibilityIdentifier("college.defense.stat")
            }
            if list.isEmpty {
                Text("No \(CollegeStat.title(stat)) results for \(College.group(pos)) yet.")
                    .font(.system(size: 13)).foregroundStyle(Theme.mute)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Text("PLAYER").frame(maxWidth: .infinity, alignment: .leading)
                        Text("RESULT").frame(width: 70, alignment: .leading)
                        Text("DATE").frame(width: 96, alignment: .trailing)
                    }
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.mute)
                    .padding(.bottom, 6)
                    .accessibilityHidden(true)
                    ForEach(Array(visible.enumerated()), id: \.offset) { _, r in
                        Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1)
                        row(r)
                    }
                }
                if shown < list.count {
                    Button {
                        withAnimation(.snappy(duration: 0.25)) { shown += 10 }
                    } label: {
                        HStack(spacing: 5) {
                            Text("More Results")
                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                        }
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                        .padding(.horizontal, 14).frame(minHeight: 34)
                        .background(Theme.chip, in: Capsule())
                        .overlay(Capsule().stroke(Theme.line.opacity(0.5), lineWidth: 1))
                    }
                    .buttonStyle(PressStyle())
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("college.defense.more")
                }
            }
        }
    }

    private func row(_ r: CollegeVs) -> some View {
        let v = r.value(stat) ?? 0
        var arrow = 0
        if let propStat, propStat == stat, let line { arrow = v > line ? 1 : v < line ? -1 : 0 }
        let g = r.game >= 0 && r.game < team.games.count ? team.games[r.game] : nil
        let when = [g?.oppAb, g?.label].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        return HStack {
            Text(r.name).lineLimit(1).foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 3) {
                if arrow != 0 { HockeyTriangle(dir: arrow, size: 8) }
                Text(Fmt.num(v)).foregroundStyle(Theme.text)
            }
            .frame(width: 70, alignment: .leading)
            Text(when).font(.system(size: 12)).foregroundStyle(Theme.mute).frame(width: 96, alignment: .trailing)
        }
        .font(.system(size: 14)).monospacedDigit()
        .padding(.vertical, 9)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(r.name), \(Fmt.num(v)) \(CollegeStat.title(stat).lowercased()), \(when)"
                            + (arrow > 0 ? ", over the line" : arrow < 0 ? ", under the line" : ""))
    }

    // MARK: DEF table

    @ViewBuilder
    private var table: some View {
        if team.def.contains(where: { $0 != nil }) {
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: 76, height: 1)
                        ForEach(CollegeStat.columns, id: \.key) { s in Text(s.title).frame(width: 66, alignment: .leading) }
                    }
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.mute)
                    .padding(.bottom, 6)
                    .accessibilityHidden(true)
                    ForEach(["Overall", venue], id: \.self) { label in
                        Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1)
                        HStack(spacing: 0) {
                            Text(label).foregroundStyle(Theme.text).frame(width: 76, alignment: .leading)
                            ForEach(CollegeStat.columns, id: \.key) { s in cell(s, label) }
                        }
                        .font(.system(size: 14)).monospacedDigit()
                        .padding(.vertical, 10)
                    }
                }
            }
        }
    }

    private func rank(_ key: String, _ label: String) -> Int {
        guard let i = index.statIndex(key), i < team.def.count, let d = team.def[i] else { return 0 }
        return label == "Overall" ? d.rank : label == "Home" ? d.homeRank : d.awayRank
    }

    @ViewBuilder
    private func cell(_ s: (key: String, title: String), _ label: String) -> some View {
        let r = rank(s.key, label)
        let third = College.third(rank: r, of: index.n)
        Group {
            if r > 0 {
                HStack(spacing: 4) {
                    switch third {
                    case .soft: HockeyTriangle(dir: 1, size: 9)
                    case .tough: HockeyTriangle(dir: -1, size: 9)
                    case .middle: Circle().fill(Theme.mute).frame(width: 7, height: 7)
                    }
                    Text(Fmt.ordinal(r)).foregroundStyle(Theme.text)
                }
            } else {
                Text("–").foregroundStyle(Theme.mute)
            }
        }
        .frame(width: 66, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(r > 0 ? "\(label), \(CollegeStat.title(s.key)): ranked \(Fmt.ordinal(r)), \(third.spoken)" : "\(label), \(CollegeStat.title(s.key)): no rank")
    }
}

// MARK: - Health

/// How rested a team is before a game: days of rest, games over the last 8 days, and a four-bar battery.
struct CollegeHealthCard: View {
    let team: CollegeTeam
    /// day number of the game
    let today: Int
    let title: String
    let info: InfoRef

    var body: some View {
        if let hl = College.health(gameDays: team.games.compactMap { Hockey.dayNumber($0.date) }, today: today) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.mute)
                    Text(College.healthText(team: team.name, rest: hl.rest, games: hl.games))
                        .font(.system(size: 14)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                    Image(systemName: ["battery.25", "battery.25", "battery.50", "battery.75", "battery.100"][hl.bars])
                        .font(.system(size: 40))
                        .foregroundStyle(hl.bars >= 3 ? Theme.good : hl.bars == 2 ? Theme.mid : Theme.bad)
                        .accessibilityLabel("\(hl.bars) of 4 bars")
                }
                Spacer(minLength: 8)
                CollegeLogo(id: team.id, size: 64)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CollegeColor(team.color).background.opacity(0.18), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.edge, lineWidth: Theme.edgeWidth))
            .overlay(alignment: .topTrailing) { InfoButton(ref: info).padding(12) }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("college.health")
        }
    }
}

// MARK: - Game odds

struct CollegeGameOddsCard: View {
    @ObservedObject var m: DetailModel
    let c: CollegeContext
    @EnvironmentObject private var prefs: Prefs

    private struct OddsSide {
        let ab: String
        let id: String
        let spread: String
        let spreadPrice: String
        let total: String
        let totalPrice: String
        let moneyline: String
    }

    var body: some View {
        let table: CollegeTeam? = c.own?.odds != nil ? c.own : c.opp?.odds != nil ? c.opp : nil
        if let table, let odds = table.odds, let sides = College.sides(of: m.row.game, index: c.index) {
            let otherKey = table.key == c.ownKey ? c.oppKey : c.ownKey
            let other = otherKey.flatMap { c.index.teams[$0] }
            let mineFirst = sides.away == table.key
            let a = side(ab: table.ab, id: table.id, odds: odds, mine: true, first: mineFirst)
            let b = side(ab: other?.ab ?? "", id: other?.id ?? "", odds: odds, mine: false, first: !mineFirst)
            let rows = mineFirst ? [a, b] : [b, a]
            VStack(alignment: .leading, spacing: 12) {
                HockeyCardTitle(text: "Game Odds")
                if let t = m.row.gameTime ?? table.next.flatMap({ College.parseStart($0.start) }) {
                    Text(Fmt.gameTime(t)).font(.system(size: 13)).foregroundStyle(Theme.mute)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Color.clear.frame(width: 84, height: 1)
                        Text("SPREAD").frame(maxWidth: .infinity)
                        Text("TOTAL").frame(maxWidth: .infinity)
                        Text("MONEYLINE").frame(maxWidth: .infinity)
                    }
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.mute)
                    .padding(.bottom, 6)
                    .accessibilityHidden(true)
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                        Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1)
                        HStack(spacing: 8) {
                            HStack(spacing: 6) {
                                CollegeLogo(id: r.id, size: 22)
                                Text(r.ab).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .frame(width: 84, alignment: .leading)
                            cell(r.spread, r.spreadPrice)
                            cell(r.total, r.totalPrice)
                            cell(r.moneyline, nil)
                        }
                        .padding(.vertical, 10)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(r.ab): spread \(r.spread) at \(r.spreadPrice), total \(r.total) at \(r.totalPrice), moneyline \(r.moneyline)")
                    }
                }
                HStack(alignment: .center) {
                    Text("Odds from \(Books.name(odds.by)).").font(.system(size: 11)).foregroundStyle(Theme.mute)
                    Spacer(minLength: 8)
                    InfoButton(ref: m.collegeInfo("cbOdds"), size: 36)
                }
            }
            .card()
        }
    }

    /// One team's cells. `first` is the team listed first in the board's game string: its total is the Over.
    private func side(ab: String, id: String, odds: CollegeOdds, mine: Bool, first: Bool) -> OddsSide {
        func price(_ v: Double?) -> String { v.map { prefs.price(Fmt.num($0)) } ?? "–" }
        let spread = odds.spread.map { mine ? $0 : -$0 }
        let spreadText = spread.map { $0 == 0 ? "PK" : ($0 > 0 ? "+" : "") + Fmt.num($0) } ?? "–"
        let sp = odds.spreadPrices, tp = odds.totalPrices, ml = odds.moneyline
        let i = mine ? 0 : 1
        return OddsSide(ab: ab, id: id, spread: spreadText, spreadPrice: price(sp.count > i ? sp[i] : nil),
                    total: odds.total.map { (first ? "O " : "U ") + Fmt.num($0) } ?? "–",
                    totalPrice: price(tp.count > (first ? 0 : 1) ? tp[first ? 0 : 1] : nil),
                    moneyline: price(ml.count > i ? ml[i] : nil))
    }

    private func cell(_ top: String, _ bottom: String?) -> some View {
        VStack(spacing: 2) {
            Text(top).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
            if let bottom { Text(bottom).font(.system(size: 11)).foregroundStyle(Theme.mute) }
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity)
    }
}
