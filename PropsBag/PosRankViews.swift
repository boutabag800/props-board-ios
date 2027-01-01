import SwiftUI

// MARK: - Position rank: the tile and the screen
// The tile sits beside Matchup on an NHL card. It opens the rank list for the player's position: ranges, stats, two
// pick sheets and a search. The rules and every word on screen are in props-board-site/tests/posrank_contract.md.

/// A small tile with the rank in the card's stat over the last 5 games, and "Pos Rank ›" under it. Same size and
/// style as the Matchup tile beside it.
struct PosRankTile: View {
    let card: PosRankCard
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Text(card.rank > 0 ? Fmt.ordinal(card.rank) : "–")
                    .font(.system(size: 17, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(card.rank > 0 ? Theme.text : Theme.mute)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(height: 38)
                HStack(spacing: 2) {
                    Text("Pos Rank")
                    Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold))
                }
                .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.mute)
                .fixedSize()
            }
            .frame(minWidth: 56)
            .tileInsets()
            .background(Theme.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.line.opacity(0.5), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.spoken)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("hockey.posrank.tile")
    }
}

// MARK: - The screen

struct PosRankPage: View {
    @StateObject private var model: PosRankModel
    /// the card's player, for the information card's words
    let ownName: String
    @FocusState private var searchFocused: Bool

    init(card: PosRankCard, ownName: String) {
        _model = StateObject(wrappedValue: PosRankModel(card: card))
        self.ownName = ownName
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    Color.clear.frame(height: 0).id("top")
                    VStack(spacing: 10) {
                        PosRankRangeBar(model: model)
                        PosRankToolRow(model: model)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    heading
                    content
                }
                .padding(.bottom, 30)
            }
            // the keyboard goes away as soon as the list moves
            .scrollDismissesKeyboard(.immediately)
            .onChange(of: model.topTick) { _, _ in proxy.scrollTo("top", anchor: .top) }
        }
        .background(Theme.bg.ignoresSafeArea())
        .safeAreaInset(edge: .top, spacing: 0) {
            if model.searching { searchField }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(model.title).font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.text)
                    Text(model.subtitle).font(.system(size: 11)).foregroundStyle(Theme.mute)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    withAnimation(.snappy(duration: 0.2)) { model.searching.toggle() }
                } label: {
                    Image(systemName: "magnifyingglass").foregroundStyle(model.searching ? Theme.link : Theme.text)
                }
                .accessibilityLabel("Search Players")
                .accessibilityValue(model.searching ? "On" : "Off")
                .accessibilityIdentifier("posrank.search")
            }
        }
        .onChange(of: model.searching) { _, on in
            if on { DispatchQueue.main.async { searchFocused = true } } else { searchFocused = false }
        }
        .sheet(item: $model.sheet) { sheet in
            Group {
                switch sheet {
                case .games: PosRankGamesSheet(model: model)
                case .position: PosRankPositionSheet(model: model)
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationBackground(Theme.bg)
        }
        .accessibilityIdentifier("hockey.posrank.page")
        // a pushed page does not take the environment of the page it was pushed from, so it has its own
        .playerLinks()
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.mute)
            TextField("Search Players", text: $model.query)
                .focused($searchFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .foregroundStyle(Theme.text)
                .accessibilityIdentifier("posrank.searchField")
            if !model.query.isEmpty {
                Button { model.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.mute)
                }
                .accessibilityLabel("Clear Search")
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 40)
        .background(Theme.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.line.opacity(0.5), lineWidth: 1))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Theme.bg)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    @ViewBuilder
    private var heading: some View {
        if model.table != nil {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(PRStat.full(model.stat)).font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.text)
                    Spacer(minLength: 8)
                    InfoButton(ref: InfoRef(key: "posRank", ctx: InfoContext(player: ownName)))
                }
                Text(model.caption)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("posrank.caption")
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            note("Loading…")
        case .failed:
            note("The rank list is not available right now.")
        case .ready:
            if model.rows.isEmpty {
                if model.rankedCount > 0 {
                    VStack(spacing: 12) {
                        Text("No players match.").font(.system(size: 15)).foregroundStyle(Theme.mute)
                        Button("Clear Filters") { model.clearFilters() }
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 38)
                            .foregroundStyle(Theme.onAccent)
                            .accentFill(Capsule())
                            .buttonStyle(PressStyle())
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                }
            } else if let table = model.table, let si = table.stats.firstIndex(of: model.stat) {
                ForEach(model.rows) { item in
                    PosRankRowView(item: item, table: table, si: si, stat: model.stat, linesLoaded: !model.linesLoading,
                                   seasonLabel: model.seasonLabel)
                }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 15))
            .foregroundStyle(Theme.mute)
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
    }
}

// MARK: Controls

/// L5 | L10 | L20 | 2026 | 2025
private struct PosRankRangeBar: View {
    @ObservedObject var model: PosRankModel

    var body: some View {
        PillSegmented(options: model.rangeLabels.map { PillOption(value: $0.0, title: $0.1, spoken: $0.0.spoken) },
                      selection: Binding(get: { model.range }, set: { model.setRange($0) }))
    }
}

/// The two round buttons and the stat control.
private struct PosRankToolRow: View {
    @ObservedObject var model: PosRankModel

    var body: some View {
        HStack(spacing: 10) {
            round("calendar", on: model.picked > 0, badge: model.picked,
                  label: model.picked > 0 ? "Select Games, \(model.picked) picked" : "Select Games", id: "posrank.games") { model.sheet = .games }
            round("slider.horizontal.3", on: model.withLines, badge: 0,
                  label: model.withLines ? "Select Position, players with lines only" : "Select Position", id: "posrank.position") { model.sheet = .position }
            PosRankStatStrip(model: model)
        }
    }

    private func round(_ symbol: String, on: Bool, badge: Int, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(on ? Theme.onAccent : Theme.text)
                .frame(width: 42, height: 42)
                .background(on ? Theme.accent : Theme.chip, in: Circle())
                .overlay(Circle().strokeBorder(on ? Theme.rim : Theme.line.opacity(0.5), lineWidth: Theme.edgeWidth))
                .overlay(alignment: .topTrailing) {
                    if badge > 0 {
                        Text("\(badge)")
                            .font(.system(size: 10, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.onAccent)
                            .frame(minWidth: 16, minHeight: 16)
                            .padding(.horizontal, 2)
                            .accentFill(Capsule())
                            .offset(x: 5, y: -4)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
        .accessibilityHint("Opens a sheet.")
        .accessibilityIdentifier(id)
    }
}

/// The stats as a segmented strip that scrolls sideways when they do not fit; the chosen one is kept in view.
private struct PosRankStatStrip: View {
    @ObservedObject var model: PosRankModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(model.statKeys, id: \.self) { k in
                        let on = k == model.stat
                        Button {
                            withAnimation(.snappy(duration: 0.24)) { model.setStat(k) }
                        } label: {
                            Text(PRStat.short(k))
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize()
                                .foregroundStyle(on ? Theme.onAccent : Theme.mute)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 36)
                                .background(on ? Theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(on ? Theme.rim : Color.clear, lineWidth: Theme.edgeWidth))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        .id(k)
                        .accessibilityLabel(PRStat.full(k))
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(3)
            }
            .background(Theme.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.line.opacity(0.5), lineWidth: 1))
            .onChange(of: model.stat) { _, s in withAnimation(.snappy(duration: 0.25)) { proxy.scrollTo(s, anchor: .center) } }
            .onChange(of: model.statKeys) { _, _ in proxy.scrollTo(model.stat, anchor: .center) }
            .onAppear { proxy.scrollTo(model.stat, anchor: .center) }
            .sensoryFeedback(.selection, trigger: model.stat)
        }
    }
}

// MARK: Rows

/// A round headshot, or the initials badge while it loads, when it fails and when there is none.
private struct PosRankHeadshot: View {
    let name: String
    let url: URL?
    var size: CGFloat = 44
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill().frame(width: size, height: size).background(Theme.chip).clipShape(Circle())
            } else {
                PlayerBadge(name: name, size: size)
            }
        }
        .frame(width: size, height: size)
        .task(id: url) {
            guard let url else { image = nil; return }
            if let hit = LogoCache.shared.cached(url) { image = hit; return }
            image = await LogoCache.shared.load(url)
        }
        .accessibilityHidden(true)
    }
}

private struct PosRankRowView: View {
    let item: PosRankRowItem
    let table: PRTable
    let si: Int
    let stat: String
    let linesLoaded: Bool
    let seasonLabel: String
    @Environment(\.openPlayer) private var open

    private var player: PRPlayer { item.entry.player }
    private var line: PRRow? { item.line }
    private var lineValue: Double? { line?.line }
    private var odds: Double? { line.flatMap { prBestOdds($0.books) } }
    /// +1 when the average is above the line, -1 below, 0 on it (or no line)
    private var side: Int {
        guard let l = lineValue else { return 0 }
        return item.entry.avg > l ? 1 : item.entry.avg < l ? -1 : 0
    }
    private var opponent: String? {
        guard let line else { return nil }
        return prOpponent(game: line.game, boardTeam: line.team, own: player.t, club: { PosRankCache.club($0) })
    }
    /// a row with a line (not the card's own player) opens that player's card
    private var linked: Bool { line != nil && !item.isMine && open != nil }

    private var under: String {
        guard let line, let l = line.line else { return linesNote }
        return player.t + " · Over " + Fmt.num(l)
    }
    private var linesNote: String { linesLoaded ? player.t + " · No Line" : player.t }

    private var spoken: String {
        var s = "\(player.n), \(player.t), \(Fmt.ordinal(item.entry.rank)), averages \(prAvg(item.entry.avg))"
        if let line, let l = line.line {
            s += ", over \(Fmt.num(l))"
            if let o = odds { s += " at \(prPriceText(o))" }
            if side > 0 { s += ", average above the line" } else if side < 0 { s += ", average below the line" }
        } else if linesLoaded {
            s += ", no line today"
        }
        return s
    }

    var body: some View {
        Group {
            if linked, let line {
                Button { open?(PlayerRequest(name: line.player, sport: "NHL", stat: line.stat)) } label: { rowBody }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the player's card.")
            } else {
                rowBody
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(linked ? .isButton : [])
        .accessibilityIdentifier("posrank.row.\(player.id)")
    }

    private var rowBody: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                PosRankHeadshot(name: player.n, url: player.hs.isEmpty ? nil : URL(string: player.hs))
                VStack(alignment: .leading, spacing: 2) {
                    Text(prShortName(player.n))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(under)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.mute)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                column("ODDS", width: 46) { Text(line == nil ? "–" : prPriceText(odds)) }
                column("RANK", width: 44) { Text(Fmt.ordinal(item.entry.rank)) }
                column("AVG", width: 58) {
                    HStack(spacing: 2) {
                        if side != 0 {
                            Image(systemName: side > 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                                .font(.system(size: 8))
                                .foregroundStyle(side > 0 ? Theme.good : Theme.bad)
                        }
                        Text(prAvg(item.entry.avg))
                    }
                }
            }
            if let line, line.line != nil { strip(line) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(item.isMine ? Theme.accent.opacity(0.10) : Color.clear)
        .overlay(alignment: .leading) { if item.isMine { Rectangle().fill(Theme.accent).frame(width: 3) } }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line.opacity(0.5)).frame(height: 1) }
        .contentShape(Rectangle())
    }

    private func column<V: View>(_ label: String, width: CGFloat, @ViewBuilder value: () -> V) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.system(size: 10, weight: .semibold)).tracking(0.4).foregroundStyle(Theme.mute)
            value()
                .font(.system(size: 14, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(width: width)
    }

    // MARK: Under a row with a line

    /// H2H, L5, L10, L20, the season and DvP, in the card's own order
    private func strip(_ x: PRRow) -> some View {
        let lineText = Fmt.num(x.line ?? 0)
        let opp = opponent
        let dv: Int? = opp.flatMap { table.dvp[$0] }.flatMap { si < $0.count ? $0[si] : nil }
        let clubs = max(table.dvp.count, 32)
        return HStack(spacing: 6) {
            rate("H2H", x.hit["h2h"], "against this opponent", lineText)
            rate("L5", x.hit["l5"], "last 5 games", lineText)
            rate("L10", x.hit["l10"], "last 10 games", lineText)
            rate("L20", x.hit["l20"], "last 20 games", lineText)
            rate(seasonLabel, x.hit["season"], "this season", lineText)
            box("DvP", dv.map { Fmt.ordinal($0) } ?? "–", tone: dv.map { $0 >= 23 ? 1 : $0 <= 10 ? -1 : 0 },
                spoken: dv.map { "\(opp ?? "The opponent") ranks \(Fmt.ordinal($0)) of \(clubs) in \(PRStat.full(stat).lowercased()) allowed; 1st is the fewest" } ?? "No opponent rank")
        }
    }

    private func rate(_ label: String, _ v: Double?, _ full: String, _ lineText: String) -> some View {
        let n = v.map { Int($0.rounded()) }
        return box(label, n.map { "\($0)%" } ?? "–", tone: n.map { $0 >= 70 ? 1 : $0 >= 50 ? 0 : -1 },
                   spoken: "Over \(lineText), \(full): " + (n.map { "\($0) percent" } ?? "no games"))
    }

    /// tone: +1 green, 0 amber, -1 red, nil gray
    private func box(_ label: String, _ value: String, tone: Int?, spoken: String) -> some View {
        let color: Color = tone == nil ? Theme.mute : tone! > 0 ? Theme.good : tone! < 0 ? Theme.bad : Theme.mid
        let bg: Color = tone == nil ? Theme.fill : tone! > 0 ? Theme.hiBg : tone! < 0 ? Theme.loBg : Theme.mdBg
        return VStack(spacing: 1) {
            Text(label).font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.mute).lineLimit(1).minimumScaleFactor(0.8)
            Text(value).font(.system(size: 13, weight: .bold)).monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 38)
        .background(bg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }
}

// MARK: - The two sheets

/// The ticks, headers and rows both sheets share.
private struct PosRankTick: View {
    let on: Bool

    var body: some View {
        ZStack {
            Circle().fill(on ? Theme.accent : Color.clear)
            Circle().stroke(on ? Theme.accent : Theme.mute.opacity(0.6), lineWidth: 1.5)
            if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.onAccent) }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

private struct PosRankSheetHeader: View {
    let title: String
    var clear: (() -> Void)?
    let done: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text(title).font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let clear {
                Button("Clear", action: clear)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.mute)
                    .accessibilityIdentifier("posrank.sheet.clear")
            }
            Button("Done", action: done)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.link)
                .accessibilityIdentifier("posrank.sheet.done")
        }
        .padding(.horizontal, 16)
        .padding(.top, 22)
        .padding(.bottom, 10)
    }
}

/// A round tick and what it picks.
private struct PosRankOption<Body: View>: View {
    let on: Bool
    let spoken: String
    let radio: Bool
    let action: () -> Void
    @ViewBuilder let content: () -> Body

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                PosRankTick(on: on)
                content()
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityValue(radio ? "" : (on ? "Picked" : "Not picked"))
    }
}

private struct PosRankGamesSheet: View {
    @ObservedObject var model: PosRankModel
    @Environment(\.dismiss) private var dismiss
    private let columns = [GridItem(.flexible(), spacing: 12, alignment: .leading), GridItem(.flexible(), spacing: 12, alignment: .leading)]

    var body: some View {
        VStack(spacing: 0) {
            PosRankSheetHeader(title: "Select Games", clear: model.picked > 0 ? { model.clearGames() } : nil) { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if model.days.isEmpty {
                        Text("No games in the next few days.").font(.system(size: 15)).foregroundStyle(Theme.mute)
                            .frame(maxWidth: .infinity).padding(.top, 30)
                    }
                    ForEach(model.days, id: \.key) { day in
                        VStack(alignment: .leading, spacing: 2) {
                            PosRankOption(on: model.isPicked(day: day), spoken: day.label, radio: false, action: { model.toggle(day: day) }) {
                                Text(day.label).font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.text)
                            }
                            LazyVGrid(columns: columns, alignment: .leading, spacing: 0) {
                                ForEach(day.games, id: \.key) { g in
                                    PosRankOption(on: model.games.contains(g.key), spoken: "\(g.away) at \(g.home), \(g.time)", radio: false,
                                                  action: { model.toggle(game: g.key) }) {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text("\(g.away) @ \(g.home)").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                                            Text(g.time).font(.system(size: 12)).foregroundStyle(Theme.mute).lineLimit(1)
                                        }
                                    }
                                }
                            }
                            .padding(.leading, 6)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .accessibilityIdentifier("posrank.sheet.games")
    }
}

private struct PosRankPositionSheet: View {
    @ObservedObject var model: PosRankModel
    @Environment(\.dismiss) private var dismiss
    private let columns = [GridItem(.flexible(), spacing: 12, alignment: .leading), GridItem(.flexible(), spacing: 12, alignment: .leading)]

    var body: some View {
        VStack(spacing: 0) {
            PosRankSheetHeader(title: "Select Position", clear: nil) { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 0) {
                        ForEach(PRPos.order, id: \.self) { p in
                            let title = PRPos.words[p]?.title ?? p
                            PosRankOption(on: p == model.pos, spoken: title, radio: true, action: { model.setPosition(p) }) {
                                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                            }
                        }
                    }
                    Text("Players").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.mute).padding(.top, 6)
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 0) {
                        PosRankOption(on: !model.withLines, spoken: "All Players", radio: true, action: { model.setWithLines(false) }) {
                            Text("All Players").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                        }
                        PosRankOption(on: model.withLines, spoken: "With Lines", radio: true, action: { model.setWithLines(true) }) {
                            Text("With Lines").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .accessibilityIdentifier("posrank.sheet.position")
    }
}
