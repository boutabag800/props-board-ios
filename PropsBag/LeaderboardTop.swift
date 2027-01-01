import SwiftUI

// MARK: - The top of a person's card (round 13)
// A row of three totals, then Top Wins, Top Winning Players, Most Picked Players, Top Winning Leagues and
// Most Picked Teams. All of it comes from the profile's `top` (props-board-site/tests/leaderboard_contract.md,
// section 8); a server without `top` leaves the card as it was.

// MARK: Totals

/// Wins, Total Won and Top Win: icon at the top left, the number, its label under it.
struct LBTotalsRow: View {
    let profile: LBProfile
    let top: LBTop

    var body: some View {
        let wins = profile.all.w
        let won = top.won
        let best = wins > 0 ? profile.all.best : nil
        HStack(spacing: 8) {
            tile(icon: "checkmark", tint: Theme.accent, value: "\(wins)", color: Theme.text, label: "Wins",
                 spoken: "Wins, \(wins)")
            tile(icon: "plus.circle", tint: Theme.good, value: LB.units(won), color: won > 0 ? Theme.good : Theme.text, label: "Total Won",
                 spoken: "Total Won, \(spokenUnits(won))")
            tile(icon: "star.fill", tint: Theme.gold, value: best.map { LB.units($0) } ?? "–", color: best != nil ? Theme.good : Theme.mute, label: "Top Win",
                 spoken: best.map { "Top Win, \(spokenUnits($0))" } ?? "Top Win, none yet")
        }
    }

    private func tile(icon: String, tint: Color, value: String, color: Color, label: String, spoken: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(tint)
                .frame(height: 18)
            Text(value)
                .font(.system(size: 21, weight: .bold)).monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.mute)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

}

/// "plus 4 units", "minus 2 units", "0 units": units said aloud.
private func spokenUnits(_ v: Double) -> String {
    let r = (v * 100).rounded() / 100
    if r == 0 { return "0 units" }
    return "\(r > 0 ? "plus" : "minus") \(LB.unitCount(abs(r)))"
}

// MARK: The five cards

struct LBTopSections: View {
    let top: LBTop
    @EnvironmentObject private var ref: RefData
    @State private var open: Set<UUID> = []

    var body: some View {
        VStack(spacing: 12) {
            topWins
            topPlayers
            mostPickedPlayers
            topLeagues
            mostPickedTeams
        }
        .task {
            await ref.ensureLogos()
            if top.teams.contains(where: { Soccer.isSport($0.sport) }) { await ref.ensureSoccer() }
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(Theme.mute)
    }

    private func headingRow(_ left: String, _ right: String) -> some View {
        HStack {
            Text(left)
            Spacer(minLength: 6)
            Text(right)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(Theme.mute)
        .accessibilityHidden(true)
    }

    // MARK: Top Wins

    private var topWins: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: "Top Wins")
            if top.wins.isEmpty {
                empty("No wins yet.")
            } else {
                ForEach(Array(top.wins.enumerated()), id: \.element.id) { i, e in
                    if i > 0 { Rectangle().fill(Theme.fill).frame(height: 1) }
                    winRow(e)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func winRow(_ e: LBEntry) -> some View {
        let isOpen = open.contains(e.id)
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                if isOpen { open.remove(e.id) } else { open.insert(e.id) }
            }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2, style: .continuous).fill(Theme.good).frame(width: 4)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(winTitle(e)).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                                    .lineLimit(2)
                                Text(LB.units(e.units)).font(.system(size: 14, weight: .bold)).monospacedDigit().foregroundStyle(Theme.good)
                                    .fixedSize()
                            }
                            winDetail(e)
                        }
                        Spacer(minLength: 4)
                        badges(e)
                    }
                    if isOpen {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(e.legs.enumerated()), id: \.offset) { _, leg in
                                HStack(alignment: .firstTextBaseline, spacing: 4) {
                                    Text(legMark(leg.result)).font(.system(size: 11))
                                    Text(leg.text).font(.system(size: 12)).foregroundStyle(Theme.mute).lineLimit(2)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.opacity)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenWin(e))
        .accessibilityValue(isOpen ? "Open" : "Closed")
        .accessibilityHint(isOpen ? "Hides the picks" : "Shows the picks")
        .accessibilityAddTraits(.isButton)
    }

    private func winTitle(_ e: LBEntry) -> String {
        e.kind == "slip" ? "\(e.legs.count)-Pick Slip Win" : "Pick Win"
    }

    /// "FD +120" with its TYPED tag, or "Paid 5x"; then the lock.
    private func winDetail(_ e: LBEntry) -> some View {
        HStack(spacing: 4) {
            if e.kind == "slip" {
                if let paid = e.paid { Text("Paid \(Fmt.num(paid))x").monospacedDigit() }
            } else if let price = e.price {
                Text(price).monospacedDigit()
                if e.typed { TagText(text: "TYPED") }
            }
            if let lock = lockName(e.lk) {
                Text(((e.kind == "slip" && e.paid != nil) || (e.kind != "slip" && e.price != nil) ? "· " : "") + "🔒 \(lock)")
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Theme.mute)
        .lineLimit(2)
    }

    private func badges(_ e: LBEntry) -> some View {
        let size: CGFloat = e.legs.count > 3 ? 28 : 32
        let overlap: CGFloat = e.legs.count > 1 ? -(size * (e.legs.count > 3 ? 0.25 : 0.35)) : 0
        return HStack(spacing: overlap) {
            ForEach(Array(e.legs.enumerated()), id: \.offset) { i, leg in
                ZStack(alignment: .bottomTrailing) {
                    PlayerBadge(name: leg.player, size: size)
                    if let mark = badgeMark(leg.result) {
                        Image(systemName: mark.name)
                            .font(.system(size: 7, weight: .heavy))
                            .foregroundStyle(.white)
                            .frame(width: 13, height: 13)
                            .background(mark.color, in: Circle())
                            .overlay(Circle().stroke(Theme.panel, lineWidth: 1.5))
                            .offset(x: 3, y: 3)
                    }
                }
                .zIndex(Double(e.legs.count - i))
            }
        }
        .padding(.trailing, 3)
        .accessibilityHidden(true)
    }

    private func badgeMark(_ result: String) -> (name: String, color: Color)? {
        switch result {
        case "hit": return ("checkmark", Theme.good)
        case "push", "dnp": return ("minus", Theme.mute)
        default: return nil
        }
    }

    private func legMark(_ result: String) -> String {
        switch result {
        case "hit": return "✅"
        case "miss": return "❌"
        case "push", "dnp": return "➖"
        default: return "⏳"
        }
    }

    private func lockName(_ lk: String?) -> String? { lk == "d" ? "Lock Of The Day" : lk == "w" ? "Lock Of The Week" : nil }

    /// "4-Pick Slip Win, plus 4 units, paid 5x, Lock Of The Day: Yuri Colfax, Over 11.5 Rebounds+Assists, hit; …"
    private func spokenWin(_ e: LBEntry) -> String {
        var parts = [winTitle(e)]
        if let u = e.units { parts.append(spokenUnits(u)) }
        if e.kind == "slip" {
            if let paid = e.paid { parts.append("paid \(Fmt.num(paid))x") }
        } else if let price = e.price {
            parts.append(price + (e.typed ? ", typed" : ""))
        }
        if let lock = lockName(e.lk) { parts.append(lock) }
        let legs = e.legs.map { leg -> String in
            let word = leg.result == "hit" ? "hit" : (leg.result == "push" ? "pushed" : leg.result == "dnp" ? "did not play" : leg.result)
            return "\(Fmt.playerName(leg.player)), \(LB.legText(side: leg.side, line: leg.line, stat: leg.stat)), \(word)"
        }
        return parts.joined(separator: ", ") + ": " + legs.joined(separator: "; ")
    }

    // MARK: Top Winning Players

    private var topPlayers: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: "Top Winning Players")
            if top.players.isEmpty {
                empty("No wins yet.")
            } else {
                headingRow("Player", "Wins")
                ForEach(Array(top.players.enumerated()), id: \.element.id) { i, o in
                    if i > 0 { Rectangle().fill(Theme.fill).frame(height: 1) }
                    HStack(spacing: 10) {
                        PlayerBadge(name: o.player, size: 34)
                        HStack(spacing: 6) {
                            Text(Fmt.playerName(o.player))
                                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                                .lineLimit(2).minimumScaleFactor(0.8)
                            TagText(text: Teams.sportName(o.sport))
                        }
                        Spacer(minLength: 6)
                        Text("\(o.count)").font(.system(size: 16, weight: .bold)).monospacedDigit().foregroundStyle(Theme.text)
                    }
                    .frame(minHeight: 40)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(Fmt.playerName(o.player)), \(Teams.sportName(o.sport)), \(LB.plural(o.count, "win", "wins"))")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // MARK: Most Picked Players

    private var mostPickedPlayers: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: "Most Picked Players")
            if top.picked.isEmpty {
                empty("No picks yet.")
            } else {
                tileRow(top.picked.map { o in
                    Tile(id: o.id, name: Fmt.playerName(o.player), sub: Teams.sportName(o.sport),
                         spoken: "\(Fmt.playerName(o.player)), \(Teams.sportName(o.sport))",
                         badge: AnyView(PlayerBadge(name: o.player, size: 44)))
                })
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // MARK: Top Winning Leagues

    private var topLeagues: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: "Top Winning Leagues")
            if top.leagues.isEmpty {
                empty("No wins yet.")
            } else {
                headingRow("League", "Wins")
                ForEach(Array(top.leagues.enumerated()), id: \.element.id) { i, o in
                    if i > 0 { Rectangle().fill(Theme.fill).frame(height: 1) }
                    HStack(spacing: 10) {
                        LogoView(url: Teams.leagueLogo(o.sport), size: 22).frame(width: 22, height: 22)
                            .padding(3)
                            // a light tile behind the logo: some league marks are dark and vanish on the dark theme's card
                            .background(Color(UIColor(hex: Theme.Peach.cream)), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        Text(Teams.sportName(o.sport))
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 6)
                        Text("\(o.wins)").font(.system(size: 16, weight: .bold)).monospacedDigit().foregroundStyle(Theme.text)
                    }
                    .frame(minHeight: 40)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(Teams.sportName(o.sport)), \(LB.plural(o.wins, "win", "wins"))")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // MARK: Most Picked Teams

    private var mostPickedTeams: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: "Most Picked Teams")
            if top.teams.isEmpty {
                empty("No picks yet.")
            } else {
                tileRow(top.teams.map { t in
                    let name = teamName(t)
                    return Tile(id: t.id, name: name, sub: Teams.sportName(t.sport),
                                spoken: "\(name), \(Teams.sportName(t.sport))",
                                badge: AnyView(LBTeamLogo(url: ref.logo(team: t.team, sport: t.sport), code: t.team, size: 44)))
                })
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    /// The nickname where the app knows the team (NBA, soccer clubs), else the text as sent.
    private func teamName(_ t: LBTopTeam) -> String {
        if Soccer.isSport(t.sport), let club = ref.soccerIndex?.club(sport: t.sport, team: t.team), !club.name.isEmpty { return club.name }
        return Teams.nickname(t.team, sport: t.sport)
    }

    // MARK: Equal tiles, three across

    private struct Tile: Identifiable {
        let id: String
        let name: String
        let sub: String
        let spoken: String
        let badge: AnyView
    }

    private func tileRow(_ tiles: [Tile]) -> some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(0..<3, id: \.self) { i in
                if i < tiles.count {
                    let t = tiles[i]
                    VStack(spacing: 6) {
                        t.badge
                        Text(t.name)
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                            .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
                        Text(t.sub).font(.system(size: 11)).foregroundStyle(Theme.mute).lineLimit(1)
                    }
                    .padding(.vertical, 10).padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(t.spoken)
                } else {
                    Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A team's logo; the team's letters in a quiet disc when the board has no logo for it or it will not load.
struct LBTeamLogo: View {
    let url: URL?
    let code: String
    var size: CGFloat = 44
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else if url == nil || failed {
                Text(String(code.filter { $0.isLetter || $0.isNumber }.prefix(3)).uppercased())
                    .font(.system(size: size * 0.28, weight: .bold))
                    .foregroundStyle(Theme.mute)
                    .minimumScaleFactor(0.6).lineLimit(1)
                    .frame(width: size, height: size)
                    .background(Theme.fill, in: Circle())
            } else {
                Color.clear
            }
        }
        .frame(width: size, height: size)
        .task(id: url) {
            image = nil
            failed = false
            guard let url else { return }
            if let hit = LogoCache.shared.cached(url) { image = hit; return }
            if let loaded = await LogoCache.shared.load(url) { image = loaded } else { failed = true }
        }
        .accessibilityHidden(true)
    }
}
