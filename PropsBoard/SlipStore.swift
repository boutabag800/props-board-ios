import Foundation

struct SlipOption: Codable, Hashable {
    let book: String
    let odds: String
}

struct SlipPick: Codable, Identifiable, Hashable {
    let id: String
    var player: String
    var sport: String
    var stat: String
    var game: String
    var team: String
    /// "TOR vs NOP", kept so the slip can show who plays whom in a short form
    var matchup: String?
    var gameTime: Date?
    var line: Double?
    var side: Side
    var book: String
    var odds: String
    /// Every book quoting this side when the pick was added, so the book can be switched later.
    var options: [SlipOption]
}

/// "My picks": a slip kept on this device only. It is for tracking and price maths, not for
/// placing bets. Nothing here is sent to a sportsbook or to the server.
@MainActor
final class SlipStore: ObservableObject {
    @Published private(set) var picks: [SlipPick] = [] {
        didSet { save() }
    }
    @Published var stake: Double = 10 {
        didSet { UserDefaults.standard.set(stake, forKey: stakeKey) }
    }

    private let key = "props.slip.v1"
    private let stakeKey = "props.slip.stake"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([SlipPick].self, from: data) {
            picks = saved
        }
        let s = UserDefaults.standard.double(forKey: stakeKey)
        if s > 0 { stake = s }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(picks) { UserDefaults.standard.set(data, forKey: key) }
    }

    static func id(_ p: Prop, _ side: Side) -> String { p.id + "\u{1}" + side.rawValue }

    func contains(_ p: Prop, side: Side) -> Bool {
        picks.contains { $0.id == SlipStore.id(p, side) }
    }

    /// False when no book quotes that side, so there is no price to track.
    func canAdd(_ p: Prop, side: Side) -> Bool { p.priceInfo(side) != nil }

    /// Adds the pick at the best available price, or at `book` when one is named. Removes it if already there.
    func toggle(_ p: Prop, side: Side, book: String? = nil) {
        let pid = SlipStore.id(p, side)
        if let i = picks.firstIndex(where: { $0.id == pid }) {
            if let book, picks[i].book != book, let o = picks[i].options.first(where: { $0.book == book }) {
                picks[i].book = o.book
                picks[i].odds = o.odds
            } else {
                picks.remove(at: i)
            }
            return
        }
        let options = p.prices.compactMap { bp in bp.odds(side).map { SlipOption(book: bp.book, odds: $0) } }
        guard let best = p.priceInfo(side) else { return }
        let chosen = options.first { $0.book == book } ?? SlipOption(book: best.book, odds: best.odds)
        let matchup = [p.team, p.matchupText].filter { !$0.isEmpty }.joined(separator: " ")
        picks.append(SlipPick(id: pid, player: p.name, sport: p.sport, stat: p.stat, game: p.game, team: p.team,
                              matchup: matchup.isEmpty ? nil : matchup, gameTime: p.gameTime, line: p.line, side: side,
                              book: chosen.book, odds: chosen.odds, options: options))
    }

    func setBook(_ id: String, book: String) {
        guard let i = picks.firstIndex(where: { $0.id == id }),
              let o = picks[i].options.first(where: { $0.book == book }) else { return }
        picks[i].book = o.book
        picks[i].odds = o.odds
    }

    func remove(_ id: String) { picks.removeAll { $0.id == id } }
    func clear() { picks = [] }

    /// Combined decimal odds if every pick were one parlay.
    var parlayDecimal: Double? {
        let ds = picks.compactMap { Odds.decimal($0.odds) }
        guard !ds.isEmpty, ds.count == picks.count else { return nil }
        return ds.reduce(1, *)
    }

    /// Games with more than one pick. Books treat same-game legs as related and usually price them differently.
    var sameGameCount: Int {
        Dictionary(grouping: picks, by: \.game).values.filter { $0.count > 1 }.count
    }
}
