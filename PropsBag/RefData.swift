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
    static let dvpSports: Set<String> = ["NBA", "NFL"]
    /// Leagues the API has team records and league rankings for.
    static let teamSports: Set<String> = ["NBA"]
    static let statKeys: Set<String> = ["points", "rebounds", "assists", "threePointersMade", "steals", "blocks"]
    static let injuryPaths = [
        "NBA": "basketball/nba", "WNBA": "basketball/wnba", "NHL": "hockey/nhl", "NFL": "football/nfl",
        "NCAAB": "basketball/mens-college-basketball", "WNCAAB": "basketball/womens-college-basketball",
    ]

    @Published private(set) var dvp: [String: DvPTable] = [:]
    @Published private(set) var vs: [String: VsTable] = [:]
    @Published private(set) var teamTables: [String: TeamTable] = [:]
    @Published private(set) var collegeLogos: [String: [String: String]] = [:]
    @Published private(set) var injuries: [String: [InjuryTeam]] = [:]
    /// The NHL league table, loaded once per session.
    @Published private(set) var nhlLeague: HockeyLeague?
    /// What each NHL club allows by position group, for the board's DVP and GRADE; loaded once hockey rows are on the board.
    @Published private(set) var nhlAllowed: HockeyAllowedTable?
    /// when the hockey table was last asked for and missing
    private var nhlaMissed: Date?
    /// The college basketball league index, loaded once per session.
    @Published private(set) var collegeIndex: CollegeIndex?
    /// The soccer index (club ids behind the board's team strings), loaded once per session when the board has soccer rows.
    @Published private(set) var soccerIndex: SoccerIndex?

    /// Who is on the board, by sport. Loaded once per sport and kept for the session.
    @Published private(set) var boardPlayers: [String: BoardPlayerIndex] = [:]
    /// when the list for a sport last failed to load
    private var playersFailed: [String: Date] = [:]

    private var positions: [String: [String: String]] = [:]
    /// sport key -> normalised name -> the name as the stats feed spells it ("Donte DiVincenzo")
    private var properNames: [String: [String: String]] = [:]
    private var rankCache: [String: (count: Int, byTeam: [String: (rank: Int, value: Double)])] = [:]
    private var started = Set<String>()

    func reset() {
        dvp = [:]; vs = [:]; teamTables = [:]; collegeLogos = [:]; injuries = [:]
        positions = [:]; properNames = [:]; rankCache = [:]; started = []; nhlLeague = nil; dvpMissed = [:]; nhlAllowed = nil; nhlaMissed = nil
        DefenseNames.shared.clear()
        collegeIndex = nil; collegeTask = nil; CollegeStore.shared.reset()
        soccerIndex = nil; soccerTask = nil; soccerTried = nil
        boardPlayers = [:]; playersFailed = [:]
        PosRankCache.shared.reset()
        HockeyFaces.shared.reset()
    }

    func ensurePlayers(_ sport: String) async {
        let tag = "players:" + sport
        guard boardPlayers[sport] == nil, !started.contains(tag) else { return }
        // a server without the list answers every name on the screen the same way: wait before asking again
        if let failed = playersFailed[sport], Date().timeIntervalSince(failed) < 300 { return }
        started.insert(tag)
        if let list = try? await API.shared.players(sport: sport) {
            boardPlayers[sport] = BoardPlayerIndex(list)
            playersFailed[sport] = nil
        } else {
            playersFailed[sport] = Date()
        }
        started.remove(tag)
    }

    /// when the football tables were last asked for and missing (the nightly job has not posted them yet)
    private var dvpMissed: [String: Date] = [:]

    /// Hockey has no defense-vs-position table: its rows are graded from `nhla` (see `ensureHockeyGrades`).
    func ensureDvP(_ sport: String) async {
        if sport == "NHL" { await ensureHockeyGrades(); return }
        guard RefData.dvpSports.contains(sport) else { return }
        let key = sport.lowercased(), tag = "dvp:" + key
        // football's group comes first from the board's player list (roster position), so it is loaded with the tables
        if sport == "NFL" { await ensurePlayers("NFL") }
        guard !started.contains(tag) else { return }
        // while the football table is absent, ask again only every five minutes
        if sport == "NFL", let missed = dvpMissed[key], Date().timeIntervalSince(missed) < 300 { return }
        started.insert(tag)
        let table = try? await API.shared.dvp(key)
        let versus = try? await API.shared.dvpVs(key)
        if let versus {
            var map: [String: String] = [:]
            var names: [String: String] = [:]
            for (_, byPos) in versus.vs {
                for (rawPos, games) in byPos {
                    // football: the roster position's group (a fullback is a running back); other positions have none
                    let pos = key == "nfl" ? (DefenseGroups.footballGroup(fromRoster: rawPos) ?? "") : rawPos
                    if pos.isEmpty { continue }
                    for g in games {
                        let k = Fmt.norm(g.name)
                        if map[k] == nil { map[k] = pos }
                        if names[k] == nil { names[k] = g.name }
                    }
                }
            }
            positions[key] = map
            properNames[key] = names
            vs[key] = versus
        }
        if let table {
            rankCache = rankCache.filter { !$0.key.hasPrefix(key + "|") }
            dvp[key] = table
            DefenseNames.shared.set(key, table.names)
        }
        if table == nil || versus == nil { started.remove(tag) }   // let a later screen try again
        if sport == "NFL" { dvpMissed[key] = (table == nil || versus == nil) ? Date() : nil }
    }

    /// How many tables the board's DVP and GRADE read are loaded: a change means the rows need sorting again.
    var gradeTablesLoaded: Int { dvp.count + (nhlAllowed == nil ? 0 : 1) }

    /// Loads what a hockey row needs: the board's player list (positions), the league table (club names) and the
    /// `nhla` table. A missing table is asked for again only every five minutes.
    func ensureHockeyGrades() async {
        guard nhlAllowed == nil, !started.contains("nhla") else { return }
        if let missed = nhlaMissed, Date().timeIntervalSince(missed) < 300 { return }
        started.insert("nhla")
        defer { started.remove("nhla") }
        await ensurePlayers("NHL")
        await ensureNHL()
        if let table = try? await API.shared.hockeyAllowed(), !table.teams.isEmpty {
            nhlAllowed = table
            nhlaMissed = nil
        } else {
            nhlaMissed = Date()
        }
    }

    func ensureTeams(_ sport: String) async {
        guard RefData.teamSports.contains(sport) else { return }
        let key = sport.lowercased(), tag = "team:" + key
        guard !started.contains(tag) else { return }
        started.insert(tag)
        if let table = try? await API.shared.teamTable(key), !table.teams.isEmpty {
            teamTables[key] = table
        } else {
            started.remove(tag)   // let a later screen try again
        }
    }

    func ensureNHL() async {
        guard nhlLeague == nil, !started.contains("nhlx") else { return }
        started.insert("nhlx")
        if let league = try? await API.shared.hockeyLeague() { nhlLeague = league }
        started.remove("nhlx")   // a failed try can be repeated; a loaded table is kept by `nhlLeague`
    }

    private var collegeTask: Task<Void, Never>?

    /// Loads the college index once; callers that arrive while it loads wait for the same answer.
    func ensureCollege() async {
        guard collegeIndex == nil else { return }
        if let t = collegeTask { return await t.value }
        let t = Task { @MainActor in
            let index: CollegeIndex? = try? await API.shared.collegeTable("cbx")
            if let index, index.n > 1, !index.teams.isEmpty { self.collegeIndex = index }
        }
        collegeTask = t
        await t.value
        collegeTask = nil   // a failed try can be repeated; a loaded index is kept by `collegeIndex`
    }

    private var soccerTask: Task<Void, Never>?
    private var soccerTried: Date?

    /// Loads the soccer index once; callers that arrive while it loads wait for the same answer. When the job has
    /// not posted it yet (or the request failed) it is asked for again, but not more than once in five minutes.
    func ensureSoccer() async {
        guard soccerIndex == nil else { return }
        if let t = soccerTask { return await t.value }
        if let last = soccerTried, Date().timeIntervalSince(last) < 300 { return }
        let t = Task { @MainActor in
            let index: SoccerIndex? = try? await API.shared.soccerTable("scx")
            if let index, !index.teams.isEmpty { self.soccerIndex = index }
        }
        soccerTask = t
        await t.value
        soccerTask = nil
        if soccerIndex == nil { soccerTried = Date() }
    }

    func teamTable(_ sport: String) -> TeamTable? { teamTables[sport.lowercased()] }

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

    func logo(team: String?, sport: String, name: String? = nil, dark: Bool = false) -> URL? {
        // soccer clubs are found by their ESPN id, which only the soccer index knows
        if Soccer.isSport(sport) { return soccerIndex?.club(sport: sport, team: team)?.logoURL }
        return Teams.logoURL(team: team, sport: sport, college: collegeLogos, name: name, dark: dark)
    }

    /// A prop's own team logo. College teams are looked up by the name in the game title as well,
    /// because the board's short codes for them are mostly not in the logo table.
    func logo(for p: Prop) -> URL? {
        logo(team: p.team, sport: p.sport, name: p.teamName)
    }

    /// G, F or C, learned from the defence tables (which list every player by position).
    func position(of player: String, sport: String) -> String? {
        // football: the roster position in the board's player list first (QB; RB or FB as RB; WR; TE; any other is none),
        // then the group of the player's rows in the vs table
        if sport.uppercased() == "NFL", let raw = rosterPosition(of: player) {
            return DefenseGroups.footballGroup(fromRoster: raw)
        }
        return positions[sport.lowercased()]?[Fmt.norm(player)]
    }

    /// The roster position the board's football list gives for a player: nil when the list is not loaded, does not have
    /// him, or does not settle it (an empty third item, or an older server's two-item entries).
    func rosterPosition(of player: String) -> String? {
        guard let hit = boardPlayers["NFL"]?.match(player), !hit.position.isEmpty else { return nil }
        return hit.position
    }

    /// A player's name as the stats feed spells it, when the defence tables list him. The board's
    /// names come from the sportsbook feed, which flattens capitals ("Donte Divincenzo").
    func properName(of player: String, sport: String) -> String? {
        properNames[sport.lowercased()]?[Fmt.norm(player)]
    }

    /// Where `teamKey` ranks in allowing `stat` to `pos`. Combo stats ("points+assists") are summed.
    func rank(sport: String, stat: String, pos: String, teamKey: String) -> (rank: Int, count: Int, value: Double)? {
        let key = sport.lowercased()
        guard let table = dvp[key] else { return nil }
        if sport.uppercased() == "NFL" { return footballRank(table: table, key: key, stat: stat, pos: pos, teamKey: teamKey) }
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

    /// Football: the table carries every stat the app ranks (combined ones included) under its own name, per group.
    /// A team that does not have the stat for the group is left out of the ranking.
    private func footballRank(table: DvPTable, key: String, stat: String, pos: String, teamKey: String) -> (rank: Int, count: Int, value: Double)? {
        let spec = DefenseGroups.football
        guard spec.statKeys.contains(stat), spec.tabOrder.contains(pos) else { return nil }
        let cacheKey = "\(key)|\(stat)|\(pos)"
        if rankCache[cacheKey] == nil {
            let rows = table.teams.compactMap { team, byPos -> (team: String, value: Double)? in
                guard let stats = byPos[pos] else { return nil }
                if let v = stats[stat] { return (team, v) }
                let parts = spec.parts(stat)
                guard parts.count > 1, parts.allSatisfy({ stats[$0] != nil }) else { return nil }
                return (team, parts.reduce(0) { $0 + (stats[$1] ?? 0) })
            }.sorted { $0.value != $1.value ? $0.value < $1.value : $0.team < $1.team }
            var byTeam: [String: (rank: Int, value: Double)] = [:]
            for (i, r) in rows.enumerated() { byTeam[r.team] = (i + 1, r.value) }
            rankCache[cacheKey] = (rows.count, byTeam)
        }
        guard let cached = rankCache[cacheKey], let hit = cached.byTeam[teamKey] else { return nil }
        return (hit.rank, cached.count, hit.value)
    }

    /// Football: where `teamKey` ranks in what it allows per game to every position group together, which is the groups
    /// that carry the stat, added (the website's DRank does the same). A team none of whose groups has the stat is left out.
    func footballOverall(stat: String, teamKey: String) -> (rank: Int, count: Int, value: Double)? {
        guard let table = dvp["nfl"] else { return nil }
        let spec = DefenseGroups.football
        guard spec.statKeys.contains(stat) else { return nil }
        let cacheKey = "nfl|\(stat)|overall"
        if rankCache[cacheKey] == nil {
            let rows = table.teams.compactMap { team, byPos -> (team: String, value: Double)? in
                let parts = spec.tabOrder.compactMap { byPos[$0]?[stat] }
                return parts.isEmpty ? nil : (team, parts.reduce(0, +))
            }.sorted { $0.value != $1.value ? $0.value < $1.value : $0.team < $1.team }
            var byTeam: [String: (rank: Int, value: Double)] = [:]
            for (i, r) in rows.enumerated() { byTeam[r.team] = (i + 1, r.value) }
            rankCache[cacheKey] = (rows.count, byTeam)
        }
        guard let cached = rankCache[cacheKey], let hit = cached.byTeam[teamKey] else { return nil }
        return (hit.rank, cached.count, hit.value)
    }

    /// The team table's names for the stats both tables carry.
    private static let teamTableKeys = ["points": "pts", "rebounds": "reb", "steals": "stl", "blocks": "blk"]

    /// Where `teamKey` ranks in what it allows per game to every position together. Combo stats are
    /// summed. Points, rebounds, steals and blocks are read from the team table when it has loaded, so
    /// they are the same numbers as the Defense column of Team Breakdown; assists and three-pointers
    /// are not in that table, so they are the position groups added together.
    func overall(sport: String, stat: String, teamKey: String) -> (rank: Int, count: Int, value: Double)? {
        let key = sport.lowercased()
        guard sport.uppercased() != "NFL", let table = dvp[key] else { return nil }
        let parts = stat.split(separator: "+").map(String.init)
        guard !parts.isEmpty, parts.allSatisfy({ RefData.statKeys.contains($0) }) else { return nil }
        let teams = teamTables[key]
        let cacheKey = "\(key)|\(stat)|overall|\(teams == nil ? 0 : 1)"
        if rankCache[cacheKey] == nil {
            let rows = table.teams.compactMap { team, byPos -> (team: String, value: Double)? in
                guard !byPos.isEmpty else { return nil }
                var total = 0.0
                for part in parts {
                    if let k = RefData.teamTableKeys[part], let v = teams?.teams[team]?.defense[k] {
                        total += v
                    } else {
                        total += byPos.values.reduce(0) { $0 + ($1[part] ?? 0) }
                    }
                }
                return (team, total)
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
        if p.sport == "NHL" { return hockeyMatchup(for: p) }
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
