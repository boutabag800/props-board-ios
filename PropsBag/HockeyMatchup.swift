import SwiftUI

// MARK: - Matchup page
// Opens from the Matchup Insights pill of the Shot Outcomes card. Pushed onto the player card's
// navigation stack, so the system back button is the way out.

struct HockeyMatchupPage: View {
    @ObservedObject var m: DetailModel
    let h: HockeyContext
    /// opens the page of a game from its Past Games chip
    @StateObject private var opener = GameOpener()

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                banner
                pastGames
                HockeyOverviewCard(m: m, h: h)
                HockeyRecentCard(m: m, h: h)
                HockeyPowerPlayCard(h: h, m: m)
                HockeyDefTable(h: h, m: m)
                HockeyHealthCard(m: m, h: h)
                HockeyOddsCard(m: m)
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
                    Text("\(m.displayName) vs \(h.opp)").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.text)
                    Text("Matchup").font(.system(size: 11)).foregroundStyle(Theme.mute)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
        }
        .accessibilityIdentifier("hockey.matchup.page")
        .gameOpener(opener)
        // a pushed page does not take the environment of the page it was pushed from, so it has its own
        .playerLinks()
    }

    private var banner: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 6) {
                Text(h.oppName).font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let c = h.club, !c.conference.isEmpty {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(c.conference) Conference")
                        if let r = c.confRank { Text("\(Fmt.ordinal(r)) Place") }
                    }
                    .font(.system(size: 13)).foregroundStyle(Theme.mute)
                }
            }
            Spacer(minLength: 8)
            HockeyLogo(code: h.opp, size: 96)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var pastGames: some View {
        if let c = h.club, !c.past.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("PAST GAMES").font(.system(size: 11, weight: .semibold)).tracking(0.6).foregroundStyle(Theme.mute)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(c.past.enumerated()), id: \.offset) { _, g in chip(g) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// With the game's id the chip opens that game's page; an older table has none and the chip stays plain.
    @ViewBuilder
    private func chip(_ g: HockeyPastGame) -> some View {
        let spoken = chipSpoken(g)
        if let id = g.id {
            Button { opener.open(sport: "NHL", id: id) } label: { chipBody(g).contentShape(Rectangle()) }
                .buttonStyle(PressStyle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
                .accessibilityHint("Opens the game page")
                .accessibilityAddTraits(.isButton)
        } else {
            chipBody(g)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
        }
    }

    private func chipSides(_ g: HockeyPastGame) -> (away: String, home: String, awayScore: Int, homeScore: Int, final: String) {
        (g.home ? g.opp : h.opp, g.home ? h.opp : g.opp, g.home ? g.goalsAgainst : g.goalsFor, g.home ? g.goalsFor : g.goalsAgainst,
         g.kind == "OT" || g.kind == "SO" ? "Final/\(g.kind)" : "Final")
    }

    private func chipSpoken(_ g: HockeyPastGame) -> String {
        let c = chipSides(g)
        return "\(c.away) \(c.awayScore), \(c.home) \(c.homeScore), \(c.final), \(Hockey.md(g.date))"
    }

    private func chipBody(_ g: HockeyPastGame) -> some View {
        let (away, home, awayScore, homeScore, final) = chipSides(g)
        func line(_ code: String, _ score: Int, _ won: Bool) -> some View {
            HStack(spacing: 5) {
                HockeyLogo(code: code, size: 15)
                Text(code).frame(width: 34, alignment: .leading)
                Text("\(score)").frame(width: 16, alignment: .trailing)
            }
            .font(.system(size: 13, weight: won ? .bold : .regular)).monospacedDigit()
            .foregroundStyle(won ? Theme.text : Theme.mute)
        }
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                line(away, awayScore, awayScore > homeScore)
                line(home, homeScore, homeScore > awayScore)
            }
            VStack(alignment: .trailing, spacing: 2) {
                Text(final)
                Text(Hockey.md(g.date))
            }
            .font(.system(size: 10)).foregroundStyle(Theme.mute)
            if g.id != nil {
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.mute.opacity(0.6))
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.edge, lineWidth: Theme.edgeWidth))
        .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
    }
}

// MARK: - Matchup overview

struct HockeyOverviewCard: View {
    @ObservedObject var m: DetailModel
    let h: HockeyContext

    /// The viewed prop's own stat first, then the rest, among the ones the club's table has. Hits join the list on a
    /// Hits tab only, and lead it.
    private var stats: [HockeyStat] {
        let own = HockeyStat.of(prop: m.row.stat)
        let all: [HockeyStat] = [.sog, .p, .a, .g, .blk] + (own == .hit ? [.hit] : [])
        let ordered = (own.map { [$0] } ?? []) + all.filter { $0 != own }
        let table = h.club?.allowed["all"]?["ALL"] ?? [:]
        return ordered.filter { table[$0.rawValue] != nil }
    }

    var body: some View {
        if let first = stats.first, let table = h.club?.allowed["all"]?["ALL"] {
            let games = h.skater.games
            let mine = games.isEmpty ? nil : games.reduce(0) { $0 + first.value($1) } / Double(games.count)
            VStack(spacing: 12) {
                HockeyCardTitle(text: "Matchup Overview")
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        HockeyHeadshot(name: m.displayName, url: h.skater.headshot, size: 52)
                        Text(m.displayName).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text)
                            .lineLimit(2).minimumScaleFactor(0.8)
                        if let mine {
                            Text("\(Hockey.h1(mine)) \(first.short)/G").font(.system(size: 12)).foregroundStyle(Theme.mute)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    Text("VS").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.mute).padding(.top, 18)
                    VStack(alignment: .trailing, spacing: 4) {
                        HockeyLogoDisc(code: h.opp, size: 52)
                        Text(h.oppName).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text)
                            .multilineTextAlignment(.trailing).lineLimit(2).minimumScaleFactor(0.8)
                        if let a = table[first.rawValue] {
                            Text("\(Hockey.h1(a.value)) \(first.short) Allowed").font(.system(size: 12)).foregroundStyle(Theme.mute)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .accessibilityElement(children: .combine)
                }
                Text("Matchup Favorability")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                VStack(spacing: 10) {
                    ForEach(stats, id: \.rawValue) { s in
                        if let a = table[s.rawValue] { bar(s, a) }
                    }
                }
                HStack(alignment: .center) {
                    Text("NHL\nRegular Season\n\(h.league.season.isEmpty ? h.skater.season : h.league.season)")
                        .font(.system(size: 11)).foregroundStyle(Theme.mute)
                    Spacer(minLength: 8)
                    InfoButton(ref: h.info("hkOverview", m, name: m.displayName), size: 36)
                }
            }
            .card()
        }
    }

    private func bar(_ s: HockeyStat, _ a: HockeyAllowed) -> some View {
        let color = a.rank >= 23 ? Theme.good : a.rank <= 10 ? Theme.bad : Theme.mid
        let fill = CGFloat(max(0, min(32, 33 - a.rank))) / 32
        return VStack(spacing: 4) {
            HStack {
                Text(s.title.uppercased())
                Spacer()
                Text("RANK: \(Fmt.ordinal(a.rank).uppercased())")
            }
            .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.mute)
            GeometryReader { geo in
                ZStack(alignment: .trailing) {
                    RoundedRectangle(cornerRadius: 4).fill(Theme.fill)
                    RoundedRectangle(cornerRadius: 4).fill(color).frame(width: geo.size.width * fill)
                }
            }
            .frame(height: 22)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(s.title): \(h.opp) ranks \(Fmt.ordinal(a.rank)), allowing \(Hockey.h1(a.value)) per game")
    }
}

// MARK: - Recent games against the club

struct HockeyRecentCard: View {
    @ObservedObject var m: DetailModel
    let h: HockeyContext
    @State private var group: String?
    @State private var stat: HockeyStat?
    @State private var all = false

    private static let groups = ["D", "C", "W", "F"]
    private static let stats: [HockeyStat] = [.p, .g, .a, .sog, .blk, .hit]

    private var ownStat: HockeyStat? { HockeyStat.of(prop: m.row.stat) }
    private var g: String { group ?? h.group }
    private var s: HockeyStat { stat ?? ownStat ?? .p }

    private var rows: [HockeyRecentSkater] {
        (h.club?.recent ?? []).filter { g == "F" ? ($0.group == "C" || $0.group == "W") : $0.group == g }
    }

    var body: some View {
        if let club = h.club, !club.recent.isEmpty {
            let list = rows
            let shown = all ? list : Array(list.prefix(5))
            VStack(alignment: .leading, spacing: 10) {
                Text("\(h.opp) Team Defense").font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.trailing, 30)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // an overlay, so the "i" never makes the row taller
                    .overlay(alignment: .trailing) { InfoButton(ref: h.info("hkRecent", m, name: m.displayName)) }
                HStack(spacing: 8) {
                    Text("Recent Games vs").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                    Menu {
                        ForEach(Self.groups, id: \.self) { k in
                            Button { group = k; all = false } label: {
                                if k == g { Label(Hockey.groupName(k), systemImage: "checkmark") } else { Text(Hockey.groupName(k)) }
                            }
                        }
                    } label: { MenuPill(title: Hockey.groupName(g)) }
                    .accessibilityLabel("Position group: \(Hockey.groupName(g))")
                    .accessibilityIdentifier("hockey.matchup.group")
                    Menu {
                        ForEach(Self.stats, id: \.rawValue) { k in
                            Button { stat = k; all = false } label: {
                                if k == s { Label(k.title, systemImage: "checkmark") } else { Text(k.title) }
                            }
                        }
                    } label: { MenuPill(title: s.title) }
                    .accessibilityLabel("Stat: \(s.title)")
                    .accessibilityIdentifier("hockey.matchup.stat")
                }
                if list.isEmpty {
                    Text("No \(Hockey.groupName(g).lowercased()) in \(h.opp)'s last three games.")
                        .font(.system(size: 13)).foregroundStyle(Theme.mute)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(spacing: 0) {
                        HStack {
                            Text("PLAYER").frame(maxWidth: .infinity, alignment: .leading)
                            Text("RESULT").frame(width: 70, alignment: .leading)
                            Text("DATE").frame(width: 84, alignment: .trailing)
                        }
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.mute)
                        .padding(.bottom, 6)
                        .accessibilityHidden(true)
                        ForEach(Array(shown.enumerated()), id: \.offset) { _, r in
                            Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1)
                            row(r)
                        }
                    }
                    if !all, list.count > 5 {
                        Button {
                            withAnimation(.snappy(duration: 0.25)) { all = true }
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
                        .accessibilityIdentifier("hockey.matchup.more")
                    }
                }
            }
            .card()
        }
    }

    private func row(_ r: HockeyRecentSkater) -> some View {
        let v = s.value(r)
        var arrow = 0
        if s == ownStat, let line = m.row.line { arrow = v > line ? 1 : v < line ? -1 : 0 }
        return HStack {
            PlayerLink(r.name, sport: "NHL", stat: m.row.stat, own: m.row.player) { _ in
                Text(r.name).lineLimit(1)
            }
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 3) {
                if arrow != 0 { HockeyTriangle(dir: arrow, size: 8) }
                Text(Fmt.num(v)).foregroundStyle(Theme.text)
            }
            .frame(width: 70, alignment: .leading)
            Text("\(r.opp) \(r.date)").font(.system(size: 12)).foregroundStyle(Theme.mute).frame(width: 84, alignment: .trailing)
        }
        .font(.system(size: 14)).monospacedDigit()
        .padding(.vertical, 9)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(r.name), \(Fmt.num(v)) \(s.title.lowercased()) against \(r.opp) on \(r.date)"
                            + (arrow > 0 ? ", over the line" : arrow < 0 ? ", under the line" : ""))
    }
}

// MARK: - Power play

struct HockeyPowerPlayCard: View {
    let h: HockeyContext
    @ObservedObject var m: DetailModel

    private var mine: HockeySpecial? { h.league.pp[h.own] }
    private var theirs: HockeySpecial? { h.club?.pk ?? h.league.pk[h.opp] }

    var body: some View {
        if let mine, let theirs, let mp = mine.pct, let mg = mine.perGame, let tp = theirs.pct, let tg = theirs.perGame {
            VStack(spacing: 12) {
                HockeyCardTitle(text: "Power Play Insights", info: h.info("hkPower", m, name: m.displayName))
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        HockeyLogoDisc(code: h.own, size: 52)
                        Text(h.ownName).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text)
                            .lineLimit(2).minimumScaleFactor(0.8)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(Hockey.h1(mp))% Power Play")
                            Text("\(Hockey.h1(mg)) PP Drawn/Game")
                        }
                        .font(.system(size: 12)).foregroundStyle(Theme.mute)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    Text("VS").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.mute).padding(.top, 18)
                    VStack(alignment: .trailing, spacing: 4) {
                        HockeyLogoDisc(code: h.opp, size: 52)
                        Text(h.oppName).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text)
                            .multilineTextAlignment(.trailing).lineLimit(2).minimumScaleFactor(0.8)
                        VStack(alignment: .trailing, spacing: 1) {
                            Text("\(Hockey.h1(tp))% Penalty Kill")
                            Text("\(Hockey.h1(tg)) PP Allowed/Game")
                        }
                        .font(.system(size: 12)).foregroundStyle(Theme.mute)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .accessibilityElement(children: .combine)
                }
                split("POWER PLAY", "PENALTY KILL", left: mine.rank, right: theirs.rank)
                split("POWER PLAYS DRAWN", "PENALTIES TAKEN", left: h.drawnRank(h.own), right: h.takenRank(h.opp))
                Text("NHL\nRegular Season\n\(h.league.season.isEmpty ? h.skater.season : h.league.season)")
                    .font(.system(size: 11)).foregroundStyle(Theme.mute)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .card()
        }
    }

    /// One track split by strength: 33 minus each club's rank, as shares of their sum.
    @ViewBuilder
    private func split(_ leftLabel: String, _ rightLabel: String, left: Int?, right: Int?) -> some View {
        if let left, let right {
            let l = Double(max(33 - left, 1)), r = Double(max(33 - right, 1))
            VStack(spacing: 4) {
                HStack {
                    Text(leftLabel)
                    Spacer()
                    Text(rightLabel)
                }
                .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.mute)
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 4).fill(Theme.mute.opacity(0.55)).frame(width: max((geo.size.width - 2) * l / (l + r), 0))
                        RoundedRectangle(cornerRadius: 4).fill(Theme.accent)
                    }
                }
                .frame(height: 22)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(leftLabel.capitalized): \(h.own) ranks \(Fmt.ordinal(left)), \(h.opp) ranks \(Fmt.ordinal(right)) in \(rightLabel.lowercased())")
        }
    }
}

// MARK: - What the club allows, overall, at home and away

struct HockeyDefTable: View {
    let h: HockeyContext
    @ObservedObject var m: DetailModel

    private static let cols: [HockeyStat] = [.sog, .g, .p, .a, .blk, .hit]

    var body: some View {
        if let c = h.club, c.allowed.values.contains(where: { $0["ALL"] != nil }) {
            VStack(alignment: .leading, spacing: 10) {
                // the table's name is its heading, with the "i" at the right end, as on the website
                Text("\(h.opp) DEF").font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.trailing, 30)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .trailing) { InfoButton(ref: h.info("hkDef", m, name: m.displayName)) }
                ScrollView(.horizontal, showsIndicators: false) {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            Color.clear.frame(width: 76, height: 1)
                            ForEach(Self.cols, id: \.rawValue) { s in Text(s.column).frame(width: 66, alignment: .leading) }
                        }
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.mute)
                        .padding(.bottom, 6)
                        .accessibilityHidden(true)
                        ForEach([("Overall", "all"), ("Home", "home"), ("Away", "away")], id: \.1) { label, venue in
                            Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1)
                            HStack(spacing: 0) {
                                Text(label).foregroundStyle(Theme.text).frame(width: 76, alignment: .leading)
                                ForEach(Self.cols, id: \.rawValue) { s in cell(c.allowed[venue]?["ALL"]?[s.rawValue], s, label) }
                            }
                            .font(.system(size: 14)).monospacedDigit()
                            .padding(.vertical, 10)
                        }
                    }
                }
            }
            .card()
        }
    }

    @ViewBuilder
    private func cell(_ a: HockeyAllowed?, _ s: HockeyStat, _ venue: String) -> some View {
        Group {
            if let a {
                HStack(spacing: 4) {
                    if a.rank >= 23 { HockeyTriangle(dir: 1, size: 9) }
                    else if a.rank <= 10 { HockeyTriangle(dir: -1, size: 9) }
                    else { Circle().fill(Theme.mute).frame(width: 7, height: 7) }
                    Text(Fmt.ordinal(a.rank)).foregroundStyle(Theme.text)
                }
            } else {
                Text("–").foregroundStyle(Theme.mute)
            }
        }
        .frame(width: 66, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(a.map { "\(venue), \(s.title): ranked \(Fmt.ordinal($0.rank))" + ($0.rank >= 23 ? ", weak" : $0.rank <= 10 ? ", strong" : "") } ?? "\(venue), \(s.title): no data")
    }
}

// MARK: - Opponent health

struct HockeyHealthCard: View {
    @ObservedObject var m: DetailModel
    let h: HockeyContext

    var body: some View {
        if let hl = h.health(m.row) {
            let name = h.oppName
            let games = "\(hl.games) \(hl.games == 1 ? "game" : "games")"
            let text = hl.rest == 0
                ? "\(name) played yesterday, and have played \(games) over the last 8 days."
                : "\(name) have \(hl.rest) \(hl.rest == 1 ? "day" : "days") of rest before this one and have played \(games) over the last 8 days."
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Opponent Health").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.mute)
                    Text(text).font(.system(size: 14)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                    Image(systemName: ["battery.25", "battery.25", "battery.50", "battery.75", "battery.100"][hl.bars])
                        .font(.system(size: 40))
                        .foregroundStyle(hl.bars >= 3 ? Theme.good : hl.bars == 2 ? Theme.mid : Theme.bad)
                        .accessibilityLabel("\(hl.bars) of 4 bars")
                }
                Spacer(minLength: 8)
                HockeyLogo(code: h.opp, size: 64)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(alignment: .topTrailing) { InfoButton(ref: h.info("hkHealth", m, name: m.displayName)).padding(12) }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hockey.matchup.health")
        }
    }
}

// MARK: - Odds

struct HockeyOddsCard: View {
    @ObservedObject var m: DetailModel
    @EnvironmentObject private var prefs: Prefs
    @State private var all = false

    var body: some View {
        let prices = m.row.prices
        if !prices.isEmpty {
            let shown = all ? prices : Array(prices.prefix(3))
            VStack(alignment: .leading, spacing: 10) {
                Text("Odds").font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.trailing, 30)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .trailing) { InfoButton(ref: m.info("hkOdds")) }
                VStack(spacing: 0) {
                    HStack {
                        Text("BOOKS").frame(maxWidth: .infinity, alignment: .leading)
                        Text("LINE").frame(width: 50, alignment: .leading)
                        Text("OVER").frame(width: 62, alignment: .trailing)
                        Text("UNDER").frame(width: 62, alignment: .trailing)
                    }
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.mute)
                    .padding(.bottom, 6)
                    .accessibilityHidden(true)
                    ForEach(shown) { p in
                        Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1)
                        HStack {
                            Text(Books.name(p.book)).foregroundStyle(Theme.text).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            Text(m.row.lineText).frame(width: 50, alignment: .leading)
                            Text(p.over.map { prefs.price($0) } ?? "–").frame(width: 62, alignment: .trailing)
                            Text(p.under.map { prefs.price($0) } ?? "–").frame(width: 62, alignment: .trailing)
                        }
                        .font(.system(size: 14)).monospacedDigit().foregroundStyle(Theme.text)
                        .padding(.vertical, 9)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(Books.name(p.book)), line \(m.row.lineText), over \(p.over.map { prefs.price($0) } ?? "not offered"), under \(p.under.map { prefs.price($0) } ?? "not offered")")
                    }
                }
                if !all, prices.count > 3 {
                    Button {
                        withAnimation(.snappy(duration: 0.25)) { all = true }
                    } label: {
                        HStack(spacing: 5) {
                            Text("More Books")
                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                        }
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                        .padding(.horizontal, 14).frame(minHeight: 34)
                        .background(Theme.chip, in: Capsule())
                        .overlay(Capsule().stroke(Theme.line.opacity(0.5), lineWidth: 1))
                    }
                    .buttonStyle(PressStyle())
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("hockey.matchup.books")
                }
            }
            .card()
        }
    }
}

// MARK: - The Matchup tile

extension HockeyContext {
    /// The opponent's league rank (1 = allows the fewest, 32 = the most) in what it allows per game
    /// to skaters at this one's position, in the prop's stat. nil for a stat the table does not cover.
    func matchupRank(stat propStat: String) -> Int? {
        guard let stat = HockeyStat.of(prop: propStat), let all = club?.allowed["all"] else { return nil }
        return HockeyRank.lookup(all, group: group, stat: stat.rawValue)?.rank
    }
}

/// A small tile with a ring around the letter grade of the matchup, and "Matchup ›" under it.
/// It opens the Matchup page.
struct HockeyMatchupTile: View {
    @ObservedObject var m: DetailModel
    let h: HockeyContext
    let action: () -> Void

    private static let clubs = 32

    private var rank: Int? { h.matchupRank(stat: m.row.stat) }
    /// the rank as the side on screen sees it: a weak defense (high rank) is good for an Over, bad for an Under
    private var helpful: Int? { rank.map { m.side == .under ? Self.clubs + 1 - $0 : $0 } }
    private var grade: String { helpful.map { Grade.letter(rank: Double($0), of: Self.clubs) } ?? "–" }
    private var fill: Double { helpful.map { Double($0) / Double(Self.clubs) } ?? 0 }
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
                    Circle().trim(from: 0, to: fill)
                        .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(grade).font(.system(size: 15, weight: .bold)).foregroundStyle(grade == "–" ? Theme.mute : Theme.text)
                }
                .frame(width: 38, height: 38)
                HStack(spacing: 2) {
                    Text("Matchup")
                    Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold))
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
        .accessibilityLabel(grade == "–" ? "No matchup grade. Opens the matchup page." : "Matchup grade \(grade). Opens the matchup page.")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("hockey.matchup.tile")
    }
}
