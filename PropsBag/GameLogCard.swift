import SwiftUI
import UIKit

// MARK: - Game Log and Also Trending
// Two cards of the prop detail screen. The rules (columns, colors, number text, the streak rule) are in
// GameLogMath.swift; this file only draws them. The words are those of props-board-site/tests/gamelog_contract.md.

private func note(_ text: String) -> some View {
    Text(text)
        .font(.system(size: 12))
        .foregroundStyle(Theme.mute)
        .frame(maxWidth: .infinity, alignment: .leading)
}

private extension Color {
    /// "#5FD896"
    init(glHex hex: String) {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        self.init(UIColor(hex: UInt32(digits, radix: 16) ?? 0))
    }

    /// The color of the numbers on a colored cell: the palette's ink ("#10151B") in the slate theme, the theme's
    /// deep brown in the peach one.
    static func glInk(_ hex: String) -> Color {
        Theme.cellInk(dark: UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0)
    }
}

// MARK: - Game Log

/// Where the stat columns have slid to and how wide their window is. A plain object, so that sliding the table
/// does not redraw it.
private final class GLSlide {
    var x: CGFloat = 0
    var width: CGFloat = 0

    /// The system tells a view how far it has scrolled from iOS 18 on.
    static let canTrack: Bool = {
        if #available(iOS 18.0, *) { return true }
        return false
    }()
}

/// Keeps a `GLSlide` up to date with the scroll view it is put on.
private struct GLSlideWatch: ViewModifier {
    let slide: GLSlide

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGRect.self, of: { $0.visibleRect }) { _, seen in
                slide.x = seen.minX
                slide.width = seen.width
            }
        } else {
            content
        }
    }
}

/// Every game of the season, one row per game and one column per stat, each cell colored by how big its number is.
/// The date and the opponent stay in place while the stat columns slide sideways.
struct GameLogCard: View {
    @ObservedObject var m: DetailModel
    /// Show More is remembered while the screen is open, and starts closed
    @State private var expanded = false
    @State private var slide = GLSlide()
    /// opens the page of the game behind a row (NHL, NBA and NFL)
    @StateObject private var opener = GameOpener()

    private static let rowHeight: CGFloat = 26
    private static let rowGap: CGFloat = 3
    private static let headerHeight: CGFloat = 16
    private static let cellGap: CGFloat = 4
    private static let minCell: CGFloat = 38
    private static let dateWidth: CGFloat = 40
    private static let oppWidth: CGFloat = 60

    /// The name a column's header goes by when the table is told to slide to it. Text, so that it cannot be
    /// mistaken for a row or a cell, which the lists below number 0, 1, 2 and so on.
    private static func columnID(_ index: Int) -> String { "gameLog.column.\(index)" }

    private var table: GLTable? {
        guard let cols = GLColumns.bundled, let answer = m.gameLog else { return nil }
        return GameLogMath.table(cols, sport: m.row.sport, answer: answer, current: m.row.stat)
    }

    /// The width a column needs: its label at 10-point semibold, and for a clock column its widest text ("00:00" at the
    /// cell's own size), but not less than the cell's minimum.
    private static func width(of col: GLColumn) -> CGFloat {
        let label = (col.label as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 10, weight: .semibold)]).width
        let text = col.clock ? ("00:00" as NSString).size(withAttributes: [.font: UIFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold)]).width : 0
        return max(minCell, ceil(max(label, text)) + 8)
    }

    var body: some View {
        if let t = table, let colors = GLColumns.bundled?.colors {
            let widths = t.columns.map { Self.width(of: $0) }
            // the column of the stat on screen: the table slides just far enough to bring it into view
            let markedIndex = t.columns.firstIndex { $0.names.contains(m.row.stat) }
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(text: "Game Log", info: m.info("gameLog"))
                note(t.caption)
                HStack(alignment: .top, spacing: 8) {
                    fixedColumns(t)
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            statColumns(t, widths: widths, colors: colors, markedIndex: markedIndex)
                        }
                        .modifier(GLSlideWatch(slide: slide))
                        // the window's width, known before the first slide
                        .background(GeometryReader { g in
                            Color.clear
                                .onAppear { slide.width = g.size.width }
                                .onChange(of: g.size.width) { _, w in slide.width = w }
                        })
                        .onAppear { reveal(markedIndex, widths, proxy) }
                        .onChange(of: markedIndex) { _, new in reveal(new, widths, proxy) }
                    }
                    if linked { chevronColumn(t) }
                }
                if t.more {
                    Button { expanded.toggle() } label: {
                        Text(expanded ? "Show Less" : "Show More")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.link)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .card()
            .gameOpener(opener)
        }
    }

    /// A sport with game pages: its rows open the game
    private var linked: Bool { GamePageArgs.supports(m.row.sport) }

    private func open(_ r: GLRow) {
        guard let args = m.gameArgs(tag: r.tag, newer: r.newer, siblings: m.props(orElse: []), info: m.info("gamePage")) else { return }
        opener.open(args: args)
    }

    /// The small chevron at the right end of each row, in step with the rows; it stays in place while the stat columns slide.
    private func chevronColumn(_ t: GLTable) -> some View {
        let rows = Array(t.visibleRows(expanded: expanded))
        return VStack(spacing: Self.rowGap) {
            header("").frame(width: 8)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.mute.opacity(0.6))
                    .frame(width: 8, height: Self.rowHeight)
                    .contentShape(Rectangle())
                    .onTapGesture { open(r) }
                    .accessibilityHidden(true)
            }
        }
    }

    /// Slides the table just far enough to bring a column wholly into view; nothing moves when it already is.
    /// `scrollTo` with no anchor leaves a column that is half in view where it is, so the edges are worked out here
    /// where the system says how far the table has slid (iOS 18 and later); before that, the plain call has to do.
    private func reveal(_ index: Int?, _ widths: [CGFloat], _ proxy: ScrollViewProxy) {
        guard let index, index < widths.count else { return }
        // after the table has been laid out
        DispatchQueue.main.async {
            let id = Self.columnID(index)
            guard GLSlide.canTrack, slide.width > 0 else { proxy.scrollTo(id); return }
            let x0 = widths.prefix(index).reduce(0, +) + CGFloat(index) * Self.cellGap, x1 = x0 + widths[index]
            if x0 < slide.x - 0.5 {
                proxy.scrollTo(id, anchor: .leading)
            } else if x1 > slide.x + slide.width + 0.5 {
                proxy.scrollTo(id, anchor: .trailing)
            }
        }
    }

    private func header(_ text: String, color: Color = Theme.mute) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .lineLimit(1)
            .frame(height: Self.headerHeight)
    }

    /// DATE and OPP, which stay in place.
    private func fixedColumns(_ t: GLTable) -> some View {
        let rows = Array(t.visibleRows(expanded: expanded))
        return VStack(alignment: .leading, spacing: Self.rowGap) {
            HStack(spacing: 6) {
                header("DATE").frame(width: Self.dateWidth, alignment: .leading)
                header("OPP").frame(width: Self.oppWidth, alignment: .leading)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                let label = HStack(spacing: 6) {
                    Text(r.date).frame(width: Self.dateWidth, alignment: .leading)
                    Text(r.opp).frame(width: Self.oppWidth, alignment: .leading)
                }
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .frame(height: Self.rowHeight)
                if linked {
                    // the one button VoiceOver finds for the row; the numbers beside it are read as they were
                    Button { open(r) } label: { label.contentShape(Rectangle()) }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel("\(r.date) \(r.opp)")
                        .accessibilityHint("Opens the game page")
                } else {
                    label
                }
            }
        }
    }

    /// The stat columns, one box per game.
    private func statColumns(_ t: GLTable, widths: [CGFloat], colors: GLColors, markedIndex: Int?) -> some View {
        let rows = Array(t.visibleRows(expanded: expanded))
        return VStack(alignment: .leading, spacing: Self.rowGap) {
            HStack(spacing: Self.cellGap) {
                ForEach(Array(t.columns.enumerated()), id: \.offset) { i, c in
                    header(c.label, color: i == markedIndex ? Theme.link : Theme.mute)
                        .frame(width: widths[i])
                        .id(Self.columnID(i))
                }
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                HStack(spacing: Self.cellGap) {
                    ForEach(Array(t.columns.enumerated()), id: \.offset) { i, c in
                        cell(r.cells[i], tier: r.tiers[i], label: c.label, width: widths[i], colors: colors)
                    }
                }
                .frame(height: Self.rowHeight)
                .contentShape(Rectangle())
                .onTapGesture { if linked { open(r) } }
            }
        }
    }

    @ViewBuilder
    private func cell(_ text: String, tier: GLTier, label: String, width: CGFloat, colors: GLColors) -> some View {
        let fill: Color? = tier == .high ? Color(glHex: colors.high) : tier == .mid ? Color(glHex: colors.mid) : tier == .low ? Color(glHex: colors.low) : nil
        Text(text)
            .font(.system(size: 12.5, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(fill == nil ? Theme.mute : Color.glInk(colors.ink))
            .frame(width: width, height: Self.rowHeight)
            .background {
                if let fill { RoundedRectangle(cornerRadius: 5, style: .continuous).fill(fill) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tier == .none ? "\(label) no number" : "\(label) \(text)")
    }
}

// MARK: - Also Trending

/// The player's other props that are on a run, by the rule of the Hot Streaks list.
struct AlsoTrendingCard: View {
    @ObservedObject var m: DetailModel
    let siblings: [Prop]
    /// shows that prop on that side, with the screen back at the top
    let onOpen: (Prop, Side) -> Void
    @EnvironmentObject private var prefs: Prefs

    private struct Row: Identifiable {
        let streak: GameLogMath.Streak
        let prop: Prop
        var id: String { streak.stat }
    }

    private var rows: [Row] {
        let props = m.props(orElse: siblings).filter { $0.player == m.row.player && $0.game == m.row.game }
        let list = props.map { GameLogMath.Prop(stat: $0.stat, line: $0.line, isMain: $0.isMain, spark: $0.spark.map { Optional($0) }, books: $0.books) }
        return GameLogMath.trending(list, current: m.row.stat).compactMap { s in
            props.first { $0.isMain && $0.stat == s.stat && $0.line == s.line }.map { Row(streak: s, prop: $0) }
        }
    }

    var body: some View {
        let rows = rows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "Also Trending", info: m.info("alsoTrending"))
                Text("\(Fmt.lastName(m.displayName))'s other props that hit in at least 8 of every 10 recent games, one per stat. Lines priced shorter than about -350 are left out.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(rows) { r in row(r) }
            }
            .card()
        }
    }

    private func row(_ r: Row) -> some View {
        let s = r.streak, side: Side = s.side == .over ? .over : .under
        return Button { onOpen(r.prop, side) } label: {
            HStack(spacing: 10) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Theme.accent.opacity(0.12)))
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(side.letter) \(r.prop.lineText) \(Fmt.prettyStat(s.stat))")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                        .lineLimit(2).multilineTextAlignment(.leading)
                    Text("Best price \(prefs.price(s.odds)) at \(Books.name(s.book))")
                        .font(.system(size: 12)).foregroundStyle(Theme.mute)
                        .lineLimit(2).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(s.hits) of \(s.games)").font(.system(size: 16, weight: .bold)).monospacedDigit().foregroundStyle(Theme.good)
                    Text(side == .over ? "cleared" : "stayed under").font(.system(size: 10)).foregroundStyle(Theme.mute)
                }
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.mute.opacity(0.6))
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
