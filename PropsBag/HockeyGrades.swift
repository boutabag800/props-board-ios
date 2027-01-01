import Foundation

// MARK: - Hockey grades on the board
// GET /api/dvp?sport=nhla: for every club (its league code), every position group (ALL, C, W, D, F) and every stat
// (sog, g, a, p, blk, hit), [allowed per game, league rank]. They are the numbers of each club's own table, which the
// card's Matchup tile reads. The contract is props-board-site/tests/game_links_contract.md, section 1.

struct HockeyAllowedTable: Decodable {
    let through: String
    /// club code -> group -> stat -> value and rank
    let teams: [String: [String: [String: HockeyAllowed]]]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        through = c.str("u") ?? ""
        var out: [String: [String: [String: HockeyAllowed]]] = [:]
        if let box = try? c.nestedContainer(keyedBy: AnyKey.self, forKey: AnyKey("teams")) {
            for club in box.allKeys {
                guard let groups = try? box.nestedContainer(keyedBy: AnyKey.self, forKey: club) else { continue }
                var byGroup: [String: [String: HockeyAllowed]] = [:]
                for group in groups.allKeys {
                    guard let stats = try? groups.nestedContainer(keyedBy: AnyKey.self, forKey: group) else { continue }
                    var byStat: [String: HockeyAllowed] = [:]
                    for stat in stats.allKeys {
                        let pair = stats.nums(stat.stringValue)
                        if pair.count >= 2, let v = pair[0], let r = pair[1] { byStat[stat.stringValue] = HockeyAllowed(value: v, rank: Int(r)) }
                    }
                    byGroup[group.stringValue] = byStat
                }
                out[club.stringValue] = byGroup
            }
        }
        teams = out
    }
}

extension RefData {
    /// The league has 32 clubs; the card's tile grades out of the same number.
    static let hockeyClubs = 32

    /// The matchup a hockey row shows: the opponent's rank in what it allows per game to skaters at this player's
    /// position, in the prop's stat, graded the way the card's Matchup tile grades it. nil for a goalie, a stat the
    /// tables do not cover, an opponent that cannot be found, or tables that have not loaded.
    func hockeyMatchup(for p: Prop) -> MatchupInfo? {
        guard p.sport == "NHL", !p.stat.hasPrefix("goalie"), let table = nhlAllowed, let league = nhlLeague,
              let stat = HockeyStat.of(prop: p.stat) else { return nil }
        let listed = boardPlayers["NHL"].flatMap { $0.match(p.player, team: p.team) ?? $0.match(p.player) }
        let raw = listed?.position ?? ""
        if raw.uppercased() == "G" { return nil }
        let group = HockeyRank.group(of: raw)
        guard let opp = hockeyOpponent(p, league: league, listedTeam: listed?.team),
              let all = table.teams[opp],
              let hit = HockeyRank.lookup(all, group: group, stat: stat.rawValue) else { return nil }
        return MatchupInfo(pos: group, oppKey: opp, rank: hit.rank, count: RefData.hockeyClubs, value: hit.value)
    }

    /// Tonight's opponent of a hockey prop as the league table codes it, nil when the tables cannot tell.
    func hockeyOpponentCode(_ p: Prop) -> String? {
        guard p.sport == "NHL", let league = nhlLeague else { return nil }
        let listed = boardPlayers["NHL"].flatMap { $0.match(p.player, team: p.team) ?? $0.match(p.player) }
        return hockeyOpponent(p, league: league, listedTeam: listed?.team)
    }

    /// The position the board's player list gives a hockey player ("" when it has none).
    func hockeyListedPosition(_ p: Prop) -> String {
        boardPlayers["NHL"].flatMap { $0.match(p.player, team: p.team) ?? $0.match(p.player) }?.position ?? ""
    }

    /// The other club of the game ("Oilers @ Flames"), found the way the card finds it: both names through the league
    /// table, and the player's own club from his team (the board's, else the player list's).
    private func hockeyOpponent(_ p: Prop, league: HockeyLeague, listedTeam: String?) -> String? {
        let names = p.game.components(separatedBy: " @ ").map { $0.trimmingCharacters(in: .whitespaces) }
        guard names.count == 2, let a = league.code(matching: names[0]), let b = league.code(matching: names[1]), a != b else { return nil }
        for team in [p.team, listedTeam ?? ""] where !team.isEmpty {
            if let t = league.code(matching: team), t == a || t == b { return t == a ? b : a }
        }
        return nil
    }
}
