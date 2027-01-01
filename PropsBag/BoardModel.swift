import Foundation

struct GameCard: Identifiable, Hashable {
    let game: String
    let time: Date?
    let away: String
    let home: String
    /// full team names from the game title, used to find college logos
    var awayName = ""
    var homeName = ""
    var id: String { game + "|" + (time.map { String($0.timeIntervalSince1970) } ?? "") }
}

struct SortOption: Identifiable, Hashable {
    let key: String
    let label: String
    var id: String { key }
}

/// State of the main board: filters, sort, the loaded props, the games strip, the watchlist stars.
@MainActor
final class BoardModel: ObservableObject {
    @Published private(set) var meta = Meta()
    @Published var filters = FilterState() {
        didSet { if filters != oldValue { scheduleLoad() } }
    }
    @Published var sort = "hit_l10" {
        didSet { if sort != oldValue { scheduleLoad(delay: 0) } }
    }
    @Published var dir = "desc" {
        didSet { if dir != oldValue { scheduleLoad(delay: 0) } }
    }
    @Published private(set) var rows: [Prop] = []
    @Published private(set) var total = 0
    @Published private(set) var loading = false
    @Published private(set) var errorText: String?
    @Published private(set) var games: [GameCard] = []
    @Published private(set) var watch = Set<String>()
    /// prop id -> the side each starred pick was saved on
    @Published private(set) var watchSides: [String: Side] = [:]
    @Published private(set) var groupPicks: [String: GroupPick] = [:]
    @Published private(set) var presets: [Preset] = []
    @Published var presetName = ""
    /// A sentence to show when the server refused a star change (a pick whose game has started is locked in).
    @Published var starNotice: String?
    /// prop id -> why a starred pick is not on the leaderboard ("late" or "unlisted"), kept on this device
    @Published private(set) var notCounted: [String: String] = (UserDefaults.standard.dictionary(forKey: "props.pick.notcounted") as? [String: String]) ?? [:] {
        didSet { UserDefaults.standard.set(notCounted, forKey: "props.pick.notcounted") }
    }

    static let sortOptions = [
        // the windows are spelled out here: the owner asked for "last 10, last 20, last 5 games" in full (2026-12-31)
        SortOption(key: "hit_l10", label: "Last 10 Games Hit Rate"), SortOption(key: "hit_l5", label: "Last 5 Games Hit Rate"),
        SortOption(key: "hit_l20", label: "Last 20 Games Hit Rate"), SortOption(key: "hit_season", label: "Season Hit Rate"),
        SortOption(key: "hit_h2h", label: "H2H Hit Rate"), SortOption(key: "edge", label: "Edge"),
        SortOption(key: "gap", label: "Best Price Gap"), SortOption(key: "form", label: "Recent Form"),
        SortOption(key: "dvp", label: "Matchup (DvP)"), SortOption(key: "line", label: "Line"),
        SortOption(key: "player", label: "Player"), SortOption(key: "game_time", label: "Game Time"),
    ]
    /// Sorts the server doesn't offer: the app loads by L10 and reorders what came back.
    static let clientSorts: Set<String> = ["edge", "gap", "form", "dvp"]

    private var loadTask: Task<Void, Never>?
    private var seq = 0
    private var booted = false
    private var gamesSport: String?
    private let storeKey = "props.board.v1"

    var sortLabel: String { BoardModel.sortOptions.first { $0.key == sort }?.label ?? "Sort" }

    /// What the status line says when it isn't the count: that the first load is under way, or an
    /// error from a refresh. An error with nothing listed is shown in the list's place instead.
    var statusNote: String? {
        if let e = errorText { return rows.isEmpty ? nil : e }
        if loading && rows.isEmpty { return "Loading…" }
        return nil
    }

    /// How many props are on screen.
    var shownCount: Int { rows.count }

    /// The words after that number: "of 963 props shown". The total is what the board has for the
    /// sport and the filters the server applies, so it can be more than what is on screen: the
    /// app loads 500 at most, and a few filters (see `FilterState.passes`) are applied here.
    var countTail: String {
        let all = max(total, rows.count)
        return "of \(all) \(all == 1 ? "prop" : "props") shown"
    }

    /// Why the list is empty, for the message that takes the list's place.
    var emptyReason: String {
        let typed = filters.search.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty {
            return filters.narrowsBesidesSearch ? "Nothing matches “\(typed)” with your filters." : "Nothing matches “\(typed)”."
        }
        if filters.narrowsBesidesSearch { return "No props match your filters." }
        if !filters.sport.isEmpty { return "No \(Teams.sportName(filters.sport)) props on the board right now." }
        return "No props on the board right now."
    }

    /// Whether Reset Filters would change what is listed.
    var canReset: Bool { filters.narrows }

    /// Sports the board has lines for right now, in the web board's tab order.
    var sportTabs: [String] {
        let have = meta.sports
        return Teams.tabOrder.filter { have.contains($0) } + have.filter { !Teams.tabOrder.contains($0) }.sorted()
    }

    var statTabs: [String] {
        let list: [String]
        if filters.sport.isEmpty {
            list = Array(Set(meta.statsBySport.values.flatMap { $0 }))
        } else {
            list = meta.statsBySport[filters.sport] ?? []
        }
        return list.sorted {
            let a = Fmt.statSortKey($0, sport: filters.sport), b = Fmt.statSortKey($1, sport: filters.sport)
            return a != b ? a < b : Fmt.prettyStat($0) < Fmt.prettyStat($1)
        }
    }

    var teamOptions: [String] {
        if filters.sport.isEmpty { return Array(Set(Teams.lists.values.flatMap { $0 })).sorted() }
        return Teams.lists[filters.sport] ?? []
    }

    var positionOptions: [String] { Teams.positions[filters.sport] ?? [] }

    /// Days with games, as (yyyy-MM-dd, label) in the device's time zone.
    var dayOptions: [(value: String, label: String)] {
        let cal = Calendar.current
        let key = DateFormatter()
        key.dateFormat = "yyyy-MM-dd"
        let label = DateFormatter()
        label.locale = Locale(identifier: "en_US")
        label.dateFormat = "EEE, MMM d"
        var seen = Set<String>()
        var out: [(value: String, label: String)] = []
        for d in meta.gameTimes.sorted() {
            let k = key.string(from: d)
            guard seen.insert(k).inserted else { continue }
            var l = label.string(from: d)
            if cal.isDateInToday(d) { l += " (today)" } else if cal.isDateInTomorrow(d) { l += " (tomorrow)" }
            out.append((k, l))
        }
        return out
    }

    // MARK: Start-up

    func boot() async {
        guard !booted else { return }
        restore()          // before `booted`, so restoring the last view doesn't queue a load of its own
        booted = true
        await loadMeta()
        await loadWatch()
        await load()
        await refreshSide()
        await loadPresets()
        await RefData.shared.ensureLogos()
    }

    /// Clears everything when the user logs out, so the next account starts clean.
    func resetForLogout() {
        loadTask?.cancel()
        seq += 1
        booted = false
        rows = []; total = 0; games = []; watch = []; watchSides = [:]; groupPicks = [:]; presets = []
        gamesSport = nil
        errorText = nil
    }

    private func loadMeta() async {
        guard let m = try? await API.shared.meta() else { return }
        meta = m
        var f = filters
        if !f.sport.isEmpty && !m.sports.contains(f.sport) { f.sport = "" }
        if !f.stat.isEmpty && !statTabs.contains(f.stat) { f.stat = "" }
        if f != filters { filters = f }
    }

    // MARK: Loading props

    private func scheduleLoad(delay: UInt64 = 250_000_000) {
        guard booted else { return }
        save()
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
            if Task.isCancelled { return }
            await self?.load()
            await self?.refreshSide()
        }
    }

    func reload() async {
        await load()
        await refreshSide()
        await loadWatch()
    }

    func load() async {
        seq += 1
        let mine = seq
        loading = true
        defer { if mine == seq { loading = false } }
        let local = BoardModel.clientSorts.contains(sort)
        let query = filters.query(sort: local ? "hit_l10" : sort, dir: local ? "desc" : dir)
        do {
            let r = try await API.shared.props(query)
            guard mine == seq else { return }
            if let e = r.error {
                errorText = e
                return
            }
            var seen = Set<String>()
            var list = r.rows.filter { seen.insert($0.id).inserted }.filter { filters.passes($0) }
            if local {
                list = sorted(list)
            } else if filters.sideMode != "over", sort.hasPrefix("hit_") {
                list = sortedByShownRate(list)
            }
            rows = list
            total = r.total
            errorText = nil
        } catch is CancellationError {
        } catch APIError.unauthorized {
        } catch {
            guard mine == seq else { return }
            errorText = error.localizedDescription
        }
    }

    /// With Under or "stronger side" on, the rate on screen isn't the Over rate the sort key names.
    /// Reordering what came back by the rate actually shown keeps the list in the order it claims,
    /// whichever way the server sorted it.
    private func sortedByShownRate(_ list: [Prop]) -> [Prop] {
        let window = String(sort.dropFirst(4))
        let asc = dir == "asc"
        let keyed = list.enumerated().map { (i: $0.offset, p: $0.element, v: $0.element.rate(window, side: filters.side(for: $0.element))) }
        return keyed.sorted { a, b in
            switch (a.v, b.v) {
            case let (x?, y?): return x != y ? (asc ? x < y : x > y) : a.i < b.i
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.i < b.i
            }
        }.map(\.p)
    }

    private func sorted(_ list: [Prop]) -> [Prop] {
        func value(_ p: Prop) -> Double? {
            let side = filters.side(for: p)
            switch sort {
            case "edge": return p.edge(side)
            case "gap": return p.priceInfo(side)?.gap
            case "form": return p.formZ(side)
            case "dvp": return RefData.shared.matchup(for: p).map { Double($0.rank) / Double(max($0.count, 1)) }
            default: return nil
            }
        }
        let keyed = list.map { (p: $0, v: value($0)) }
        let asc = dir == "asc"
        return keyed.sorted { a, b in
            switch (a.v, b.v) {
            case let (x?, y?): return asc ? x < y : x > y
            case (_?, nil): return true
            default: return false
            }
        }.map(\.p)
    }

    /// Everything that hangs off the chosen sport: the games strip, group picks, defence tables.
    private func refreshSide() async {
        let sport = filters.sport
        if gamesSport != sport {
            gamesSport = sport
            games = sport.isEmpty ? [] : BoardModel.cards(from: (try? await API.shared.games(sport: sport)) ?? [], sport: sport)
            if filters.sport != sport { return }
        }
        if let picks = try? await API.shared.groupPicks(sport: sport) { groupPicks = picks }
        let before = RefData.shared.gradeTablesLoaded
        for s in Set(rows.map(\.sport)) { await RefData.shared.ensureDvP(s) }
        if rows.contains(where: { Soccer.isSport($0.sport) }) { await RefData.shared.ensureSoccer() }
        if sort == "dvp", RefData.shared.gradeTablesLoaded != before { rows = sorted(rows) }
    }

    // MARK: Filter helpers

    func setSport(_ sport: String) {
        guard sport != filters.sport else { return }
        var f = filters
        f.sport = sport
        f.game = ""
        let stats = sport.isEmpty ? Set(meta.statsBySport.values.flatMap { $0 }) : Set(meta.statsBySport[sport] ?? [])
        if !stats.contains(f.stat) { f.stat = "" }
        if !(Teams.positions[sport] ?? []).contains(f.pos) { f.pos = "" }
        if !sport.isEmpty, !(Teams.lists[sport] ?? []).contains(f.team) { f.team = "" }
        filters = f
    }

    func toggleGame(_ game: String) {
        filters.game = filters.game == game ? "" : game
    }

    func resetFilters() {
        var f = FilterState()
        f.sport = filters.sport
        presetName = ""
        sort = "hit_l10"
        dir = "desc"
        filters = f
    }

    // MARK: Watchlist

    func loadWatch() async {
        if let r = try? await API.shared.watchlist() {
            watch = Set(r.items.map(\.id))
            watchSides = r.sides
            let kept = notCounted.filter { watch.contains($0.key) }
            if kept.count != notCounted.count { notCounted = kept }
        }
    }

    func isWatched(_ p: Prop) -> Bool { watch.contains(p.id) }

    /// The side a starred pick was saved on; for anything else, the side the board is showing.
    func pickSide(_ p: Prop) -> Side { watchSides[p.id] ?? filters.side(for: p) }

    /// Stars or unstars a prop. A star is a pick: it is saved with the side on screen (`side`,
    /// or the board's own side setting when none is given).
    func toggleWatch(_ p: Prop, side: Side? = nil) async {
        let on = !watch.contains(p.id)
        _ = await setStar(p, on: on, side: side, price: nil)
    }

    /// Stars a prop with a price the person typed. Returns a sentence when it did not work.
    func starWithPrice(_ p: Prop, side: Side, price: String) async -> String? {
        await setStar(p, on: true, side: side, price: price)
    }

    /// Returns a sentence when the server refused the change, else nil.
    private func setStar(_ p: Prop, on: Bool, side: Side?, price: String?) async -> String? {
        let chosen = side ?? filters.side(for: p), before = watchSides[p.id], was = watch.contains(p.id)
        starNotice = nil
        if on { watch.insert(p.id); watchSides[p.id] = chosen } else { watch.remove(p.id); watchSides[p.id] = nil }
        do {
            let answer = try await API.shared.setWatch(p, side: chosen, on: on, price: price)
            if on {
                if let answer, answer.counted == false { notCounted[p.id] = answer.why ?? "unlisted" } else { notCounted[p.id] = nil }
            } else {
                notCounted[p.id] = nil
            }
        } catch {
            if was { watch.insert(p.id) } else { watch.remove(p.id) }
            watchSides[p.id] = before
            let text = LB.isLockedIn(error) ? LB.lockedIn : (error as? APIError).flatMap { e -> String? in
                if case .http(400, "price"?) = e { return LB.sentence(e) }
                return nil
            }
            if let text, price == nil { starNotice = text }
            return text ?? "The pick could not be saved. Try again."
        }
        if let picks = try? await API.shared.groupPicks(sport: filters.sport) { groupPicks = picks }
        if filters.watchOnly && !on { await load() }
        return nil
    }

    // MARK: Saved filter sets

    func loadPresets() async {
        if let items = try? await API.shared.presets() {
            presets = items
            if !items.contains(where: { $0.name == presetName }) { presetName = "" }
        }
    }

    func applyPreset(_ name: String) {
        presetName = name
        guard let p = presets.first(where: { $0.name == name }) else { return }
        var f = filters
        guard let order = f.apply(preset: p.data) else { return }
        sort = order.sort
        dir = order.dir
        filters = f
    }

    /// Returns an error message, or nil when saved.
    func savePreset(_ name: String) async -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return "Give the filter set a name." }
        do {
            try await API.shared.savePreset(name: trimmed, data: filters.presetData(sort: sort, dir: dir))
        } catch {
            return error.localizedDescription
        }
        presetName = trimmed
        await loadPresets()
        return nil
    }

    func deletePreset(_ name: String) async {
        try? await API.shared.deletePreset(name: name)
        if presetName == name { presetName = "" }
        await loadPresets()
    }

    // MARK: Remembering the last view

    private struct Saved: Codable {
        var sport: String
        var sort: String
        var dir: String
        var sideMode: String
        var window: String
    }

    private func save() {
        let s = Saved(sport: filters.sport, sort: sort, dir: dir, sideMode: filters.sideMode, window: filters.window)
        if let data = try? JSONEncoder().encode(s) { UserDefaults.standard.set(data, forKey: storeKey) }
    }

    private func restore() {
        guard let data = UserDefaults.standard.data(forKey: storeKey),
              let s = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        var f = filters
        f.sport = s.sport
        f.sideMode = ["over", "under", "both", "ou"].contains(s.sideMode) ? s.sideMode : "over"
        f.window = FilterState.windows.contains(s.window) ? s.window : "l10"
        filters = f
        if BoardModel.sortOptions.contains(where: { $0.key == s.sort }) { sort = s.sort }
        dir = s.dir == "asc" ? "asc" : "desc"
    }

    // MARK: Games strip

    /// The API lists one row per team per game; this folds them into one card per game and works
    /// out which abbreviation is the visitor and which the home side.
    static func cards(from entries: [GameEntry], sport: String) -> [GameCard] {
        var order: [String] = []
        var byKey: [String: (game: String, time: Date?, abbrs: [String])] = [:]
        for e in entries {
            let k = e.game + "|" + (e.gameTime.map { String($0.timeIntervalSince1970) } ?? "")
            if byKey[k] == nil {
                byKey[k] = (e.game, e.gameTime, [])
                order.append(k)
            }
            if !e.team.isEmpty, !(byKey[k]?.abbrs.contains(e.team) ?? true) { byKey[k]?.abbrs.append(e.team) }
        }
        return order.compactMap { byKey[$0] }
            .sorted { ($0.time ?? .distantFuture) < ($1.time ?? .distantFuture) }
            .map { g in
                let sides = assign(game: g.game, abbrs: g.abbrs, sport: sport)
                let names = g.game.components(separatedBy: " @ ").map { $0.trimmingCharacters(in: .whitespaces) }
                return GameCard(game: g.game, time: g.time, away: sides.away, home: sides.home,
                                awayName: names.first ?? "", homeName: names.count > 1 ? names[1] : "")
            }
    }

    static func assign(game: String, abbrs: [String], sport: String) -> (away: String, home: String) {
        let parts = game.components(separatedBy: " @ ").map { $0.trimmingCharacters(in: .whitespaces) }
        let aw = parts.first ?? "", hm = parts.count > 1 ? parts[1] : ""
        if sport == "NBA", let a = Teams.nbaNick[Fmt.lastToken(aw)], let b = Teams.nbaNick[Fmt.lastToken(hm)] {
            return (a, b)
        }
        func isSubsequence(_ ab: String, _ name: String) -> Bool {
            var rest = Substring(ab)
            for ch in name.uppercased() where ch.isLetter {
                if let f = rest.first, f == ch { rest = rest.dropFirst() }
            }
            return rest.isEmpty
        }
        func score(_ ab: String, _ name: String) -> Int {
            guard !ab.isEmpty, !name.isEmpty else { return 0 }
            let upper = name.uppercased()
            var s = isSubsequence(ab, name) ? 2 : 0
            if ab.first == upper.first { s += 1 }
            if upper.contains(ab) { s += 3 }
            return s
        }
        // A side with no props has no abbreviation from the API. Pro team names end in the nickname
        // ("Detroit Lions"), college names start with the school ("Cornell Big Red").
        func fallback(_ name: String) -> String {
            let words = name.split(separator: " ")
            if sport == "NCAAB" || sport == "WNCAAB" { return String((words.first ?? "").prefix(4)).uppercased() }
            return String((words.last ?? "").prefix(3)).uppercased()
        }
        var a = "", h = ""
        if abbrs.count > 1 {
            if score(abbrs[0], aw) + score(abbrs[1], hm) >= score(abbrs[1], aw) + score(abbrs[0], hm) {
                a = abbrs[0]; h = abbrs[1]
            } else {
                a = abbrs[1]; h = abbrs[0]
            }
        } else if let only = abbrs.first {
            if score(only, aw) >= score(only, hm) { a = only } else { h = only }
        }
        return (a.isEmpty ? fallback(aw) : a, h.isEmpty ? fallback(hm) : h)
    }
}
