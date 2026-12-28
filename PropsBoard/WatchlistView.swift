import SwiftUI

@MainActor
final class WatchlistModel: ObservableObject {
    @Published private(set) var rows: [Prop] = []
    @Published private(set) var record = RecordResponse()
    @Published private(set) var loading = false
    @Published private(set) var loadedOnce = false

    /// `side` is the board's side setting, so the server sends Under rates when they'll be shown.
    func load(side: String = "over") async {
        loading = true
        defer { loading = false; loadedOnce = true }
        if let r = try? await API.shared.props([("wl", "1"), ("side", side), ("limit", "500"), ("sort", "game_time"), ("dir", "asc")]) {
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
}

/// The starred props, kept on the server with your account (the same list as the website's
/// watchlist), plus how past picks turned out.
struct WatchlistView: View {
    @EnvironmentObject private var board: BoardModel
    @EnvironmentObject private var ref: RefData
    @EnvironmentObject private var prefs: Prefs
    @StateObject private var model = WatchlistModel()
    @State private var view = "picks"
    @AppStorage("props.watch.group") private var grouping = "game"
    @State private var pendingDelete: RecordItem?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    Picker("View", selection: $view) {
                        Text("Picks").tag("picks")
                        Text("Results").tag("results")
                    }
                    .pickerStyle(.segmented)
                    if view == "picks" { picks } else { results }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Watchlist")
            .refreshable {
                await model.load(side: board.filters.sideMode)
                await board.loadWatch()
            }
            .navigationDestination(for: Prop.self) { p in
                DetailView(row: p, side: board.filters.side(for: p), siblings: model.rows.filter { $0.player == p.player && $0.game == p.game })
            }
            .task(id: "\(board.watch.count)|\(board.filters.sideMode)") { await model.load(side: board.filters.sideMode) }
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

    @ViewBuilder
    private var picks: some View {
        if !model.loadedOnce {
            ProgressView().padding(40)
        } else if model.rows.isEmpty {
            empty(board.watch.isEmpty ? "Nothing starred yet.\nTap the star on any prop to add it here."
                                      : "None of your starred props are on the board right now.")
        } else {
            Picker("Group by", selection: $grouping) {
                Text("By game").tag("game")
                Text("By sport").tag("sport")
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
        }
    }

    private func pickCard(_ p: Prop) -> some View {
        let side = board.filters.side(for: p)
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
                .accessibilityLabel("Remove from watchlist")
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
                HStack(spacing: 0) {
                    ForEach(p.prices) { bp in
                        VStack(spacing: 1) {
                            Text(Books.abbr(bp.book)).font(.system(size: 10)).foregroundStyle(Theme.mute)
                            Text(bp.odds(side) == nil ? "–" : prefs.price(bp.odds(side)))
                                .font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.text)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 8)
                .overlay(alignment: .top) { Rectangle().fill(Theme.fill).frame(height: 1) }
            }
        }
        .card()
    }

    // MARK: Results

    private func count(_ key: String) -> Int { Int(model.record.summary[key] ?? 0) }

    private static let resultLabels = ["hit": "Hit", "miss": "Missed", "push": "Push", "dnp": "Didn't play", "pending": "Pending"]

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
                summary(hit + miss > 0 ? "\(Int((100 * Double(hit) / Double(hit + miss)).rounded()))%" : "–", "Hit rate", Theme.text)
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
            Text(WatchlistView.resultLabels[item.result] ?? item.result.capitalized)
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
