import SwiftUI

// MARK: - Team breakdown
// A port of the web board's Team info sheet, which this app calls Team breakdown. The gold shield button on a prop's detail screen
// opens it, and it holds the same four sections in the same order: team records, projected
// lineup, injury report and team rankings.

/// The shield the web board draws on its button, in the same 24 x 28 box.
struct TeamShield: View {
    var body: some View {
        Canvas { ctx, size in
            let scale = min(size.width / 24, size.height / 28)
            ctx.scaleBy(x: scale, y: scale)
            var shield = Path()
            shield.move(to: CGPoint(x: 12, y: 1.5))
            shield.addLine(to: CGPoint(x: 21, y: 4.7))
            shield.addLine(to: CGPoint(x: 21, y: 12.3))
            shield.addCurve(to: CGPoint(x: 12, y: 25.5), control1: CGPoint(x: 21, y: 18.3), control2: CGPoint(x: 17.2, y: 23.3))
            shield.addCurve(to: CGPoint(x: 3, y: 12.3), control1: CGPoint(x: 6.8, y: 23.3), control2: CGPoint(x: 3, y: 18.3))
            shield.addLine(to: CGPoint(x: 3, y: 4.7))
            shield.closeSubpath()
            ctx.fill(shield, with: .color(Theme.star.opacity(0.16)))
            ctx.stroke(shield, with: .color(Theme.star), style: StrokeStyle(lineWidth: 1.7, lineJoin: .round))
            var bars = Path()
            for (x, top) in [(8.0, 13.0), (12.0, 9.0), (16.0, 11.0)] {
                bars.move(to: CGPoint(x: x, y: 17))
                bars.addLine(to: CGPoint(x: x, y: top))
            }
            ctx.stroke(bars, with: .color(Theme.star), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
        .frame(width: 24, height: 28)
        .accessibilityHidden(true)
    }
}

struct TeamInfoButton: View {
    /// true in the navigation bar, where the system draws the button's own background
    var plain = false
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false

    var body: some View {
        Button(action: action) {
            if plain {
                HStack(spacing: 5) {
                    TeamShield().scaleEffect(0.78).frame(width: 19, height: 22).opacity(dimmed ? 0.55 : 1)
                    Text("Team Breakdown")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.link)
                        .lineLimit(1)
                        .fixedSize()
                }
                // equal room at both ends; the bar's own capsule adds its inset around this
                .padding(.horizontal, 6)
            } else {
                HStack(spacing: 7) {
                    TeamShield().opacity(dimmed ? 0.55 : 1)
                    Text("Team Breakdown")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.gold)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(LinearGradient(colors: [Theme.star.opacity(0.2), Theme.star.opacity(0.08)], startPoint: .top, endPoint: .bottom),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.star.opacity(0.55), lineWidth: 1))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Team Breakdown: records, lineup, injuries, rankings")
        // the web board's shield blinks every few seconds to draw the eye
        .task(id: reduceMotion) {
            dimmed = false
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3.5))
                if Task.isCancelled { break }
                withAnimation(.easeInOut(duration: 0.5)) { dimmed = true }
                try? await Task.sleep(for: .seconds(0.5))
                withAnimation(.easeInOut(duration: 0.5)) { dimmed = false }
            }
        }
    }
}

/// The top of a sheet: the title in the middle and a round button on the right that closes it.
struct SheetHeader: View {
    let title: String
    var subtitle = ""
    let done: () -> Void

    var body: some View {
        ZStack {
            VStack(spacing: 1) {
                Text(title).font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.text)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.mute).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .padding(.horizontal, 56)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            HStack {
                Spacer()
                Button(action: done) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.onAccent)
                        .frame(width: 40, height: 40)
                        .accentFill(Circle())
                        .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Done")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 20)
        .padding(.bottom, 10)
    }
}

struct TeamInfoSheet: View {
    @ObservedObject var m: DetailModel
    @EnvironmentObject private var ref: RefData
    @Environment(\.dismiss) private var dismiss
    /// The cards fade in together once there is something to show, instead of popping in one by one.
    @State private var ready = false

    private var subtitle: String {
        m.teamCompare(ref.teamTable(m.row.sport)) == nil ? m.row.game : ""
    }

    private var hasContent: Bool {
        m.teamCompare(ref.teamTable(m.row.sport)) != nil || m.lineups.contains { $0 != nil } || !ref.injuries(for: m.row).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Team Breakdown", subtitle: subtitle) { dismiss() }
            ZStack {
                if !ready {
                    ProgressView()
                        .controlSize(.large)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                }
                ScrollView {
                    VStack(spacing: 12) {
                        TeamRecordsCard(m: m)
                        LineupCard(m: m)
                        InjuryCard(m: m)
                        TeamRankingsCard(m: m)
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 30)
                }
                .opacity(ready ? 1 : 0)
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task {
            // wait for the data when the sheet is opened before it has arrived, but never for long
            var waited = 0
            while !hasContent, waited < 20 {
                try? await Task.sleep(for: .milliseconds(150))
                waited += 1
            }
            withAnimation(.easeOut(duration: 0.25)) { ready = true }
        }
    }
}

// MARK: - Team records

struct TeamRecordsCard: View {
    @ObservedObject var m: DetailModel
    @EnvironmentObject private var ref: RefData

    private static let east = ["Atlantic", "Central", "Southeast"]
    private static let west = ["Northwest", "Pacific", "Southwest"]
    private static let divisions = east + west

    var body: some View {
        if let table = ref.teamTable(m.row.sport), let c = m.teamCompare(table) {
            let sport = m.row.sport
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    LogoView(url: ref.logo(team: c.pick.a, sport: sport), size: 18)
                    Text(Teams.display(c.pick.a, sport: sport)).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.text)
                    Spacer(minLength: 4)
                    Text("TEAM RECORDS").font(.system(size: 11, weight: .semibold)).tracking(0.6).foregroundStyle(Theme.mute)
                    Spacer(minLength: 4)
                    Text(Teams.display(c.pick.b, sport: sport)).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.text)
                    LogoView(url: ref.logo(team: c.pick.b, sport: sport), size: 18)
                    InfoButton(ref: m.info("records")).frame(height: 18)
                }
                .padding(.bottom, 8)

                if !table.divisionOf.isEmpty {
                    row("Overall", sum(c.a, Self.divisions), sum(c.b, Self.divisions))
                    row("Home", venue(c.a, "home"), venue(c.b, "home"))
                    row("Away", venue(c.a, "away"), venue(c.b, "away"))
                    row("Conference", sum(c.a, conference(c.pick.a, table)), sum(c.b, conference(c.pick.b, table)))
                    row("Division", sum(c.a, own(c.pick.a, table)), sum(c.b, own(c.pick.b, table)))
                    ForEach(Self.divisions, id: \.self) { d in
                        row(d, sum(c.a, [d]), sum(c.b, [d]))
                    }
                }

                Text("Record by Period (W-L-T)")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.mute)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                ForEach(c.a.periods["1Q"] != nil ? ["1Q", "2Q", "1H", "3Q", "4Q", "2H"] : ["1H", "2H"], id: \.self) { k in
                    row(k, period(c.a, k), period(c.b, k))
                }
            }
            .card()
        }
    }

    private func row(_ label: String, _ a: String, _ b: String) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1)
            HStack(spacing: 4) {
                Text(a).font(.system(size: 14, weight: .bold)).monospacedDigit().foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(label).font(.system(size: 14)).foregroundStyle(Theme.mute).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                Text(b).font(.system(size: 14, weight: .bold)).monospacedDigit().foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.vertical, 9)
            .padding(.horizontal, 4)
        }
        .accessibilityElement(children: .combine)
    }

    /// Won-lost against the listed divisions, or a dash when the team has played none of them.
    private func sum(_ team: TeamStats, _ divisions: [String]) -> String {
        let played = divisions.compactMap { team.byDivision[$0] }.filter { $0.count >= 2 }
        guard !played.isEmpty else { return "–" }
        return "\(played.reduce(0) { $0 + $1[0] })-\(played.reduce(0) { $0 + $1[1] })"
    }

    private func venue(_ team: TeamStats, _ key: String) -> String {
        guard let r = team.byVenue[key], r.count >= 2 else { return "–" }
        return "\(r[0])-\(r[1])"
    }

    private func period(_ team: TeamStats, _ key: String) -> String {
        guard let r = team.periods[key], !r.isEmpty else { return "–" }
        return r.map(String.init).joined(separator: "-")
    }

    /// The divisions of the team's own conference, or all six when its division is not known.
    private func conference(_ team: String, _ table: TeamTable) -> [String] {
        guard let d = table.divisionOf[team] else { return Self.divisions }
        return Self.east.contains(d) ? Self.east : Self.west
    }

    private func own(_ team: String, _ table: TeamTable) -> [String] {
        table.divisionOf[team].map { [$0] } ?? []
    }
}

// MARK: - Team rankings

struct TeamRankingsCard: View {
    @ObservedObject var m: DetailModel
    @EnvironmentObject private var ref: RefData

    /// The web board's rows, in its order.
    private static let rows: [(key: String, label: String)] = [
        ("efg", "Effective Field Goal %"), ("tov", "Turnover %"), ("orb", "Offensive Rebound %"), ("ftr", "Free Throw Rate"),
        ("pts", "Points"), ("fg", "Field Goal %"), ("fg2", "2-Point %"), ("fg3", "3-Point %"), ("ft", "Free Throw %"),
        ("reb", "Rebounds"), ("blk", "Blocks"), ("stl", "Steals"), ("ato", "Assist-to-Turnover Ratio"), ("pace", "Pace Factor"),
        ("paint", "Points in the Paint"), ("fb", "Fast-Break Points"), ("sc", "Second-Chance Points"), ("ts", "True Shooting %"),
    ]

    var body: some View {
        if let table = ref.teamTable(m.row.sport), let c = m.teamCompare(table) {
            let sport = m.row.sport
            let names = table.teams.keys.sorted()
            // a number no team has anything for (second-chance points, some seasons) is left out
            let shown = Self.rows.filter { row in table.teams.values.contains { ($0.offense[row.key] ?? 0) > 0 } }

            VStack(spacing: 10) {
                CardTitle(text: "Team Rankings (\(Fmt.seasonLabel(sport)))", info: m.info("rankings"))
                // the two teams: tap a name to compare a different one
                HStack(alignment: .center, spacing: 8) {
                    teamMenu(c.pick.a, names: names, sport: sport, trailing: false) { name in update { $0.a = name } }
                    Spacer(minLength: 0)
                    teamMenu(c.pick.b, names: names, sport: sport, trailing: true) { name in update { $0.b = name } }
                }
                // what each side shows, with a button between them that swaps the two
                HStack(alignment: .center, spacing: 8) {
                    sideMenu(c.pick.sideA) { side in update { $0.sideA = side } }
                    Button {
                        withAnimation(.snappy(duration: 0.24)) { update { p in (p.sideA, p.sideB) = (p.sideB, p.sideA) } }
                    } label: {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Theme.text)
                            .frame(width: 44, height: 36)
                            .background(Theme.chip, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.line.opacity(0.5), lineWidth: 1))
                    }
                    .buttonStyle(PressStyle())
                    .sensoryFeedback(.impact(weight: .light), trigger: c.pick.sideA)
                    .accessibilityLabel("Swap sides")
                    sideMenu(c.pick.sideB) { side in update { $0.sideB = side } }
                }

                VStack(spacing: 0) {
                    HStack(spacing: 4) {
                        HStack { Text("Avg."); Spacer(minLength: 0); Text("Rank") }.frame(maxWidth: .infinity)
                        Text("Type").frame(width: 92)
                        HStack { Text("Rank"); Spacer(minLength: 0); Text("Avg.") }.frame(maxWidth: .infinity)
                    }
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.mute)
                    .padding(.bottom, 5)
                    .accessibilityHidden(true)
                    ForEach(shown, id: \.key) { row in
                        Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1)
                        HStack(alignment: .center, spacing: 4) {
                            cell(c.a, c.pick.sideA, row.key, count: names.count, mirrored: false)
                            // the percent sign stays with the word before it when a label wraps
                            Text(row.label.replacingOccurrences(of: " %", with: "\u{00A0}%"))
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.mute)
                                .multilineTextAlignment(.center)
                                .frame(width: 92)
                            cell(c.b, c.pick.sideB, row.key, count: names.count, mirrored: true)
                        }
                        .padding(.vertical, 6)
                        .accessibilityElement(children: .combine)
                    }
                }

                Text("\(table.games) \(table.games == 1 ? "game" : "games"). Rank 1 = best in the league (green = top 10, red = bottom 10). Defense shows what opponents did against that team.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.mute)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .card()
        }
    }

    /// Changes the comparison, starting from what is on screen now.
    private func update(_ change: (inout TeamPick) -> Void) {
        guard var pick = m.teamCompare(ref.teamTable(m.row.sport))?.pick else { return }
        change(&pick)
        m.teamPick = pick
    }

    /// A team's logo and name. A tap lists every team, to compare a different one.
    private func teamMenu(_ current: String, names: [String], sport: String, trailing: Bool, pick: @escaping (String) -> Void) -> some View {
        Menu {
            ForEach(names.sorted { Teams.nickname($0, sport: sport) < Teams.nickname($1, sport: sport) }, id: \.self) { name in
                Button {
                    pick(name)
                } label: {
                    if name == current {
                        Label(Teams.nickname(name, sport: sport), systemImage: "checkmark")
                    } else {
                        Text(Teams.nickname(name, sport: sport))
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                if !trailing { LogoView(url: ref.logo(team: Teams.display(current, sport: sport), sport: sport), size: 22) }
                Text(Teams.nickname(current, sport: sport)).font(.system(size: 15, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.mute)
                if trailing { LogoView(url: ref.logo(team: Teams.display(current, sport: sport), sport: sport), size: 22) }
            }
            .foregroundStyle(Theme.text)
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Team: \(Teams.nickname(current, sport: sport)). Choose another team.")
    }

    /// "Offense Rank" or "Defense Rank", as a pill that opens the choice.
    private func sideMenu(_ current: TeamSide, pick: @escaping (TeamSide) -> Void) -> some View {
        Menu {
            ForEach(TeamSide.allCases) { side in
                Button {
                    pick(side)
                } label: {
                    if side == current {
                        Label("\(side.label) Rank", systemImage: "checkmark")
                    } else {
                        Text("\(side.label) Rank")
                    }
                }
            }
        } label: {
            MenuPill(title: "\(current.label) Rank")
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel("\(current.label) Rank. Choose offense or defense.")
    }

    /// One team's number for a row, its league rank, and a bar that is longer the better the rank.
    /// The right-hand team is mirrored, so both bars grow out from the label in the middle.
    private func cell(_ team: TeamStats, _ side: TeamSide, _ key: String, count: Int, mirrored: Bool) -> some View {
        let values = side == .offense ? team.offense : team.defense
        let ranks = side == .offense ? team.offenseRank : team.defenseRank
        let value = key == "pace" ? (team.pace ?? values[key]) : values[key]
        let rank = ranks[key]
        let tone = rank.map { $0 <= 10 ? Theme.good : $0 >= 21 ? Theme.bad : Theme.mute } ?? Theme.mute
        let fill = rank.map { CGFloat(max(count + 1 - $0, 0)) / CGFloat(max(count, 1)) } ?? 0

        return VStack(spacing: 3) {
            HStack(spacing: 6) {
                if mirrored {
                    Text(rank.map { Fmt.ordinal($0) } ?? "–").foregroundStyle(tone)
                    Spacer(minLength: 0)
                    Text(Fmt.num(value)).fontWeight(.bold).foregroundStyle(Theme.text)
                } else {
                    Text(Fmt.num(value)).fontWeight(.bold).foregroundStyle(Theme.text)
                    Spacer(minLength: 0)
                    Text(rank.map { Fmt.ordinal($0) } ?? "–").foregroundStyle(tone)
                }
            }
            .font(.system(size: 12))
            .monospacedDigit()
            GeometryReader { geo in
                ZStack(alignment: mirrored ? .leading : .trailing) {
                    Capsule().fill(Theme.fill)
                    Capsule().fill(tone).frame(width: geo.size.width * fill)
                }
            }
            .frame(height: 6)
        }
        .frame(maxWidth: .infinity)
    }
}
