import SwiftUI

// MARK: - My picks
// One list where there used to be two. A pick is a starred prop: it is saved on the server with
// the account (the website calls the same list its watchlist) together with the side it was
// starred on. This tab shows the picks still to be played with their prices and what they come to
// as one parlay, and how past picks turned out.

/// A pick from the app's old, separate "My picks" list (the + button), as that list stored it on
/// this device. Read once so those picks can be starred instead.
struct LegacyPick: Decodable, Identifiable {
    let id: String
    let player: String
    let sport: String
    let stat: String
    let team: String
    let gameTime: Date?
    let line: Double?
    let side: Side

    /// The old id is the prop's own id (game, player, stat, line, game time) with the side added at the end.
    var parts: [String] { id.components(separatedBy: "\u{1}") }
    var propID: String { parts.dropLast().joined(separator: "\u{1}") }
    /// "Blake Thorne · Points, Over 0.5"
    var label: String { "\(player) · \(Fmt.prettyStat(stat)), \(side.label) \(Fmt.num(line))" }
}

/// The part of "My picks" that stays on this device: the stake used for the parlay sums, and
/// which book's price to follow for a pick when it is not simply the best one.
@MainActor
final class PickPrefs: ObservableObject {
    @Published var stake: Double = 10 {
        didSet { UserDefaults.standard.set(stake, forKey: stakeKey) }
    }
    /// prop id -> the book chosen for that pick
    @Published private(set) var books: [String: String] = [:] {
        didSet { UserDefaults.standard.set(books, forKey: booksKey) }
    }
    /// Upcoming picks left over from the old list, waiting to be starred or dropped.
    @Published private(set) var legacy: [LegacyPick] = []

    private let stakeKey = "props.slip.stake"
    private let booksKey = "props.picks.books"
    private let legacyKey = "props.slip.v1"

    init() {
        let defaults = UserDefaults.standard
        let saved = defaults.double(forKey: stakeKey)
        if saved > 0 { stake = saved }
        books = (defaults.dictionary(forKey: booksKey) as? [String: String]) ?? [:]
        if let data = defaults.data(forKey: legacyKey) {
            let old = (try? JSONDecoder().decode([LegacyPick].self, from: data)) ?? []
            // only games still to be played can be carried over; the old list kept no results
            legacy = old.filter { ($0.gameTime ?? .distantPast) > Date() && $0.line != nil && $0.parts.count == 6 }
            if legacy.isEmpty { defaults.removeObject(forKey: legacyKey) }
        }
    }

    func book(for id: String) -> String? { books[id] }
    func setBook(_ book: String, for id: String) { books[id] = book }

    /// Forgets the book choices of picks that are no longer starred.
    func keepOnly(_ ids: Set<String>) {
        let kept = books.filter { ids.contains($0.key) }
        if kept.count != books.count { books = kept }
    }

    /// Takes these picks off the old list, or all of them when none are named.
    /// Any that are left stay stored exactly as they were.
    func dropLegacy(_ ids: Set<String>? = nil) {
        let defaults = UserDefaults.standard
        legacy = ids.map { gone in legacy.filter { !gone.contains($0.id) } } ?? []
        guard !legacy.isEmpty,
              let data = defaults.data(forKey: legacyKey),
              let stored = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            defaults.removeObject(forKey: legacyKey)
            return
        }
        let left = Set(legacy.map(\.id))
        let kept = stored.filter { left.contains(($0["id"] as? String) ?? "") }
        if let out = try? JSONSerialization.data(withJSONObject: kept) { defaults.set(out, forKey: legacyKey) }
    }
}

@MainActor
final class MyPicksModel: ObservableObject {
    @Published private(set) var rows: [Prop] = []
    @Published private(set) var record = RecordResponse()
    @Published private(set) var loadedOnce = false

    /// Picks can be on either side, so the Under rates are always asked for.
    func load() async {
        defer { loadedOnce = true }
        if let r = try? await API.shared.props([("wl", "1"), ("side", "both"), ("limit", "500"), ("sort", "game_time"), ("dir", "asc")]) {
            var seen = Set<String>()
            rows = r.rows.filter { seen.insert($0.id).inserted }
        }
        if let r = try? await API.shared.watchRecord() { record = r }
    }

    func drop(_ p: Prop) { rows.removeAll { $0.id == p.id } }

    /// Removes a pick from the results record. Returns false if the server refused.
    func deleteRecord(_ item: RecordItem) async -> Bool {
        do {
            try await API.shared.setWatch(item.prop, side: item.side, on: false)
        } catch {
            return false
        }
        await load()
        return true
    }

    /// Stars the picks of the old list. Returns the ids of the ones that are now in My Picks;
    /// one the server did not take is left out, so it can be tried again.
    func adopt(_ old: [LegacyPick], starred: Set<String>) async -> Set<String> {
        var taken = Set<String>()
        for pick in old {
            // a prop that is starred already stays on the side it was starred on
            if starred.contains(pick.propID) { taken.insert(pick.id); continue }
            let parts = pick.parts
            guard parts.count == 6, let line = pick.line else { continue }
            do {
                try await API.shared.setWatch(game: parts[0], player: parts[1], stat: parts[2], line: line, gameTime: parts[4],
                                              sport: pick.sport, team: pick.team, side: pick.side)
                taken.insert(pick.id)
            } catch {
                continue
            }
        }
        await load()
        return taken
    }
}

struct MyPicksView: View {
    @EnvironmentObject private var board: BoardModel
    @EnvironmentObject private var ref: RefData
    @EnvironmentObject private var prefs: Prefs
    @EnvironmentObject private var picks: PickPrefs
    @StateObject private var model = MyPicksModel()
    @State private var view = "picks"
    @AppStorage("props.watch.group") private var grouping = "game"
    @State private var pendingDelete: RecordItem?
    @State private var stakeText = ""
    @State private var adopting = false
    /// How many old picks the server did not take on the last try.
    @State private var notAdopted = 0
    @State private var confirmDiscard = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    Picker("View", selection: $view) {
                        Text("Picks").tag("picks")
                        Text("Results").tag("results")
                    }
                    .pickerStyle(.segmented)
                    if view == "picks" { upcoming } else { results }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("My Picks")
            .refreshable {
                await board.loadWatch()
                await model.load()
            }
            .navigationDestination(for: Prop.self) { p in
                DetailView(row: p, side: board.pickSide(p), siblings: model.rows.filter { $0.player == p.player && $0.game == p.game })
            }
            .task(id: board.watch.count) {
                await model.load()
                picks.keepOnly(board.watch)
            }
            .onAppear { stakeText = Fmt.num(picks.stake) }
            .confirmationDialog("Delete this pick from your record?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let item = pendingDelete {
                        Task {
                            _ = await model.deleteRecord(item)
                            await board.loadWatch()
                        }
                    }
                    pendingDelete = nil
                }
                Button("Cancel", role: .cancel) { pendingDelete = nil }
            }
        }
    }

    private func empty(_ text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "star").font(.system(size: 26)).foregroundStyle(Theme.mute)
            Text(text).font(.system(size: 14)).foregroundStyle(Theme.mute).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(40)
    }

    // MARK: Picks

    private var groups: [(title: String, sub: String, rows: [Prop])] {
        var out: [(title: String, sub: String, rows: [Prop])] = []
        if grouping == "sport" {
            for (sport, list) in Dictionary(grouping: model.rows, by: \.sport).sorted(by: { $0.key < $1.key }) {
                out.append((Teams.sportName(sport), "\(list.count) pick\(list.count == 1 ? "" : "s")", list))
            }
        } else {
            for p in model.rows {
                if let i = out.firstIndex(where: { $0.title == p.game && $0.sub == Fmt.gameTime(p.gameTime) }) {
                    out[i].rows.append(p)
                } else {
                    out.append((p.game, Fmt.gameTime(p.gameTime), [p]))
                }
            }
        }
        return out
    }

    /// The price followed for a pick: the book the user chose, while it still quotes that side, else the best one.
    private func price(_ p: Prop) -> (book: String, odds: String)? {
        let side = board.pickSide(p)
        if let chosen = picks.book(for: p.id), let odds = p.prices.first(where: { $0.book == chosen })?.odds(side) {
            return (chosen, odds)
        }
        return p.priceInfo(side).map { ($0.book, $0.odds) }
    }

    @ViewBuilder
    private var upcoming: some View {
        if !picks.legacy.isEmpty { legacyCard }
        if !model.loadedOnce {
            ProgressView().padding(40)
        } else if model.rows.isEmpty {
            empty(board.watch.isEmpty ? "No picks yet.\nTap the star on any prop to add it here."
                                      : "None of your picks are on the board right now.")
        } else {
            Picker("Group by", selection: $grouping) {
                Text("By Game").tag("game")
                Text("By Sport").tag("sport")
            }
            .pickerStyle(.segmented)
            ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                VStack(alignment: .leading, spacing: 1) {
                    Text(g.title).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.text)
                    Text(g.sub).font(.system(size: 12)).foregroundStyle(Theme.mute)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
                ForEach(g.rows) { p in
                    NavigationLink(value: p) { pickCard(p) }.buttonStyle(.plain)
                }
            }
            totals
            Text("For tracking only. Props doesn't place bets, and prices can change before you bet. Books price same-game picks differently from the simple product shown here.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.mute)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func pickCard(_ p: Prop) -> some View {
        let side = board.pickSide(p)
        let followed = price(p)?.book
        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    Task {
                        await board.toggleWatch(p)
                        if !board.isWatched(p) { model.drop(p) }
                    }
                } label: {
                    Image(systemName: "star.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color(red: 0.1, green: 0.07, blue: 0))
                        .frame(width: 34, height: 34)
                        .background(Theme.star, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove from My Picks")
                PlayerBadge(name: p.player, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(p.name) · \(Fmt.prettyStat(p.stat))")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.8)
                    HStack(spacing: 4) {
                        Text(side.letter).font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.good)
                        Text(p.lineText).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                        LogoView(url: ref.logo(for: p), size: 14)
                        Text(p.team).font(.system(size: 12)).foregroundStyle(Theme.mute)
                    }
                }
                Spacer(minLength: 6)
                VStack(spacing: 2) {
                    Text("L10").font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.mute)
                    HitPill(value: p.rate("l10", side: side))
                }
            }
            if !p.prices.isEmpty {
                // every book's price for this side; the one the parlay below uses is marked, and a tap follows another
                HStack(spacing: 4) {
                    ForEach(p.prices) { bp in
                        let odds = bp.odds(side), on = bp.book == followed
                        Button {
                            picks.setBook(bp.book, for: p.id)
                        } label: {
                            VStack(spacing: 1) {
                                Text(Books.abbr(bp.book)).font(.system(size: 10)).foregroundStyle(Theme.mute)
                                Text(odds == nil ? "–" : prefs.price(odds))
                                    .font(.system(size: 13, weight: on ? .bold : .semibold)).monospacedDigit().foregroundStyle(Theme.text)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(on ? Theme.chip : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(odds == nil)
                        .accessibilityLabel("\(Books.name(bp.book)) \(odds == nil ? "has no price" : prefs.price(odds))")
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityHint(odds == nil || on ? "" : "Follows this book's price for the pick.")
                    }
                }
                .padding(.top, 6)
                .overlay(alignment: .top) { Rectangle().fill(Theme.fill).frame(height: 1) }
            }
        }
        .card()
    }

    // MARK: The picks as one parlay

    private var totals: some View {
        let odds = model.rows.map { price($0)?.odds }
        let decimals = odds.compactMap { Odds.decimal($0) }
        let parlay: Double? = !decimals.isEmpty && decimals.count == model.rows.count ? decimals.reduce(1, *) : nil
        let sameGame = Dictionary(grouping: model.rows, by: \.game).values.filter { $0.count > 1 }.count
        return VStack(spacing: 10) {
            CardTitle(text: model.rows.count == 1 ? "1 pick" : "\(model.rows.count) picks as one parlay")
            if let d = parlay {
                row(model.rows.count == 1 ? "Odds" : "Parlay Odds", "\(Odds.american(fromDecimal: d))  (\(String(format: "%.2f", d)))")
                row("Break-Even Chance", "\(Fmt.f1(100 / d))%")
                HStack {
                    Text("Stake").font(.system(size: 14)).foregroundStyle(Theme.text)
                    Spacer()
                    TextField("10", text: $stakeText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 100)
                        .onChange(of: stakeText) { _, new in
                            if let v = Double(new), v >= 0 { picks.stake = v }
                        }
                }
                row("Would Return", String(format: "%.2f", picks.stake * d), strong: true)
                row("Profit", String(format: "%.2f", picks.stake * (d - 1)))
            } else {
                Text("One of these picks has no price right now, so the parlay can't be worked out.")
                    .font(.system(size: 13)).foregroundStyle(Theme.mute)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if sameGame > 0 {
                Label("\(sameGame == 1 ? "One game has" : "\(sameGame) games have") more than one pick. Those results are related, so the real price will differ.", systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.mid)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .card()
    }

    private func row(_ label: String, _ value: String, strong: Bool = false) -> some View {
        HStack {
            Text(label).font(.system(size: 14)).foregroundStyle(Theme.text)
            Spacer()
            Text(value).font(.system(size: strong ? 17 : 14, weight: strong ? .bold : .semibold)).monospacedDigit().foregroundStyle(Theme.text)
        }
    }

    // MARK: Picks from the old list

    private var legacyCard: some View {
        let n = picks.legacy.count
        return VStack(alignment: .leading, spacing: 8) {
            CardTitle(text: "From your old My Picks list")
            Text("\(n == 1 ? "One pick" : "\(n) picks") you added with the + button \(n == 1 ? "is" : "are") still on this phone. Watchlist and My Picks are one list now, so star \(n == 1 ? "it" : "them") to keep \(n == 1 ? "it" : "them") here.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.text)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(picks.legacy.prefix(5)) { pick in
                    Text(pick.label).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.8)
                }
                if n > 5 {
                    Text("and \(n - 5) more").font(.system(size: 13)).foregroundStyle(Theme.mute)
                }
            }
            if notAdopted > 0 {
                // the picks that were taken have left the list, so the ones still shown are the ones that failed
                Text("\(n == 1 ? "It" : "They") couldn't be starred. Check your connection and try again.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.bad)
            }
            HStack(spacing: 10) {
                Button {
                    adopting = true
                    Task {
                        let old = picks.legacy
                        let taken = await model.adopt(old, starred: board.watch)
                        await board.loadWatch()
                        picks.dropLegacy(taken)
                        notAdopted = old.count - taken.count
                        adopting = false
                    }
                } label: {
                    Text(adopting ? "Starring…" : n == 1 ? "Star It" : "Star Them")
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .foregroundStyle(Theme.onAccent)
                        .background(Theme.accent, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(adopting)
                Button("Discard") { confirmDiscard = true }
                    .font(.system(size: 14))
                    .disabled(adopting)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .confirmationDialog(n == 1 ? "Discard this pick?" : "Discard these \(n) picks?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) {
                picks.dropLegacy()
                notAdopted = 0
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(n == 1 ? "It was" : "They were") only saved on this phone, so \(n == 1 ? "it" : "they") can't be brought back.")
        }
    }

    // MARK: Results

    private func count(_ key: String) -> Int { Int(model.record.summary[key] ?? 0) }

    private static let resultLabels = ["hit": "Hit", "miss": "Missed", "push": "Push", "dnp": "Didn't Play", "pending": "Pending"]

    @ViewBuilder
    private var results: some View {
        if !model.loadedOnce {
            ProgressView().padding(40)
        } else if model.record.items.isEmpty {
            empty("No results yet.\nStar a prop. After the game, whether it hit shows up here.")
        } else {
            let hit = count("hit"), miss = count("miss")
            HStack(spacing: 8) {
                summary("\(hit)", "Hit", Theme.good)
                summary("\(miss)", "Missed", Theme.bad)
                summary(hit + miss > 0 ? "\(Int((100 * Double(hit) / Double(hit + miss)).rounded()))%" : "–", "Hit Rate", Theme.text)
                summary("\(count("pending"))", "Pending", Theme.text)
            }
            ForEach(model.record.items) { item in
                resultRow(item)
            }
        }
    }

    private func summary(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(size: 22, weight: .bold)).monospacedDigit().foregroundStyle(color)
            Text(label).font(.system(size: 11)).foregroundStyle(Theme.mute)
        }
        .frame(maxWidth: .infinity)
        .card(10)
    }

    private func resultRow(_ item: RecordItem) -> some View {
        let p = item.prop
        let tone: Color = item.result == "hit" ? Theme.good : item.result == "miss" ? Theme.bad : item.result == "push" ? Theme.mid : Theme.mute
        let noteText: String
        switch item.result {
        case "hit", "miss", "push":
            noteText = "Actual \(Fmt.num(item.actual)) vs \(item.side.letter) \(p.lineText)"
        case "dnp":
            noteText = "\(item.side.letter) \(p.lineText) · no stats found (didn't play?)"
        default:
            let future = (p.gameTime ?? .distantPast) > Date()
            noteText = "\(item.side.letter) \(p.lineText) · \(future ? "game " + Fmt.gameTime(p.gameTime) : "waiting for the stats update")"
        }
        return HStack(spacing: 10) {
            PlayerBadge(name: p.player, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(p.name)  \(p.team)").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                Text("\(Fmt.prettyStat(p.stat)) · \(Fmt.weekday(p.gameTime))").font(.system(size: 12)).foregroundStyle(Theme.mute).lineLimit(1)
                Text(noteText).font(.system(size: 12)).foregroundStyle(Theme.text)
            }
            Spacer(minLength: 6)
            Text(MyPicksView.resultLabels[item.result] ?? item.result.capitalized)
                .font(.system(size: 12, weight: .bold))
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .foregroundStyle(tone)
                .background(tone.opacity(0.16), in: Capsule())
            Button {
                pendingDelete = item
            } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.mute).frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete from record")
        }
        .card(10)
    }
}
