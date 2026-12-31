import SwiftUI

struct ChipButton: View {
    let title: String
    var logo: URL? = nil
    var systemImage: String? = nil
    let selected: Bool
    var small = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: small ? 12 : 14, weight: .semibold))
                }
                if logo != nil { LogoView(url: logo, size: small ? 16 : 20) }
                Text(title).lineLimit(1)
            }
            .font(.system(size: small ? 13 : 15, weight: .semibold))
            .padding(.horizontal, small ? 12 : 14)
            .frame(minHeight: small ? 34 : 40)
            .foregroundStyle(selected ? Theme.onAccent : Theme.text)
            .background(selected ? Theme.accent : Theme.panel, in: Capsule())
            .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct GameChip: View {
    let card: GameCard
    let sport: String
    let selected: Bool
    let action: () -> Void
    @EnvironmentObject private var ref: RefData

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    teamLine(card.away, name: card.awayName)
                    teamLine(card.home, name: card.homeName)
                }
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Fmt.monthDay(card.time))
                    Text(Fmt.timeOnly(card.time) + " CT")
                }
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(Theme.mute)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(selected ? Theme.star.opacity(0.16) : Theme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(selected ? Theme.star : .clear, lineWidth: 1.5))
            .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(card.game), \(Fmt.gameTime(card.time))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func teamLine(_ team: String, name: String) -> some View {
        HStack(spacing: 6) {
            LogoView(url: ref.logo(team: team, sport: sport, name: name), size: 20)
            Text(Teams.display(team, sport: sport))
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.text)
        }
    }
}

struct BoardView: View {
    @EnvironmentObject private var board: BoardModel
    @EnvironmentObject private var ref: RefData
    @EnvironmentObject private var prefs: Prefs
    @State private var showFilters = false
    @StateObject private var search = SearchModel()
    @State private var priceFor: Prop?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 10) {
                    if let notice = board.starNotice { noticeBanner(notice) }
                    if search.showsResults {
                        SearchResultsView(model: search, order: board.sportTabs, pick: pickPlayer, pickGame: pickGame)
                    } else {
                        sportTabs
                        if !board.games.isEmpty { gamesStrip }
                        if !board.statTabs.isEmpty { statTabs }
                        controls
                        content
                    }
                }
                .padding(.bottom, 24)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Props Bag")
            .searchable(text: $search.text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Players")
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            // dragging the list puts the keyboard away while the search box is in use
            .scrollDismissesKeyboard(search.text.isEmpty ? .automatic : .immediately)
            .onChange(of: search.text) { _, new in
                // any edit after picking a player leaves the picked name behind and brings the board back unfiltered
                if new.trimmingCharacters(in: .whitespacesAndNewlines) != search.chosen {
                    search.chosen = nil
                    if !board.filters.search.isEmpty { board.filters.search = "" }
                }
                search.textChanged()
            }
            // Reset Filters clears the picked name; the box follows
            .onChange(of: board.filters.search) { _, new in
                if new.isEmpty, search.chosen != nil {
                    search.chosen = nil
                    search.text = ""
                }
            }
            .sheet(item: $priceFor) { p in PriceSheet(prop: p, side: board.filters.side(for: p)) }
            .refreshable { await board.reload() }
            .navigationDestination(for: Prop.self) { p in
                DetailView(row: p, side: board.filters.side(for: p),
                           siblings: board.rows.filter { $0.player == p.player && $0.game == p.game })
            }
            .sheet(isPresented: $showFilters) { FilterSheet() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showFilters = true } label: {
                        Image(systemName: board.filters.activeCount > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel(board.filters.activeCount > 0 ? "Filters, \(board.filters.activeCount) on" : "Filters")
                    .accessibilityIdentifier("board.filters")
                }
                // From iOS 26 the large title area can hold a view: the Props Bag mark sits to the left of the name.
                // Older systems keep the plain large title.
                if #available(iOS 26.0, *) {
                    ToolbarItem(placement: .largeTitle) { brandTitle }
                }
            }
        }
    }

    /// The screen's large title with the Props Bag mark to its left.
    private var brandTitle: some View {
        HStack(spacing: 10) {
            Image("PropsBagLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.line.opacity(0.6), lineWidth: 1))
                .accessibilityHidden(true)
            Text("Props Bag")
                .font(.largeTitle.bold())
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// Shows the player's props: the sport tab switches and the box holds the full name.
    private func pickPlayer(_ p: SearchPlayer) {
        UIApplication.hideKeyboard()
        search.chosen = p.player
        board.setSport(p.sport)
        board.filters.search = p.player
        search.text = p.player
    }

    /// Shows that game's props: the sport tab switches and the box holds the game's name.
    private func pickGame(_ g: SearchGame) {
        UIApplication.hideKeyboard()
        search.chosen = g.game
        board.setSport(g.sport)
        board.filters.search = g.game
        search.text = g.game
    }

    private func noticeBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Label(text, systemImage: "lock.fill")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { board.starNotice = nil } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.mute).frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.leading, 12)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 14)
        .task(id: text) {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if !Task.isCancelled, board.starNotice == text { board.starNotice = nil }
        }
    }

    // MARK: Tabs

    private var sportTabs: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ChipButton(title: "All", systemImage: "line.3.horizontal", selected: board.filters.sport.isEmpty) {
                        board.setSport("")
                    }
                    .id("")
                    ForEach(board.sportTabs, id: \.self) { s in
                        ChipButton(title: Teams.sportName(s), logo: Teams.leagueLogo(s), selected: board.filters.sport == s) {
                            board.setSport(s)
                        }
                        .id(s)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
            // keep the chosen league in view, including when the last view is restored at launch
            .onChange(of: board.filters.sport) { _, sport in
                withAnimation { proxy.scrollTo(sport, anchor: .center) }
            }
            .onChange(of: board.sportTabs) { _, _ in
                proxy.scrollTo(board.filters.sport, anchor: .center)
            }
            .onAppear { proxy.scrollTo(board.filters.sport, anchor: .center) }
        }
    }

    private var gameDays: [(day: String, games: [GameCard])] {
        var out: [(day: String, games: [GameCard])] = []
        for g in board.games {
            let d = Fmt.monthDay(g.time)
            if let i = out.firstIndex(where: { $0.day == d }) { out[i].games.append(g) } else { out.append((d, [g])) }
        }
        return out
    }

    private var gamesStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(gameDays, id: \.day) { day in
                    VStack(spacing: 1) {
                        Text(day.day)
                        Text("\(day.games.count) \(day.games.count == 1 ? "GAME" : "GAMES")")
                    }
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(Theme.mute)
                    .padding(.horizontal, 8)
                    ForEach(day.games) { g in
                        GameChip(card: g, sport: board.filters.sport, selected: board.filters.game == g.game) {
                            board.toggleGame(g.game)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }

    private var statTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ChipButton(title: "All Props", selected: board.filters.stat.isEmpty, small: true) {
                    board.filters.stat = ""
                }
                ForEach(board.statTabs, id: \.self) { s in
                    ChipButton(title: Fmt.prettyStat(s), selected: board.filters.stat == s, small: true) {
                        board.filters.stat = s
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }

    // MARK: Sort, side, status

    private var sideLabel: String {
        switch board.filters.sideMode {
        case "under": return "Under"
        case "both": return "Stronger Side"
        case "ou": return "Both"
        default: return "Over"
        }
    }

    private func pill(_ text: String, _ systemImage: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage).font(.system(size: 11, weight: .semibold))
            Text(text).lineLimit(1)
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 11)
        .frame(minHeight: 34)
        .background(Theme.panel, in: Capsule())
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Sort by", selection: $board.sort) {
                        ForEach(BoardModel.sortOptions) { Text($0.label).tag($0.key) }
                    }
                } label: {
                    pill(board.sortLabel, "arrow.up.arrow.down")
                }
                .accessibilityIdentifier("board.sort")
                Button {
                    board.dir = board.dir == "desc" ? "asc" : "desc"
                } label: {
                    pill(board.dir == "desc" ? "High to Low" : "Low to High", board.dir == "desc" ? "arrow.down" : "arrow.up")
                }
                .buttonStyle(.plain)
                Menu {
                    Picker("Side", selection: $board.filters.sideMode) {
                        Text("Over").tag("over")
                        Text("Under").tag("under")
                        Text("Stronger Side").tag("both")
                        Text("Both").tag("ou")
                    }
                } label: {
                    pill(sideLabel, "arrow.left.arrow.right")
                }
                .accessibilityIdentifier("board.side")
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                if board.loading { ProgressView().controlSize(.mini) }
                if let note = board.statusNote {
                    Text(note)
                        .font(.system(size: 12))
                        .foregroundStyle(board.errorText == nil ? Theme.mute : Theme.bad)
                        .accessibilityIdentifier("board.status")
                } else if !board.rows.isEmpty {
                    // how many props are on screen; with none, the message in the list's place says so
                    (Text("\(board.shownCount)").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.text)
                        + Text(" \(board.countTail)").font(.system(size: 13)).foregroundStyle(Theme.mute))
                        .monospacedDigit()
                        .accessibilityIdentifier("board.status")
                    if board.filters.activeCount > 0 || !board.filters.game.isEmpty {
                        Spacer(minLength: 0)
                        Button("Reset Filters") { board.resetFilters() }
                            .font(.system(size: 12, weight: .medium))
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: Rows

    @ViewBuilder
    private var content: some View {
        if board.rows.isEmpty && !board.loading {
            if let error = board.errorText {
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 26)).foregroundStyle(Theme.mute)
                    Text(error)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.mute)
                        .multilineTextAlignment(.center)
                    Button("Try Again") { Task { await board.reload() } }
                }
                .padding(40)
            } else {
                // nothing to list: say so, say why, and offer the way back when filters emptied it
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 26)).foregroundStyle(Theme.mute)
                    Text("0 Props Shown")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Theme.text)
                        .accessibilityIdentifier("board.empty.title")
                    Text(board.emptyReason)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.mute)
                        .multilineTextAlignment(.center)
                    if board.canReset {
                        Button { board.resetFilters() } label: {
                            Text("Reset Filters")
                                .font(.system(size: 15, weight: .semibold))
                                .padding(.horizontal, 22)
                                .frame(minHeight: 42)
                                .foregroundStyle(Theme.onAccent)
                                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(PressStyle())
                        .padding(.top, 6)
                        .accessibilityIdentifier("board.empty.reset")
                    }
                }
                .padding(40)
                .frame(maxWidth: .infinity)
            }
        } else {
            ForEach(board.rows) { p in
                let side = board.filters.side(for: p)
                NavigationLink(value: p) {
                    PropRowView(row: p, side: side,
                                watched: board.watch.contains(p.id),
                                groupCount: board.groupPicks[p.groupKey]?.n ?? 0,
                                matchup: ref.matchup(for: p),
                                logo: ref.logo(for: p),
                                odds: prefs.odds,
                                showGame: board.filters.sport.isEmpty,
                                bothSides: board.filters.showsBothSides,
                                displayName: ref.properName(of: p.player, sport: p.sport),
                                onStar: { Task { await board.toggleWatch(p, side: side) } },
                                onStarHold: { priceFor = p })
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 14)
            }
        }
    }
}
