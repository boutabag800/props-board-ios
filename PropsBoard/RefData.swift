import Foundation

/// How a defence handles one stat for one position.
struct MatchupInfo: Hashable {
    let pos: String
    /// opponent, as the defence tables key it
    let oppKey: String
    /// 1 = allows the fewest, `count` = allows the most
    let rank: Int
    let count: Int
    /// allowed per game
    let value: Double

    /// Graded for the side being bet: a defence that allows a lot is an A for the Over and an F for the Under.
    func grade(for side: Side) -> String {
        Grade.letter(rank: Double(side == .under ? count + 1 - rank : rank), of: count)
    }
    /// +1 weak defence (good for Overs), -1 strong defence, 0 in between
    var tone: Int {
        if Double(rank) >= Double(count) * 2 / 3 { return 1 }
        if Double(rank) <= Double(count) / 3 { return -1 }
        return 0
    }
}

/// Reference data shared by every screen: defence-vs-position tables, player positions,
/// college logo ids and injury reports. Each is fetched once and then kept for the session.
@MainActor
final class RefData: ObservableObject {
    static let shared = RefData()

    /// Leagues the API has defence-vs-position tables for.
    static let dvpSports: Set<String> = ["NBA"]
    static let statKeys: Set<String> = ["points", "rebounds", "assists", "threePointersMade", "steals", "blocks"]
    static let injuryPaths = [
        "NBA": "basketball/nba", "WNBA": "basketball/wnba", "NHL": "hockey/nhl", "NFL": "football/nfl",
        "NCAAB": "basketball/mens-college-basketball", "WNCAAB": "basketball/womens-college-basketball",
    ]

    @Published private(set) var dvp: [String: DvPTable] = [:]
    @Published private(set) var vs: [String: VsTable] = [:]
    @Published private(set) var collegeLogos: [String: [String: String]] = [:]
    @Published private(set) var injuries: [String: [InjuryTeam]] = [:]

    private var positions: [String: [String: String]] = [:]
    private var rankCache: [String: (count: Int, byTeam: [String: (rank: Int, value: Double)])] = [:]
    private var started = Set<String>()

    func reset() {
        dvp = [:]; vs = [:]; collegeLogos = [:]; injuries = [:]
        positions = [:]; rankCache = [:]; started = []
    }

    func ensureDvP(_ sport: String) async {
        guard RefData.dvpSports.contains(sport) else { return }
        let key = sport.lowercased(), tag = "dvp:" + key
        guard !started.contains(tag) else { return }
        started.insert(tag)
        let table = try? await API.shared.dvp(key)
        let versus = try? await API.shared.dvpVs(key)
        if let versus {
            var map: [String: String] = [:]
            for (_, byPos) in versus.vs {
                for (pos, games) in byPos {
                    for g in games {
                        let k = Fmt.norm(g.name)
                        if map[k] == nil { map[k] = pos }
                    }
                }
            }
            positions[key] = map
            vs[key] = versus
        }
        if let table {
            rankCache = rankCache.filter { !$0.key.hasPrefix(key + "|") }
            dvp[key] = table
        }
        if table == nil || versus == nil { started.remove(tag) }   // let a later screen try again
    }

    func ensureLogos() async {
        guard !started.contains("logos") else { return }
        started.insert("logos")
        if let map = try? await API.shared.collegeLogos() { collegeLogos = map } else { started.remove("logos") }
    }

    func ensureInjuries(_ sport: String) async {
        guard let path = RefData.injuryPaths[sport], !started.contains("inj:" + sport) else { return }
        started.insert("inj:" + sport)
        if let list = try? await API.shared.injuries(path: path) { injuries[sport] = list } else { started.remove("inj:" + sport) }
    }

    func logo(team: String?, sport: String, name: String? = nil) -> URL? {
        Teams.logoURL(team: team, sport: sport, college: collegeLogos, name: name)
    }

    /// A prop's own team logo. College teams are looked up by the name in the game title as well,
    /// because the board's short codes for them are mostly not in the logo table.
    func logo(for p: Prop) -> URL? {
        logo(team: p.team, sport: p.sport, name: p.teamName)
    }

    /// G, F or C, learned from the defence tables (which list every player by position).
    func position(of player: String, sport: String) -> String? {
        positions[sport.lowercased()]?[Fmt.norm(player)]
    }

    /// Where `teamKey` ranks in allowing `stat` to `pos`. Combo stats ("points+assists") are summed.
    func rank(sport: String, stat: String, pos: String, teamKey: String) -> (rank: Int, count: Int, value: Double)? {
        let key = sport.lowercased()
        guard let table = dvp[key] else { return nil }
        let parts = stat.split(separator: "+").map(String.init)
        guard !parts.isEmpty, parts.allSatisfy({ RefData.statKeys.contains($0) }) else { return nil }
        let cacheKey = "\(key)|\(stat)|\(pos)"
        if rankCache[cacheKey] == nil {
            let rows = table.teams.compactMap { team, byPos -> (team: String, value: Double)? in
                guard let stats = byPos[pos] else { return nil }
                return (team, parts.reduce(0) { $0 + (stats[$1] ?? 0) })
            }.sorted { $0.value != $1.value ? $0.value < $1.value : $0.team < $1.team }
            var byTeam: [String: (rank: Int, value: Double)] = [:]
            for (i, r) in rows.enumerated() { byTeam[r.team] = (i + 1, r.value) }
            rankCache[cacheKey] = (rows.count, byTeam)
        }
        guard let cached = rankCache[cacheKey], let hit = cached.byTeam[teamKey] else { return nil }
        return (hit.rank, cached.count, hit.value)
    }

    /// The matchup for a prop: the opponent's rank against this player's position for this stat.
    func matchup(for p: Prop, pos known: String? = nil) -> MatchupInfo? {
        guard RefData.dvpSports.contains(p.sport), let opp = p.oppKey else { return nil }
        guard let pos = known ?? position(of: p.player, sport: p.sport), !pos.isEmpty else { return nil }
        guard let r = rank(sport: p.sport, stat: p.stat, pos: pos, teamKey: opp) else { return nil }
        return MatchupInfo(pos: pos, oppKey: opp, rank: r.rank, count: r.count, value: r.value)
    }

    /// Injury lists for the two teams in a game, matched by full team name.
    func injuries(for p: Prop) -> [InjuryTeam] {
        guard let all = injuries[p.sport] else { return [] }
        let names = p.game.components(separatedBy: " @ ").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        return all.filter { names.contains($0.name.lowercased()) }
    }
}
