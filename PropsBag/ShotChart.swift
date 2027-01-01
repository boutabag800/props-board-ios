import SwiftUI

// MARK: - Shot chart (NBA)
// A port of the web board's chart: five zones drawn on a half court, each coloured by how the
// opponent defends it, with the player's percentage and share of shots written on top. The
// buttons above it switch between the board's two sources, NBA.com and ESPN.

/// The web board's court, in its own 300 x 262 drawing space.
private enum Court {
    static let size = CGSize(width: 300, height: 262)
    /// the theme's own floor: the web board's dark court in the slate set, tan in the peach one
    static let floor = Theme.courtFloor
    static let hoop = Color(red: 1, green: 0xB3 / 255, blue: 0x5C / 255)

    /// The three-point arc runs from (18, 177) to (282, 177) with radius 142.
    private static let arcCentre = CGPoint(x: 150, y: 177 + (142.0 * 142.0 - 132.0 * 132.0).squareRoot())
    private static func addArc(to p: inout Path) {
        p.addArc(center: arcCentre, radius: 142,
                 startAngle: Angle(radians: atan2(177 - arcCentre.y, 18 - 150)),
                 endAngle: Angle(radians: atan2(177 - arcCentre.y, 282 - 150)),
                 clockwise: false)
    }

    static let aboveBreak = Path(roundedRect: CGRect(x: 2, y: 2, width: 296, height: 258), cornerRadius: 6)
    static let corners: Path = {
        var p = Path()
        p.addRect(CGRect(x: 2, y: 177, width: 16, height: 83))
        p.addRect(CGRect(x: 282, y: 177, width: 16, height: 83))
        return p
    }()
    static let midRange: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 18, y: 260))
        p.addLine(to: CGPoint(x: 18, y: 177))
        addArc(to: &p)
        p.addLine(to: CGPoint(x: 282, y: 260))
        p.closeSubpath()
        return p
    }()
    static let paint = Path(CGRect(x: 102, y: 146, width: 96, height: 114))
    static let rim: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 126, y: 260))
        p.addArc(center: CGPoint(x: 150, y: 260), radius: 24, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        p.closeSubpath()
        return p
    }()
    static let lines: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 18, y: 260))
        p.addLine(to: CGPoint(x: 18, y: 177))
        addArc(to: &p)
        p.addLine(to: CGPoint(x: 282, y: 260))
        p.move(to: CGPoint(x: 102, y: 260))
        p.addLine(to: CGPoint(x: 102, y: 146))
        p.addLine(to: CGPoint(x: 198, y: 146))
        p.addLine(to: CGPoint(x: 198, y: 260))
        return p
    }()
    static let basket = Path(ellipseIn: CGRect(x: 145, y: 233, width: 10, height: 10))

    /// Zone order used by the API: rim, paint, mid-range, corner 3, above-the-break 3.
    /// The zones overlap, so they are painted back to front.
    static let paintOrder: [(zone: Int, path: Path)] = [(4, aboveBreak), (3, corners), (2, midRange), (1, paint), (0, rim)]
}

/// What the chart knows about one zone.
private struct ZoneInfo {
    /// made / attempted, nil when he has not shot from there
    let pct: Double?
    /// this zone's part of all his shots, 0...1
    let share: Double
    /// where the opponent ranks in the percentage it allows there: 1 allows the highest
    let rank: Int?

    var pctText: String { pct.map { "\(Int(($0 * 100).rounded()))%" } ?? "–" }
    var shareText: String { "\(Int((share * 100).rounded()))% of shots" }

    static func all(_ player: PlayerZones, _ defense: TeamZones?) -> [ZoneInfo] {
        let total = max(player.zones.reduce(0) { $0 + $1[1] }, 1)
        return (0..<5).map { i in
            let made = player.zones[i][0], attempted = player.zones[i][1]
            return ZoneInfo(pct: attempted > 0 ? made / attempted : nil, share: attempted / total,
                            rank: defense.map { Int($0.zones[i][3]) })
        }
    }
}

/// The web board's three defence colours: green where the opponent allows a top-10 percentage,
/// red where it allows a bottom-10 one, and the theme's neutral in between (grey in the slate set, the soft
/// brown in the peach one, which has no grey).
private enum DefenseTone {
    static let weak = Color(red: 0x3F / 255, green: 0xAE / 255, blue: 0x7A / 255)
    static let average = Theme.zoneAverage
    static let strong = Color(red: 0xD9 / 255, green: 0x53 / 255, blue: 0x4F / 255)
    static let unknown = Theme.zoneUnknown

    static func color(_ rank: Int?) -> Color {
        guard let rank else { return unknown }
        return rank <= 10 ? weak : rank >= 21 ? strong : average
    }

    static func word(_ rank: Int?) -> String? {
        guard let rank else { return nil }
        return rank <= 10 ? "weak defense" : rank >= 21 ? "strong defense" : "average defense"
    }
}

struct ShotCourt: View {
    let player: PlayerZones
    let defense: TeamZones?

    private static let names = ["Rim", "Paint", "Mid-range", "Corner three", "Above-the-break three"]

    var body: some View {
        let zones = ZoneInfo.all(player, defense)
        Canvas { ctx, size in
            let scale = size.width / Court.size.width
            ctx.scaleBy(x: scale, y: scale)
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: Court.size), cornerRadius: 8), with: .color(Court.floor))
            for layer in Court.paintOrder {
                ctx.fill(layer.path, with: .color(DefenseTone.color(zones[layer.zone].rank).opacity(0.62)))
            }
            ctx.stroke(Court.lines, with: .color(Theme.courtLine), lineWidth: 1.5)
            ctx.stroke(Court.basket, with: .color(Court.hoop), lineWidth: 2)

            // `baseline` is where the web board's SVG puts the text; the centre sits about a third of the size above it
            func write(_ text: String, x: CGFloat, baseline: CGFloat, size: CGFloat, bold: Bool = true, opacity: Double = 1) {
                ctx.draw(Text(text).font(.system(size: size, weight: bold ? .bold : .regular)).foregroundColor(Theme.courtInk.opacity(opacity)),
                         at: CGPoint(x: x, y: baseline - size * 0.35), anchor: .center)
            }
            func label(_ zone: Int, baseline: CGFloat, size: CGFloat, share: Bool = true) {
                write(zones[zone].pctText, x: 150, baseline: baseline, size: size)
                if share { write(zones[zone].shareText, x: 150, baseline: baseline + size + 1, size: size - 3, bold: false, opacity: 0.8) }
            }
            label(4, baseline: 52, size: 15)
            label(2, baseline: 112, size: 15)
            label(1, baseline: 176, size: 13)
            label(0, baseline: 218, size: 11, share: false)
            write(zones[3].pctText, x: 10, baseline: 206, size: 9)
            write(zones[3].pctText, x: 290, baseline: 206, size: 9)
        }
        .aspectRatio(Court.size.width / Court.size.height, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(spoken(zones))
    }

    private func spoken(_ zones: [ZoneInfo]) -> String {
        zones.enumerated().map { i, z in
            var s = "\(ShotCourt.names[i]): \(z.pct == nil ? "no shots" : z.pctText), \(z.shareText)"
            if let tone = DefenseTone.word(z.rank) { s += ", \(tone)" }
            return s
        }.joined(separator: ". ") + "."
    }
}

struct ShotChartCard: View {
    @ObservedObject var m: DetailModel

    var body: some View {
        if let zones = m.zones, let source = m.activeZoneSource, let player = zones.set(source).player {
            let defense = zones.set(source).defense
            VStack(spacing: 10) {
                sourceTabs(zones, current: source)
                CardTitle(text: defense == nil ? "Shot Chart" : "Shot Chart · Color = Opponent Defense", info: m.info("nbaShot"))
                ShotCourt(player: player, defense: defense)
                    .frame(maxWidth: 420)
                    .frame(maxWidth: .infinity)
                if defense != nil { legend }
            }
            .card()
        }
    }

    /// The same two buttons as the web board. A source with nothing for this player is dimmed.
    private func sourceTabs(_ zones: ZonesResponse, current: ZoneSource) -> some View {
        HStack(spacing: 4) {
            ForEach(ZoneSource.allCases) { source in
                let available = zones.set(source).player != nil
                Button {
                    m.zoneSource = source
                } label: {
                    Text(source.label)
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .foregroundStyle(source == current ? Theme.text : Theme.mute)
                        .background(source == current ? Theme.chip : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!available)
                .opacity(available ? 1 : 0.4)
                .accessibilityAddTraits(source == current ? .isSelected : [])
                .accessibilityHint(available ? "" : "This source has no shot data for this player.")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var legend: some View {
        HStack(spacing: 12) {
            key(DefenseTone.weak, "Weak Defense")
            key(DefenseTone.average, "Average")
            key(DefenseTone.strong, "Strong Defense")
        }
        .frame(maxWidth: .infinity)
    }

    private func key(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            Text(text).font(.system(size: 11)).foregroundStyle(Theme.mute)
        }
    }
}

// MARK: - Matchup insights

/// What the chart cannot show: how the opponent defends the two zones the player uses most, and
/// his usage. The player's own percentages are on the chart, so they are not repeated here.
struct MatchupInsightsCard: View {
    @ObservedObject var m: DetailModel

    /// Each zone as the subject of a sentence, with the verb it takes.
    private static let zones: [(name: String, verb: String)] = [
        ("The rim", "is"), ("The paint", "is"), ("Mid-range", "is"), ("The corners", "are"), ("Above-the-break threes", "are"),
    ]

    var body: some View {
        if let zones = m.zones, let source = m.activeZoneSource, let player = zones.set(source).player {
            let defense = zones.set(source).defense
            let info = ZoneInfo.all(player, defense)
            // his two busiest zones, busiest first
            let top = Array((0..<5).sorted { info[$0].share != info[$1].share ? info[$0].share > info[$1].share : $0 < $1 }.prefix(2))
            let first = Self.firstName(player.name.isEmpty ? m.displayName : player.name)
            let usage = usageText(player)

            if defense != nil || usage != nil {
                VStack(alignment: .leading, spacing: 8) {
                    CardTitle(text: "Matchup Insights", info: m.info("nbaInsights"))
                    if let defense {
                        ForEach(Array(top.enumerated()), id: \.offset) { order, i in
                            sentence(zone: i, busiest: order == 0, first: first, allowed: defense.zones[i][2], rank: Int(defense.zones[i][3]))
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let usage {
                        usage.font(.system(size: 14)).foregroundStyle(Theme.text)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
        }
    }

    private func usageText(_ player: PlayerZones) -> Text? {
        guard let usage = player.usage, let minutes = player.minutes, let games = player.gamesPlayed else { return nil }
        return Text("Usage **\(Fmt.f1(usage * 100))%** · **\(Fmt.f1(minutes))** min/game over \(Int(games)) \(Int(games) == 1 ? "game" : "games").")
    }

    private func sentence(zone: Int, busiest: Bool, first: String, allowed: Double, rank: Int) -> Text {
        let z = Self.zones[zone]
        let rate = Fmt.num((allowed * 1000).rounded() / 10)
        let lead = busiest ? Text("**\(z.name)** \(z.verb) where \(first) shoots most.") : Text("**\(z.name)** \(z.verb) next.")
        return lead + Text(" \(Self.subject(m.row.opp)) **\(rate)%** there, \(Self.rankPhrase(rank)).")
    }

    /// "Derrick" from "Derrick White".
    static func firstName(_ name: String) -> String {
        name.split(separator: " ").first.map(String.init) ?? name
    }

    /// "The Cavaliers allow", from the board's lower-case nickname. Team nicknames take a plural verb.
    static func subject(_ nickname: String) -> String {
        let nick = nickname.trimmingCharacters(in: .whitespaces)
        guard let initial = nick.first else { return "The opponent allows" }
        let name = nick.lowercased() == "blazers" ? "Trail Blazers" : initial.uppercased() + nick.dropFirst()
        return "The \(name) allow"
    }

    /// Rank 1 allows the highest percentage in a league of `count` teams.
    static func rankPhrase(_ rank: Int, of count: Int = 30) -> String {
        if rank <= count / 2 {
            return rank <= 1 ? "the highest rate in the league" : "the \(Fmt.ordinal(rank))-highest rate in the league"
        }
        let fromBottom = count + 1 - rank
        return fromBottom <= 1 ? "the lowest rate in the league" : "the \(Fmt.ordinal(fromBottom))-lowest rate in the league"
    }
}
