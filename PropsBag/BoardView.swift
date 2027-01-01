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
                if logo != nil { LogoView(url: logo, size: small ? 16 : 20, hug: true) }
                Text(title).lineLimit(1)
            }
            .font(.system(size: small ? 13 : 15, weight: .semibold))
            .padding(.horizontal, small ? 12 : 14)
            .frame(minHeight: small ? 34 : 40)
            .foregroundStyle(selected ? Theme.onAccent : Theme.text)
            .chipFill(Capsule(), on: selected)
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
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(selected ? Theme.star : Theme.edge, lineWidth: selected ? 1.5 : Theme.edgeWidth))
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
                        // The rows that choose what the board shows (league, game, prop, then sort and side) sit at half
                        // the distance they first had: the owner asked for the gaps between them halved (2026-12-31).
                        // Each row keeps 4 points above and below it for its chips' shadows, so the stack adds 1 between
                        // rows (9 in all, was 18) and 3 before the sort row (7, was 14).
                        VStack(spacing: 1) {
                            sportTabs
                            if !board.games.isEmpty { gamesStrip }
                            if !board.statTabs.isEmpty { statTabs }
                            controls.padding(.top, 2)
                        }
                        content
                    }
                }
                // the system leaves 19 points under the search box; the first row moves up by half of that
                .padding(.top, -Self.searchLift)
                .padding(.bottom, 24)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("PropsBag")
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
                // From iOS 26 the large title area can hold a view: the PropsBag badge sits to the left of the name.
                // Older systems keep the plain large title.
                if #available(iOS 26.0, *) {
                    ToolbarItem(placement: .largeTitle) { brandTitle }
                }
            }
        }
    }

    /// The screen's large title with the PropsBag badge to its left.
    private var brandTitle: some View {
        HStack(spacing: 10) {
            Image("PropsBagLogo")
                .resizable()
                .scaledToFit()
                .frame(height: 100)   // twice its first size: the user asked for the badge "100% more bigger"
                .accessibilityHidden(true)
            // The name in the logo's own script: the black "PropsBag" lettering of the owner's flat logo (yellow shield on
            // red), cut out and made of the bottom bar's brown leather; no border. The leather has depth: a rounded edge and
            // raised pebbles lit from the upper left, a burnished cut edge and a short soft shadow (the picture carries the
            // shadow, which is why it is a little taller than the letters). Checks/title_wordmark.swift makes it. The owner
            // sent that logo and asked: "make the lettering like this from the logo. Replace the current props bag, but
            // re-leather the cutout from this prop bag", and then "make the leather with realism" (2026-12-31).
            Image("PropsBagWordmark")
                .resizable()
                .scaledToFit()
                .frame(height: 70)
                .accessibilityLabel("PropsBag")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // The badge is taller than the title area the system keeps under the top bar, which left 69 points of empty page
        // between the clock and the badge. The owner asked to "slide the logo up halfway the empty distance to the top":
        // the title gives up 35 points at its top, so it is drawn that much higher (beside the filters button, which is
        // on the other side) and everything under it follows.
        .padding(.top, -Self.brandLift)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// How far the badge and the name sit above where the system would put a large title: half of the empty space
    /// that was above the badge.
    private static let brandLift: CGFloat = 35
    /// How far the first row under the search box is pulled up: half of the gap the system leaves there.
    private static let searchLift: CGFloat = 9.5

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
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.edge, lineWidth: Theme.edgeWidth))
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
        .overlay(Capsule().strokeBorder(Theme.edge, lineWidth: Theme.edgeWidth))
    }

    /// Sort, direction and side: three pills.
    private var sortPills: some View {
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
        }
        .padding(.horizontal, 16)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 6) {
            // The sort names are spelled out ("Last 10 Games Hit Rate"), so on a narrow phone, or with the longest
            // side chosen, the three pills are wider than the screen: then the row slides sideways like the rows above it.
            ViewThatFits(in: .horizontal) {
                sortPills
                ScrollView(.horizontal, showsIndicators: false) { sortPills }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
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
            .padding(.horizontal, 16)
        }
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
                                .accentFill(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
