import SwiftUI

// MARK: - College basketball cards
// What the player card adds for NCAAB: the Matchup tile, the Pos Rank under the numbers and the
// "Filter By" chips. The Matchup page is in CollegeMatchup.swift, the Team page in CollegeTeam.swift.
// The rules behind all of it are in CollegeModels.swift.

// MARK: Information cards

extension DetailModel {
    /// The words an information card fills in on a college card: the opponent, the player's team and his position.
    func collegeInfo(_ key: String) -> InfoRef {
        var ctx = infoContext
        if let c = college {
            if !c.oppShort.isEmpty { ctx.opp = c.oppShort }
            if !c.ownShort.isEmpty { ctx.team = c.ownShort }
            ctx.group = c.group
        }
        return InfoRef(key: key, ctx: ctx)
    }
}

/// The words for an information card of a Team page: the page's own team is both `{opp}` and `{team}`.
func collegeTeamInfo(_ key: String, _ team: CollegeTeam) -> InfoRef {
    InfoRef(key: key, ctx: InfoContext(opp: team.short, team: team.short, group: "all players"))
}

// MARK: Logos, colors, banners

/// A college team's logo from its ESPN id. Nothing is drawn when it has none.
struct CollegeLogo: View {
    let id: String
    var size: CGFloat = 18

    var body: some View {
        LogoView(url: id.isEmpty ? nil : URL(string: "https://a.espncdn.com/i/teamlogos/ncaa/500/\(id).png"), size: size)
    }
}

/// A logo on a round chip.
struct CollegeLogoDisc: View {
    let id: String
    var size: CGFloat = 52

    var body: some View {
        ZStack {
            Circle().fill(Theme.chip)
            CollegeLogo(id: id, size: size * 0.72)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A team's color as the banner uses it, and the text color that reads on it: white or near-black,
/// whichever has the better contrast, so a pale school color and a dark one both stay readable.
struct CollegeColor {
    let rgb: (r: Double, g: Double, b: Double)?

    init(_ hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).lowercased()
        guard h.count == 6, let v = UInt32(h, radix: 16) else { rgb = nil; return }
        rgb = (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }

    private var luminance: Double {
        guard let c = rgb else { return 0 }
        func lin(_ x: Double) -> Double { x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    var background: Color {
        guard let c = rgb else { return Theme.chip }
        return Color(red: c.r, green: c.g, blue: c.b)
    }

    /// true when dark text reads better than white on this color
    var darkText: Bool { rgb != nil && (luminance + 0.05) / 0.05 > 1.05 / (luminance + 0.05) }

    var text: Color { rgb == nil ? Theme.text : darkText ? Color(red: 0.07, green: 0.07, blue: 0.08) : .white }
}

/// The team banner of the Matchup page and the Team page: name, conference and record in the team's color.
/// With an action it is a button.
struct CollegeBanner: View {
    let name: String
    let conference: String
    let record: String?
    let color: String
    let logoID: String
    var action: (() -> Void)?

    var body: some View {
        let c = CollegeColor(color)
        let content = HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 6) {
                Text(name).font(.system(size: 26, weight: .bold)).foregroundStyle(c.text)
                    .fixedSize(horizontal: false, vertical: true)
                if !conference.isEmpty || record != nil {
                    VStack(alignment: .leading, spacing: 1) {
                        if !conference.isEmpty { Text(conference) }
                        if let record { Text(record) }
                    }
                    .font(.system(size: 13)).foregroundStyle(c.text.opacity(0.85))
                }
            }
            Spacer(minLength: 8)
            // on a round chip, so a logo in the team's own color never vanishes into the banner
            if !logoID.isEmpty { CollegeLogoDisc(id: logoID, size: 72) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(c.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.line.opacity(0.5), lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([name, conference, record].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
        if let action {
            Button(action: action) { content }
                .buttonStyle(PressStyle())
                .accessibilityLabel([name, conference, record].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
                .accessibilityHint("Opens the team page.")
        } else {
            content
        }
    }
}

// MARK: Rank colors

extension College.Third {
    /// green in the soft third (a defense that allows a lot), red in the tough third, plain otherwise
    var color: Color { self == .soft ? Theme.good : self == .tough ? Theme.bad : Theme.mute }
    /// +1 soft, -1 tough, 0 middle
    var tone: Int { self == .soft ? 1 : self == .tough ? -1 : 0 }
    var spoken: String { self == .soft ? "soft third, allows a lot" : self == .tough ? "tough third, allows little" : "middle third" }
}

// MARK: - The Matchup tile

/// A small tile with a ring around the letter grade of the matchup, and "Matchup ›" under it. It opens the
/// Matchup page. Drawn like the hockey tile.
struct CollegeMatchupTile: View {
    @ObservedObject var m: DetailModel
    let c: CollegeContext
    let action: () -> Void

    private var grade: (letter: String, favorable: Int)? { c.tileGrade(prop: m.row.stat, over: m.side == .over) }

    private func color(_ letter: String) -> Color {
        switch letter.first {
        case "A", "B": return Theme.good
        case "C": return Theme.mid
        default: return Theme.bad
        }
    }

    var body: some View {
        if let g = grade {
            Button(action: action) {
                VStack(spacing: 5) {
                    ZStack {
                        Circle().stroke(Theme.mute.opacity(0.25), lineWidth: 4)
                        Circle().trim(from: 0, to: min(1, Double(g.favorable) / Double(max(c.n, 1))))
                            .stroke(color(g.letter), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text(g.letter).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text)
                    }
                    .frame(width: 38, height: 38)
                    HStack(spacing: 2) {
                        Text("Matchup")
                        Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold))
                    }
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.mute)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 8)
                .background(Theme.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.line.opacity(0.5), lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(PressStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Matchup grade \(g.letter). Opens the matchup page.")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("college.matchup.tile")
        }
    }
}

/// "272nd Pos Rank", under the average and median.
struct CollegePosRank: View {
    let rank: Int
    let total: Int
    let pos: String

    var body: some View {
        HStack(spacing: 5) {
            Text(Fmt.ordinal(rank)).fontWeight(.bold).foregroundStyle(Theme.text)
            Text("Pos Rank").foregroundStyle(Theme.mute)
        }
        .font(.system(size: 14))
        .monospacedDigit()
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Fmt.ordinal(rank)) of \(College.thousands(total)) \(College.group(pos))")
    }
}

// MARK: - Filter By

/// One chip of the "Filter By" row.
struct CollegeChip: Identifiable {
    let id: String
    let label: String
    /// the rank or average after the label
    var value: String?
    /// +1 / -1 colors the value like a rank mark
    var tone: Int = 0
    let spoken: String
    let on: Bool
}

extension DetailModel {
    /// The chips this card has, in order, each only when it has something to show.
    var collegeChips: [CollegeChip] {
        guard collegeAdapter, canFilter, let c = college, let own = c.own, let pl = c.player else { return [] }
        var out: [CollegeChip] = []
        let mine = own.entries(of: pl)
        for mate in c.missingMates {
            let e = own.entries(of: mate)
            let gamesWithout = mine.indices.filter { mine[$0].played && !e[$0].played }.count
            guard gamesWithout >= 1 else { continue }
            out.append(CollegeChip(id: "wo:" + mate.name, label: "w/o \(Fmt.lastName(mate.name))",
                                   spoken: "Without \(mate.name)", on: without == mate.name))
        }
        if let v = c.venue {
            out.append(CollegeChip(id: "venue", label: v, spoken: "\(v) games", on: homeAway == v))
        }
        if let key = College.statKey(prop: row.stat), let si = c.index.statIndex(key) {
            if let r = c.todayRank(si, positional: true) {
                let t = College.third(rank: r, of: c.n)
                out.append(CollegeChip(id: "dvp", label: "DvP", value: Fmt.ordinal(r), tone: t.tone,
                                       spoken: "Defense against \(c.group), \(Fmt.ordinal(r)), \(t.spoken)", on: dvpTier == t.code))
            }
            if let r = c.todayRank(si, positional: false) {
                let t = College.third(rank: r, of: c.n)
                out.append(CollegeChip(id: "drank", label: "DRank", value: Fmt.ordinal(r), tone: t.tone,
                                       spoken: "Defense rank overall, \(Fmt.ordinal(r)), \(t.spoken)", on: drank))
            }
        }
        if let text = c.minutesText {
            out.append(CollegeChip(id: "min", label: "Minutes", value: text, spoken: "At least \(text) minutes", on: minMinutes == text))
        }
        if let a = c.attempts(prop: row.stat) {
            let what = a.label == "FGA" ? "field goal attempts" : "three-point attempts"
            out.append(CollegeChip(id: "att", label: a.label, value: a.value, spoken: "At least \(a.value) \(what)", on: attempts))
        }
        return out
    }

    func toggleCollegeChip(_ id: String) {
        guard let c = college else { return }
        withAnimation(.snappy(duration: 0.2)) {
            if id.hasPrefix("wo:") {
                let name = String(id.dropFirst(3))
                without = without == name ? "" : name
            } else if id == "venue", let v = c.venue {
                homeAway = homeAway == v ? "" : v
            } else if id == "dvp", let key = College.statKey(prop: row.stat), let si = c.index.statIndex(key),
                      let r = c.todayRank(si, positional: true) {
                let code = College.third(rank: r, of: c.n).code
                dvpTier = dvpTier == code ? "" : code
            } else if id == "drank" {
                drank.toggle()
            } else if id == "min", let t = c.minutesText {
                minMinutes = minMinutes == t ? "" : t
            } else if id == "att" {
                attempts.toggle()
            }
        }
    }
}

/// Lays its children out left to right and wraps them onto the next line.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, width: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth { y += row + spacing; x = 0; row = 0 }
            x += size.width + spacing
            row = max(row, size.height)
            width = max(width, x - spacing)
        }
        return CGSize(width: width, height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { y += row + spacing; x = bounds.minX; row = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            row = max(row, size.height)
        }
    }
}

struct CollegeChipView: View {
    let chip: CollegeChip
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(chip.label)
                if let v = chip.value {
                    Text(v).foregroundStyle(chip.on ? Theme.onAccent : chip.tone > 0 ? Theme.good : chip.tone < 0 ? Theme.bad : Theme.text)
                        .fontWeight(.bold)
                }
            }
            .font(.system(size: 13, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .foregroundStyle(chip.on ? Theme.onAccent : Theme.text)
            .background(chip.on ? Theme.accent : Theme.panel, in: Capsule())
            .overlay(Capsule().stroke(Theme.line.opacity(chip.on ? 0 : 0.7), lineWidth: 1))
            .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(chip.spoken)
        .accessibilityValue(chip.on ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(chip.on ? .isSelected : [])
        .accessibilityIdentifier("college.chip." + chip.id)
    }
}

/// The chips: the first four, then "More"; "More" shows the rest and turns into "Less".
struct CollegeChipFlow: View {
    @ObservedObject var m: DetailModel
    /// every chip at once (the Game Filters sheet)
    var all = false
    @State private var more = false

    var body: some View {
        let chips = m.collegeChips
        let shown = all || more ? chips : Array(chips.prefix(4))
        FlowLayout(spacing: 8) {
            ForEach(shown) { chip in
                CollegeChipView(chip: chip) { m.toggleCollegeChip(chip.id) }
            }
            if !all, chips.count > 4 {
                Button {
                    withAnimation(.snappy(duration: 0.2)) { more.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text(more ? "Less" : "More")
                        Image(systemName: more ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .bold))
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.mute)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 34)
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("college.chip.more")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The "Filter By" card, under the numbers and the chart it filters.
struct CollegeFilterCard: View {
    @ObservedObject var m: DetailModel

    var body: some View {
        if !m.collegeChips.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "Filter By", info: m.collegeInfo("cbFilter"))
                CollegeChipFlow(m: m)
            }
            .card()
        }
    }
}
