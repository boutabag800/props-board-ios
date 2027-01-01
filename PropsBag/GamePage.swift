import SwiftUI

// MARK: - The game page
// Opens from a tap on a bar of the player card's game chart. Pushed onto the card's navigation
// stack, so the system back button is the way out. Top to bottom: the player's games as a strip of
// score chips, who played and how it ended, the stat that is picked as a running total by minute,
// the picker, the summary, one tile per stat, and the box score.

@MainActor
final class GamePageModel: ObservableObject {
    enum Phase: Equatable { case loading, failed(String), ready }

    let args: GamePageArgs
    /// Set when the page was opened by a game's id alone (a Past Games chip): it belongs to no player, so it shows
    /// the game and both box scores, with no line of a player's own and no stat to pick.
    let gameID: String?
    @Published private(set) var phase = Phase.loading
    @Published private(set) var player: GamePlayerTable?
    @Published private(set) var game: GameInfo?
    @Published private(set) var reloading = false
    /// the stat key of the section on screen
    @Published var selected = ""
    private let defs: [String: GameStatDef]
    private var token = 0

    init(args: GamePageArgs) {
        self.args = args
        gameID = nil
        defs = GameStats.defs(args.sport)
    }

    /// A game found by its id, with no player of its own.
    init(sport: String, gameID: String) {
        args = GamePageArgs(sport: sport, player: "", displayName: "", team: "", date: "", opp: "", ha: "", window: "cur",
                            newer: 0, stat: "", line: nil, lines: [:], info: InfoRef(key: "gamePage", ctx: InfoContext()))
        self.gameID = gameID
        defs = GameStats.defs(sport)
    }

    var playerless: Bool { gameID != nil }

    // MARK: Loading

    func load() async {
        token += 1
        let mine = token
        phase = .loading
        do {
            let r: GameResponse
            if let gameID { r = try await API.shared.game(sport: args.sport, id: gameID) } else { r = try await API.shared.game(args) }
            guard mine == token else { return }
            player = r.player
            game = r.game
            phase = .ready
            pickStat(preferOpened: true)
        } catch is CancellationError {
            return
        } catch {
            guard mine == token else { return }
            phase = .failed((error as? LocalizedError)?.errorDescription ?? "Couldn't load this game.")
        }
    }

    /// Another game from the strip, for the same player.
    func open(_ id: String) async {
        guard id != game?.id, !reloading else { return }
        token += 1
        let mine = token
        reloading = true
        defer { if mine == token { reloading = false } }
        if let r = try? await API.shared.game(sport: args.sport, id: id), mine == token, let g = r.game {
            game = g
            pickStat(preferOpened: false)
        }
    }

    private func pickStat(preferOpened: Bool) {
        let list = pickerKeys
        if preferOpened, let k = openedKey, list.contains(k) { selected = k; return }
        if !list.contains(selected) { selected = list.first ?? "" }
    }

    // MARK: What the player did

    var playerID: String { player?.id ?? "" }
    var me: GamePlayerLine? { game?.players[playerID] }
    var pos: String { me?.pos.isEmpty == false ? me!.pos : (player?.pos ?? "") }
    var openedKey: String? { GameStats.key(sport: args.sport, board: args.stat) }

    /// "a" or "h": the side the player's team was on, even when he did not play.
    var mySide: String? {
        if let s = me?.side, !s.isEmpty { return s }
        guard let g = game else { return nil }
        for t in [player?.team ?? "", args.team] where !t.isEmpty {
            if Self.same(t, g.away.ab, args.sport) { return "a" }
            if Self.same(t, g.home.ab, args.sport) { return "h" }
        }
        return nil
    }

    static func same(_ a: String, _ b: String, _ sport: String) -> Bool {
        let x = a.uppercased(), y = b.uppercased()
        if x == y || Teams.dataKey(x) == Teams.dataKey(y) { return true }
        return Teams.teamAliases(x, sport: sport).contains(y) || Teams.teamAliases(y, sport: sport).contains(x)
    }

    var myTeam: GameSide? { mySide.map { $0 == "a" ? game!.away : game!.home } }
    var theirTeam: GameSide? { mySide.map { $0 == "a" ? game!.home : game!.away } }

    // MARK: Values

    func def(_ key: String) -> GameStatDef? { defs[key] }

    /// minute 0 ... mins: the running total after each minute, from the flat pairs of the answer
    private func expand(_ pairs: [Double], _ mins: Int) -> [Double] {
        var out = [Double](repeating: 0, count: mins + 1)
        var value = 0.0, j = 0
        for m in 0...mins {
            while j + 1 < pairs.count, pairs[j] <= Double(m) { value = pairs[j + 1]; j += 2 }
            out[m] = value
        }
        return out
    }

    private func add(_ arrays: [[Double]]) -> [Double] {
        let n = arrays.map(\.count).max() ?? 0
        return (0..<n).map { i in arrays.reduce(0) { $0 + ($1.isEmpty ? 0 : $1[min(i, $1.count - 1)]) } }
    }

    func value(_ key: String) -> Double? {
        guard let d = defs[key], let me else { return nil }
        if !d.parts.isEmpty {
            let v = d.parts.map { value($0) }
            return v.contains { $0 == nil } ? nil : v.reduce(0) { $0 + ($1 ?? 0) }
        }
        return me.st[key]
    }

    func series(_ key: String) -> [Double]? {
        guard let d = defs[key], let me, let g = game, g.mins > 0 else { return nil }
        if !d.parts.isEmpty {
            let s = d.parts.map { series($0) }
            return s.contains { $0 == nil } ? nil : add(s.compactMap { $0 })
        }
        return me.ser[key].map { expand($0, g.mins) }
    }

    func average(_ key: String) -> Double? {
        guard let d = defs[key] else { return nil }
        if !d.parts.isEmpty {
            let v = d.parts.map { average($0) }
            return v.contains { $0 == nil } ? nil : v.reduce(0) { $0 + ($1 ?? 0) }
        }
        return player?.avg[key]
    }

    func pace(_ key: String) -> [Double]? {
        guard let d = defs[key] else { return nil }
        if !d.parts.isEmpty {
            let p = d.parts.map { pace($0) }
            return p.contains { $0 == nil } ? nil : add(p.compactMap { $0 })
        }
        return player?.pace[key]
    }

    func line(_ key: String) -> Double? { defs[key].flatMap { args.lineFor($0) } }

    func chartable(_ key: String) -> Bool { value(key) != nil && series(key) != nil }

    func text(_ key: String, _ v: Double) -> String {
        defs[key]?.minutes == true ? GameStats.minutes(v) : Fmt.num(v)
    }

    func averageText(_ key: String) -> String { average(key).map { Fmt.f1($0) } ?? "–" }

    /// The picker: the sport's list, with the stat of the prop that was opened taking the last place
    /// when it is not in it. A stat with nothing to chart is left out.
    var pickerKeys: [String] {
        guard me != nil else { return [] }
        var list = GameStats.picker(sport: args.sport, pos: pos)
        if let k = openedKey, chartable(k), !list.contains(k), !list.isEmpty { list[list.count - 1] = k }
        return list.filter { chartable($0) }
    }

    var tileKeys: [String] {
        guard me != nil else { return [] }
        let list = GameStats.tiles(sport: args.sport, pos: pos, hasLine: { k in self.line(k) != nil }, opened: openedKey)
        return list.filter { value($0) != nil }
    }

    // MARK: The chart

    func periodLabels(_ per: [Int]) -> [String] {
        let regulation = args.sport == "NHL" ? 3 : 4
        let prefix = args.sport == "NHL" ? "P" : "Q"
        return per.indices.map { i in
            if i < regulation { return "\(prefix)\(i + 1)" }
            return i == regulation ? "OT" : "OT\(i - regulation + 1)"
        }
    }

    func chart(_ key: String) -> GameChartData? {
        guard let g = game, let s = series(key), let d = defs[key] else { return nil }
        let l = line(key)
        let final = value(key) ?? s.last ?? 0
        let color: Color = l.map { final > $0 ? Theme.good : final < $0 ? Theme.bad : Theme.text } ?? Theme.text
        var parts = ["Running total of \(d.title) by game minute.", "This game \(text(key, final))."]
        if let a = average(key) { parts.append("Season average \(Fmt.f1(a)).") }
        if let l { parts.append("Line \(Fmt.num(l)).") }
        return GameChartData(mins: g.mins, per: g.per, labels: periodLabels(g.per), series: s, pace: pace(key),
                             line: l, color: color, summary: parts.joined(separator: " "))
    }

    // MARK: The header

    /// "W 5-3 @ NJD" and how it ended
    var result: (won: String, rest: String)? {
        guard let g = game, let mine = myTeam, let other = theirTeam else { return nil }
        let w = mine.score > other.score ? "W" : mine.score < other.score ? "L" : "T"
        var rest = " \(mine.score)-\(other.score) \(mySide == "a" ? "@" : "vs") \(other.ab)"
        if g.end == "OT" || g.end == "SO" { rest += " (\(g.end))" }
        return (w, rest)
    }

    private static let dateFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = Fmt.central
        f.dateFormat = "EEE, MMM d, yyyy, h:mm a"
        return f
    }()

    var dateLine: String {
        guard let t = game?.time else { return "" }
        return Self.dateFormat.string(from: t) + " CT"
    }
}

// MARK: - The page

/// A game page that is ready to push: the card asks the server first and opens the page only when there is one.
struct GameRoute: Identifiable, Hashable {
    let id = UUID()
    let model: GamePageModel

    static func == (a: GameRoute, b: GameRoute) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct GamePage: View {
    @StateObject private var m: GamePageModel
    @EnvironmentObject private var ref: RefData
    @Environment(\.colorScheme) private var scheme

    init(args: GamePageArgs) {
        _m = StateObject(wrappedValue: GamePageModel(args: args))
    }

    /// With a model that has already loaded: nothing is asked for twice.
    init(model: GamePageModel) {
        _m = StateObject(wrappedValue: model)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                switch m.phase {
                case .loading:
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Loading…").font(.system(size: 14)).foregroundStyle(Theme.mute)
                    }
                    .frame(maxWidth: .infinity, minHeight: 240)
                    .accessibilityElement(children: .combine)
                case .failed(let message):
                    VStack(spacing: 10) {
                        Text(message).font(.system(size: 14)).foregroundStyle(Theme.mute).multilineTextAlignment(.center)
                        Button("Try Again") { Task { await m.load() } }
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 240)
                    .padding(.horizontal, 20)
                case .ready:
                    content
                }
            }
            .padding(.bottom, 40)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                if let g = m.game {
                    VStack(spacing: 0) {
                        Text("\(g.away.ab) @ \(g.home.ab)").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.text)
                        Text("Game").font(.system(size: 11)).foregroundStyle(Theme.mute)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                } else {
                    Text("Game").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.text)
                        .accessibilityAddTraits(.isHeader)
                }
            }
        }
        .accessibilityIdentifier("game.page")
        .task { if m.phase == .loading { await m.load() } }
        // a pushed page does not take the environment of the page it was pushed from, so it has its own
        .playerLinks()
    }

    @ViewBuilder
    private var content: some View {
        if m.playerless {
            if let g = m.game { gameHeader(g) }
        } else {
            strip
            header
        }
        if let g = m.game {
            if m.playerless {
                // no player's own line here: the box score is the page
            } else if m.me != nil {
                statSection(g)
            } else {
                Text("Did not play.")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.mute)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
            }
            GameBoxScore(game: g, sport: m.args.sport, own: m.args.player, stat: m.args.stat)
                .padding(.horizontal, 14)
                .padding(.top, m.playerless ? 6 : 26)
        } else {
            Text("No game page for this game yet.")
                .font(.system(size: 15))
                .foregroundStyle(Theme.mute)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.top, 8)
        }
    }

    // MARK: Games strip

    @ViewBuilder
    private var strip: some View {
        if let games = m.player?.games, !games.isEmpty {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(games, id: \.id) { g in chip(g).id(g.id) }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                }
                .onAppear { proxy.scrollTo(m.game?.id ?? "", anchor: .center) }
                .onChange(of: m.game?.id) { _, id in
                    if let id { withAnimation(.snappy(duration: 0.25)) { proxy.scrollTo(id, anchor: .center) } }
                }
            }
            .padding(.top, 8)
        }
    }

    private func chip(_ g: GameLogEntry) -> some View {
        let open = g.id == m.game?.id
        func line(_ code: String, _ score: Int, _ won: Bool) -> some View {
            HStack(spacing: 5) {
                GameLogo(code: code, sport: m.args.sport, size: 15)
                Text(code).frame(width: 34, alignment: .leading)
                Text("\(score)").lineLimit(1).fixedSize().frame(minWidth: 16, alignment: .trailing)
            }
            .font(.system(size: 13, weight: won ? .bold : .regular)).monospacedDigit()
            .foregroundStyle(won ? Theme.text : Theme.mute)
        }
        return Button {
            Task { await m.open(g.id) }
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    line(g.away, g.awayScore, g.awayScore > g.homeScore)
                    line(g.home, g.homeScore, g.homeScore > g.awayScore)
                }
                VStack(alignment: .trailing, spacing: 2) {
                    Text(g.finalText)
                    Text(g.mmdd)
                }
                .font(.system(size: 10)).foregroundStyle(Theme.mute)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background {
                let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                if open {
                    shape.fill(Theme.accent.opacity(0.2))
                } else {
                    shape.fill(Theme.panel).overlay(shape.strokeBorder(Theme.edge, lineWidth: Theme.edgeWidth))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(g.away) \(g.awayScore), \(g.home) \(g.homeScore), \(g.finalText), \(g.mmdd)")
        .accessibilityAddTraits(open ? .isSelected : [])
    }

    // MARK: Header

    /// The header of a page with no player: both teams and their scores, how it ended and when.
    private func gameHeader(_ g: GameInfo) -> some View {
        func line(_ t: GameSide, won: Bool) -> some View {
            HStack(spacing: 12) {
                GameLogo(code: t.ab, sport: m.args.sport, size: 34)
                Text(t.name.isEmpty ? t.ab : t.name)
                    .font(.system(size: 19, weight: won ? .bold : .regular))
                    .foregroundStyle(won ? Theme.text : Theme.mute)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                Text("\(t.score)")
                    .font(.system(size: 28, weight: won ? .bold : .regular)).monospacedDigit()
                    .foregroundStyle(won ? Theme.text : Theme.mute)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(t.name.isEmpty ? t.ab : t.name), \(t.score)")
        }
        let ended = g.end == "OT" || g.end == "SO" ? "Final (\(g.end))" : "Final"
        return VStack(alignment: .leading, spacing: 10) {
            line(g.away, won: g.away.score > g.home.score)
            line(g.home, won: g.home.score > g.away.score)
            Text([ended, m.dateLine].filter { !$0.isEmpty }.joined(separator: ", "))
                .font(.system(size: 15)).foregroundStyle(Theme.mute)
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private var teamCode: String { m.myTeam?.ab ?? m.player?.team ?? m.args.team }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(m.args.displayName)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)
                if m.game != nil {
                    if let r = m.result {
                        (Text(r.won).foregroundStyle(r.won == "W" ? Theme.good : r.won == "L" ? Theme.bad : Theme.mute)
                         + Text(r.rest).foregroundStyle(Theme.mute))
                            .font(.system(size: 15))
                            .accessibilityLabel(resultSpoken(r))
                    }
                    if !m.dateLine.isEmpty {
                        Text(m.dateLine).font(.system(size: 15)).foregroundStyle(Theme.mute)
                    }
                } else {
                    Text("\(m.args.ha) \(m.args.opp), \(m.args.date)")
                        .font(.system(size: 15)).foregroundStyle(Theme.mute)
                }
                ZStack {
                    Circle().fill(Theme.chip)
                    GameLogo(code: teamCode, sport: m.args.sport, size: 30)
                }
                .frame(width: 44, height: 44)
                .overlay(Circle().stroke(Theme.line.opacity(0.6), lineWidth: 1))
                .padding(.top, 8)
                .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
            PlayerBadge(name: m.args.displayName, size: 88)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 14)
    }

    private func resultSpoken(_ r: (won: String, rest: String)) -> String {
        let word = r.won == "W" ? "Won" : r.won == "L" ? "Lost" : "Tied"
        let rest = r.rest.replacingOccurrences(of: " @ ", with: " at ").replacingOccurrences(of: " vs ", with: " versus ")
        return word + rest
    }

    // MARK: Stat section

    @ViewBuilder
    private func statSection(_ g: GameInfo) -> some View {
        let key = m.selected
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(Theme.line.opacity(0.7)).frame(height: 1)
            if let d = m.def(key), let v = m.value(key) {
                Text(d.title)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .padding(.top, 16)
                    .accessibilityAddTraits(.isHeader)
                thisGame(key, v)
                    .padding(.top, 14)
                if let chart = m.chart(key) {
                    GameChart(data: chart)
                        .padding(.top, 16)
                }
            }
            if !m.pickerKeys.isEmpty {
                pickerRow
                    .padding(.top, 14)
            }
            if let me = m.me {
                if !me.head.isEmpty {
                    Text(me.head)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 18)
                }
                if !me.line.isEmpty {
                    Text(me.line)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.mute)
                        .padding(.top, 4)
                }
            }
            tiles
                .padding(.top, 18)
        }
        .padding(.horizontal, 14)
        .opacity(m.reloading ? 0.5 : 1)
        .animation(.easeOut(duration: 0.15), value: m.reloading)
    }

    private func thisGame(_ key: String, _ v: Double) -> some View {
        let line = m.line(key)
        let score = m.myTeam.flatMap { mine in m.theirTeam.map { "\(mine.score)-\($0.score)" } } ?? ""
        return HStack(alignment: .top, spacing: 8) {
            column("This Game") {
                HStack(spacing: 5) {
                    if let line, v != line { HockeyTriangle(dir: v > line ? 1 : -1, size: 12) }
                    Text(m.text(key, v))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(valueSpoken(v, line, key))
            }
            column("Season Avg") { Text(m.averageText(key)) }
            column(score) { Text("Final") }
        }
        .font(.system(size: 28, weight: .semibold))
        .monospacedDigit()
        .foregroundStyle(Theme.text)
    }

    private func column<V: View>(_ label: String, @ViewBuilder _ value: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased())
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.mute)
            value()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func valueSpoken(_ v: Double, _ line: Double?, _ key: String) -> String {
        var s = "This game, \(m.text(key, v))"
        if let line { s += v > line ? ", above the line of \(Fmt.num(line))" : v < line ? ", below the line of \(Fmt.num(line))" : ", on the line" }
        return s
    }

    private var pickerRow: some View {
        let keys = m.pickerKeys
        return HStack(spacing: 10) {
            if keys.count > 1 {
                PillSegmented(options: keys.map { PillOption(value: $0, title: m.def($0)?.label ?? $0, spoken: m.def($0)?.title) },
                              selection: $m.selected)
            } else {
                Spacer(minLength: 0)
            }
            InfoButton(ref: m.args.info)
        }
    }

    // MARK: Tiles

    private var tiles: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(m.tileKeys, id: \.self) { k in tile(k) }
        }
    }

    @ViewBuilder
    private func tile(_ key: String) -> some View {
        if let d = m.def(key), let v = m.value(key) {
            let line = m.line(key)
            VStack(spacing: 0) {
                VStack(spacing: 6) {
                    Text(d.label.uppercased())
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.mute)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    HStack(spacing: 3) {
                        if let line, v != line { HockeyTriangle(dir: v > line ? 1 : -1, size: 8) }
                        Text(m.text(key, v))
                            .font(.system(size: 22, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                Text("LINE: \(line.map { Fmt.num($0) } ?? "–")")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.mute)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(Theme.fill)
            }
            .background(Theme.panel)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tileSpoken(d, v, line, key))
        }
    }

    private func tileSpoken(_ d: GameStatDef, _ v: Double, _ line: Double?, _ key: String) -> String {
        var s = "\(d.title), \(m.text(key, v))"
        if let line { s += v > line ? ", above the line of \(Fmt.num(line))" : v < line ? ", below the line of \(Fmt.num(line))" : ", on the line of \(Fmt.num(line))" }
        else { s += ", no line" }
        return s
    }
}

/// A team logo for the game page. Only the hockey logos have a dark version.
struct GameLogo: View {
    let code: String
    let sport: String
    var size: CGFloat = 18
    @EnvironmentObject private var ref: RefData
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        LogoView(url: ref.logo(team: code, sport: sport, dark: sport == "NHL" && scheme == .dark), size: size)
    }
}
