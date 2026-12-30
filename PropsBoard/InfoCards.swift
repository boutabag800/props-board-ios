import SwiftUI

// MARK: - Information cards
// Every card has a round "i". It opens a card of short sections: what the card shows, how to read
// each part of it, and why it matters. The words live in InfoCards.json, which the website carries
// too, so both say the same thing.

struct CardInfo: Decodable, Identifiable {
    /// One line of a legend: a mark and what it means.
    struct Mark: Decodable, Hashable {
        /// up, down, dot or bar
        let m: String
        /// good, bad, mid, mute, green, orange or blue
        let c: String
        /// for a bar: how full it is, 0...1
        var w: Double?
        let t: String
    }

    struct Section: Decodable {
        let h: String
        let t: String
        var l: [Mark]?
    }

    let key: String
    let title: String
    let sections: [Section]
    var foot: String?
    var id: String { key }

    private struct File: Decodable { let cards: [CardInfo] }

    /// Every card's text, by key. Empty when the file cannot be read, and then no "i" is drawn.
    static let all: [String: CardInfo] = {
        guard let url = Bundle.main.url(forResource: "InfoCards", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [:] }
        return Dictionary(file.cards.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
    }()
}

/// What the placeholders in the text stand for on the card being read.
struct InfoContext {
    var player = ""
    var opp = ""
    var team = ""
    var stat = ""
    var line = ""
    var side = ""
    var group = ""

    func fill(_ text: String) -> String {
        let pairs: [(key: String, value: String, fallback: String)] = [
            ("{player}", player, "the player"),
            ("{last}", player.isEmpty ? "" : Fmt.lastName(player), "the player"),
            ("{opp}", opp, "the opponent"),
            ("{team}", team, "the team"),
            ("{stat}", stat, "this stat"),
            ("{line}", line, "the line"),
            ("{side}", side, "over"),
            ("{group}", group, "skaters at the same position"),
        ]
        var out = text
        for p in pairs { out = out.replacingOccurrences(of: p.key, with: p.value.isEmpty ? p.fallback : p.value) }
        // a sentence can open with a placeholder whose stand-in starts in lower case ("the opponent")
        return out.prefix(1).uppercased() + out.dropFirst()
    }
}

/// Which card's information to open, and the words to fill in.
struct InfoRef {
    let key: String
    var ctx: InfoContext
}

extension DetailModel {
    /// The words an information card fills in for the prop on screen.
    var infoContext: InfoContext {
        InfoContext(player: displayName,
                    opp: Teams.display(row.oppKey ?? row.opp, sport: row.sport),
                    team: row.team,
                    stat: Fmt.prettyStat(row.stat).lowercased(),
                    line: row.lineText,
                    side: side.label.lowercased())
    }

    func info(_ key: String) -> InfoRef { InfoRef(key: key, ctx: infoContext) }
}

@MainActor
extension HockeyContext {
    /// The same for the hockey cards, which name clubs by their abbreviation.
    func info(_ key: String, _ m: DetailModel? = nil, name: String = "") -> InfoRef {
        var ctx = m?.infoContext ?? InfoContext(player: name)
        if ctx.player.isEmpty { ctx.player = name }
        ctx.opp = opp
        ctx.team = own
        ctx.group = Hockey.groupName(league.pos[group] == nil ? "F" : group).lowercased()
        return InfoRef(key: key, ctx: ctx)
    }
}

/// The round "i". Draws nothing when there is no text for its key.
struct InfoButton: View {
    let ref: InfoRef
    var size: CGFloat = 24
    @State private var open = false

    var body: some View {
        if let info = CardInfo.all[ref.key] {
            Button { open = true } label: {
                Image(systemName: "info")
                    .font(.system(size: size * 0.44, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .frame(width: size, height: size)
                    .background(Theme.chip, in: Circle())
                    .overlay(Circle().stroke(Theme.line.opacity(0.5), lineWidth: 1))
                    // a finger-sized target around a small button, without making the row taller
                    .padding(8)
                    .contentShape(Rectangle())
                    .padding(-8)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("About \(info.title)")
            .accessibilityIdentifier("info.\(ref.key)")
            .sheet(isPresented: $open) { InfoSheet(info: info, ctx: ref.ctx) }
        }
    }
}

/// The information card itself.
struct InfoSheet: View {
    let info: CardInfo
    let ctx: InfoContext
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: info.title, subtitle: info.key == "dcChat" ? "How This Chat Works" : info.key == "lbRules" ? "How It Works" : "How To Read This Card") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(info.sections.enumerated()), id: \.offset) { i, s in
                        if i > 0 {
                            Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1)
                                .padding(.horizontal, -14)
                                .padding(.vertical, 14)
                        }
                        section(s)
                    }
                    if let foot = info.foot, !foot.isEmpty {
                        Text(ctx.fill(foot))
                            .font(.system(size: 12)).foregroundStyle(Theme.mute)
                            .padding(.top, 14)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(14)
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("info.sheet.\(info.key)")
    }

    private func section(_ s: CardInfo.Section) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(s.h)
                .font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            Text(ctx.fill(s.t))
                .font(.system(size: 14)).foregroundStyle(Theme.text.opacity(0.82))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            if let marks = s.l, !marks.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(marks, id: \.self) { mark in
                        HStack(alignment: .center, spacing: 8) {
                            InfoMark(mark: mark)
                            Text(ctx.fill(mark.t))
                                .font(.system(size: 13)).foregroundStyle(Theme.text.opacity(0.82))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The small drawing in front of a legend line.
private struct InfoMark: View {
    let mark: CardInfo.Mark

    private var color: Color {
        switch mark.c {
        case "good": return Theme.good
        case "bad": return Theme.bad
        case "mid": return Theme.mid
        case "green": return Theme.ok
        case "orange": return .orange
        case "blue": return .blue
        default: return Theme.mute
        }
    }

    var body: some View {
        Group {
            switch mark.m {
            case "up":
                Image(systemName: "arrowtriangle.up.fill").font(.system(size: 10)).foregroundStyle(color)
            case "down":
                Image(systemName: "arrowtriangle.down.fill").font(.system(size: 10)).foregroundStyle(color)
            case "bar":
                // like the rank bars: the fill grows from the right
                ZStack(alignment: .trailing) {
                    RoundedRectangle(cornerRadius: 3).fill(Theme.fill)
                    RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 56 * CGFloat(min(max(mark.w ?? 0.5, 0), 1)))
                }
                .frame(width: 56, height: 12)
            default:
                Circle().fill(color).frame(width: 10, height: 10)
            }
        }
        .frame(minWidth: mark.m == "bar" ? 56 : 14, alignment: .center)
        .accessibilityHidden(true)
    }
}
