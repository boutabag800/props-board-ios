import SwiftUI

// MARK: - Box score
// The away team first, then the home team. Each has its tables: a header row, then one row per
// player. The name column stays put while the stat columns scroll sideways when they don't fit.
// A table marked "fold" (the basketball bench) waits behind a button and, once shown, continues the
// table above it.

struct GameBoxScore: View {
    let game: GameInfo
    let sport: String
    /// the player the page is about: his name is not a link
    let own: String
    /// the stat of the card that was open: another player's card opens on it
    let stat: String

    private var sides: [(side: GameBoxSide, team: GameSide)] {
        let order = [("a", game.away), ("h", game.home)]
        return order.compactMap { key, team in game.box.first { $0.side == key }.map { ($0, team) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Box Score")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            ForEach(sides, id: \.side.side) { entry in
                GameBoxTeam(side: entry.side, team: entry.team, sport: sport, own: own, stat: stat)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct GameBoxTeam: View {
    let side: GameBoxSide
    let team: GameSide
    let sport: String
    let own: String
    let stat: String
    @State private var bench = false

    /// the tables that are always shown, each with the folded tables that follow it
    private var groups: [(base: GameTable, folds: [GameTable])] {
        var out: [(GameTable, [GameTable])] = []
        for t in side.tables {
            if t.fold, !out.isEmpty { out[out.count - 1].1.append(t) } else if !t.fold { out.append((t, [])) }
        }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                GameLogo(code: team.ab, sport: sport, size: 30)
                Text(team.name.isEmpty ? team.ab : team.name)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                let shown = bench ? g.folds : []
                let title = !shown.isEmpty && g.base.title.lowercased() == "starters" ? "Players" : g.base.title
                GameBoxTable(title: title, cols: g.base.cols, rows: g.base.rows + shown.flatMap(\.rows),
                             sport: sport, own: own, stat: stat)
                if !g.folds.isEmpty {
                    Button {
                        withAnimation(.snappy(duration: 0.25)) { bench.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Text(bench ? "Hide Bench" : "Show Bench")
                            Image(systemName: bench ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .bold))
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Theme.chip, in: Capsule())
                        .overlay(Capsule().stroke(Theme.line.opacity(0.6), lineWidth: 1))
                    }
                    .buttonStyle(PressStyle())
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("\(bench ? "Hide Bench" : "Show Bench"), \(team.name.isEmpty ? team.ab : team.name)")
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.edge, lineWidth: Theme.edgeWidth))
        .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
    }
}

private struct GameBoxTable: View {
    let title: String
    let cols: [String]
    let rows: [GameRow]
    let sport: String
    let own: String
    let stat: String

    private let nameWidth: CGFloat = 132
    private let headHeight: CGFloat = 32
    private let rowHeight: CGFloat = 40

    var body: some View {
        GeometryReader { geo in
            let colWidth = max(46, (geo.size.width - nameWidth) / CGFloat(max(cols.count, 1)))
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) {
                    Text(title.uppercased())
                        .font(.system(size: 11, weight: .semibold)).tracking(0.5)
                        .foregroundStyle(Theme.mute)
                        .frame(width: nameWidth, height: headHeight, alignment: .leading)
                        .accessibilityHidden(true)
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, r in nameCell(r) }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            ForEach(Array(cols.enumerated()), id: \.offset) { _, c in
                                Text(c.uppercased())
                                    .font(.system(size: 11, weight: .semibold)).tracking(0.5)
                                    .foregroundStyle(Theme.mute)
                                    .lineLimit(1)
                                    .frame(width: colWidth, height: headHeight)
                            }
                        }
                        .accessibilityHidden(true)
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, r in statRow(r, colWidth) }
                    }
                }
            }
        }
        .frame(height: headHeight + rowHeight * CGFloat(rows.count))
    }

    private func nameCell(_ r: GameRow) -> some View {
        PlayerLink(r.fullName.isEmpty ? r.shortName : r.fullName, sport: sport, stat: stat, own: own) { isLink in
            HStack(spacing: 5) {
                Text(r.shortName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isLink ? Theme.link : Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if !r.pos.isEmpty {
                    Text(r.pos).font(.system(size: 11)).foregroundStyle(Theme.mute).lineLimit(1)
                }
            }
            .frame(width: nameWidth, height: rowHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .overlay(alignment: .top) { Rectangle().fill(Theme.line.opacity(0.7)).frame(height: 1) }
        .accessibilityLabel(r.pos.isEmpty ? r.shortName : "\(r.shortName), \(r.pos)")
    }

    private func statRow(_ r: GameRow, _ colWidth: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(cols.enumerated()), id: \.offset) { i, _ in
                Text(i < r.cells.count ? r.cells[i] : "")
                    .font(.system(size: 15))
                    .monospacedDigit()
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: colWidth, height: rowHeight)
            }
        }
        .overlay(alignment: .top) { Rectangle().fill(Theme.line.opacity(0.7)).frame(height: 1) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cols.enumerated().map { i, c in "\(c) \(i < r.cells.count ? r.cells[i] : "")" }.joined(separator: ", "))
    }
}
