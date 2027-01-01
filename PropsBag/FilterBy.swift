import Foundation

// MARK: - Filter By: what the card knows about each game
// GameFilters.swift holds the rules (which game stays when a filter is on). This file gathers the facts those rules
// ask about, from what the card loads anyway: the game tags, the defense tables behind the Matchup tile, the Game
// Log's lists, the teammates' games and the player's own game table. Nothing here is drawn; the chips and the sheet
// are in FilterByViews.swift. The contract is props-board-site/tests/filters_contract.md, and the website's card
// builds the same facts.

extension DetailModel {
    /// A league rank and how many clubs it is out of.
    typealias RankOf = (rank: Int, of: Int)

    /// The cards with Filter By: the pro leagues. College and soccer cards keep the filter cards they have.
    var filterByOn: Bool { FilterRules.covers(row.sport) }

    // MARK: Ranks

    /// The group a hockey skater is ranked in; nil for a goalie, and when nothing says what he plays.
    private var hockeyGroup: String? {
        if row.stat.hasPrefix("goalie") { return nil }
        if let h = hockey { return h.group }
        let raw = RefData.shared.hockeyListedPosition(row)
        if raw.isEmpty || raw.uppercased() == "G" { return nil }
        return HockeyRank.group(of: raw)
    }

    /// The two ranks of one opponent in this prop's stat: what it allows to this player's position (DvP) and to every
    /// position together (DRank). `opp` is a game tag's opponent, or tonight's as the tables key it.
    func defenseRanks(opp: String) -> (dvp: RankOf?, def: RankOf?) {
        let ref = RefData.shared
        if row.sport == "NHL" {
            guard !row.stat.hasPrefix("goalie"), let table = ref.nhlAllowed, let league = ref.nhlLeague,
                  let stat = HockeyStat.of(prop: row.stat), let code = league.code(matching: opp),
                  let all = table.teams[code] else { return (nil, nil) }
            let of = RefData.hockeyClubs
            let d = hockeyGroup.flatMap { HockeyRank.lookup(all, group: $0, stat: stat.rawValue)?.rank }
            let o = all["ALL"]?[stat.rawValue]?.rank
            return (d.map { ($0, of) }, o.map { ($0, of) })
        }
        let d = position.flatMap { ref.rank(sport: row.sport, stat: row.stat, pos: $0, teamKey: opp) }
        let o = row.sport == "NFL" ? ref.footballOverall(stat: row.stat, teamKey: opp)
                                   : ref.overall(sport: row.sport, stat: row.stat, teamKey: opp)
        return (d.map { ($0.rank, $0.count) }, o.map { ($0.rank, $0.count) })
    }

    /// Tonight's opponent as the defense tables key it.
    var tonightOppKey: String? {
        row.sport == "NHL" ? RefData.shared.hockeyOpponentCode(row) : row.oppKey
    }

    /// Tonight's opponent's two ranks: what the DvP and DRank chips show. The rank against his position is the
    /// Matchup tile's own number whenever the tile has one, so the chip and the tile never disagree.
    var tonightRanks: (dvp: RankOf?, def: RankOf?) {
        var r: (dvp: RankOf?, def: RankOf?) = tonightOppKey.map { defenseRanks(opp: $0) } ?? (nil, nil)
        if row.sport == "NHL", let own = hockey?.matchupRank(stat: row.stat) {
            r.dvp = (own, RefData.hockeyClubs)
        } else if let mu = matchup {
            r.dvp = (mu.rank, mu.count)
        }
        return r
    }

    /// How many clubs a rank filter runs over: tonight's count, else the count of any game's rank, else 0 (no filter).
    func rankCount(positional: Bool) -> Int {
        let t = tonightRanks
        if let r = positional ? t.dvp : t.def { return r.of }
        var seen = Set<String>()
        for g in data.games where !g.opp.isEmpty && seen.insert(g.opp).inserted {
            let r = defenseRanks(opp: g.opp)
            if let x = positional ? r.dvp : r.def { return x.of }
        }
        return 0
    }

    // MARK: Tonight

    /// "Home" or "Away": the side he plays on tonight, nil when the game's title does not settle it.
    var tonightSide: String? {
        row.teamName.isEmpty ? nil : (row.isAway ? "Away" : "Home")
    }

    /// The rest group tonight's game falls in: the days between his latest game and tonight's, less one.
    var tonightRest: FilterBucket? {
        guard let tonight = row.gameTime,
              let last = data.games.first.flatMap({ Fmt.seasonDate($0.meta, sport: row.sport) }),
              let days = FilterRules.rest(dates: [tonight, last]).first ?? nil else { return nil }
        return FilterRules.bucket(days, in: FilterRules.restBuckets(row.sport))
    }

    // MARK: His other stats

    /// One stat the Stat Filter and the Secondary Chart can use.
    struct StatOption: Identifiable, Equatable {
        let key: String
        let label: String
        var id: String { key }
    }

    /// The stat behind the volume chip ("Min 30+"): the stat that says how much he plays, and his season average of
    /// it rounded down to the chip's step.
    struct Volume: Equatable {
        let key: String
        let label: String
        let min: Double
    }

    var volume: Volume? {
        guard let gl = gameLog else { return nil }
        let spec: (key: String, label: String, step: Double)
        switch row.sport {
        case "NBA", "WNBA": spec = ("minutes", "Min", 5)
        case "NHL": spec = (["toi", "timeOnIce"].first { gl.stats[$0] != nil } ?? "toi", "TOI", 1)
        case "NFL":
            switch position {
            case "QB": spec = ("passing_attempts", "Att", 5)
            case "RB": spec = ("rushing_attempts", "Car", 1)
            case "WR", "TE": spec = ("receiving_targets", "Tgt", 1)
            default: return nil
            }
        default: return nil
        }
        let numbers = (gl.stats[spec.key] ?? []).compactMap { $0 }
        guard !numbers.isEmpty else { return nil }
        let least = (Fmt.mean(numbers) / spec.step).rounded(.down) * spec.step
        return least >= 1 ? Volume(key: spec.key, label: spec.label, min: least) : nil
    }

    /// Whether the volume chip is the Stat Filter that is on.
    var volumeOn: Bool {
        guard let v = volume else { return false }
        return gf.stat == v.key && gf.statMin == v.min && gf.statMax == nil
    }

    /// The columns of his Game Log that have numbers, his prop's own column left out, and the volume stat added when
    /// the log has it under no column.
    var statOptions: [StatOption] {
        guard let set = GLColumns.bundled?.set(forSport: row.sport), let gl = gameLog else { return [] }
        var out: [StatOption] = []
        for c in set {
            guard let key = c.names.first(where: { gl.stats[$0]?.contains(where: { $0 != nil }) == true }) else { continue }
            if c.names.contains(row.stat) { continue }
            // the stat's name in full ("Assists", not the log's column head "A"): it is read in a menu and in a sentence
            out.append(StatOption(key: key, label: Fmt.prettyStat(key)))
        }
        if let v = volume, !out.contains(where: { $0.key == v.key }) { out.append(StatOption(key: v.key, label: Fmt.prettyStat(v.key))) }
        return out
    }

    /// The least and the most of a stat over this season's games, for the ends of the Stat Filter.
    func statBounds(_ key: String) -> ClosedRange<Double>? {
        let numbers = gameFacts.compactMap { $0.stats[key] }
        guard let lo = numbers.min(), let hi = numbers.max() else { return nil }
        return lo...hi
    }

    // MARK: Teammates

    /// The teammates offered for With and W/O: those with ten games or more, the busiest in this stat first.
    var filterMates: [Mate] {
        (card?.mates ?? []).filter { $0.games.count >= 10 }
            .sorted { Fmt.mean($0.games.map(\.value)) > Fmt.mean($1.games.map(\.value)) }
    }

    // MARK: The facts

    /// The result of one of his games, found in his game table by the date and the opponent.
    static func outcome(of g: GameVal, in rows: [GameLogEntry]) -> (won: Bool, margin: Int)? {
        func day(_ s: String) -> [Int] { s.split(separator: "/").compactMap { Int($0) } }
        func letters(_ s: String) -> String { s.lowercased().filter { $0 >= "a" && $0 <= "z" } }
        let want = day(g.date), opp = letters(g.opp)
        guard want.count == 2, opp.count >= 2 else { return nil }
        // the newest game with that date label whose other side is his opponent (abbreviations can differ in length)
        let hit = rows.filter { e in
            guard day(e.label) == want else { return false }
            let other = letters(g.isAway ? e.home : e.away)
            return other.count >= 2 && (other.hasPrefix(opp) || opp.hasPrefix(other))
        }.max { $0.date < $1.date }
        guard let hit else { return nil }
        return FilterRules.outcome(awayScore: hit.awayScore, homeScore: hit.homeScore, away: g.isAway)
    }

    /// What the facts are made from: when none of it has changed, the facts are the ones already built.
    private var factsKey: String {
        let ref = RefData.shared
        return [row.id, String(data.games.count), data.games.first?.meta ?? "", String(gameLog?.games.count ?? -1),
                String(results?.count ?? -1), String(card?.mates.count ?? -1), String(ref.gradeTablesLoaded),
                position ?? "", hockey == nil ? "0" : "1", ref.teamTable(row.sport) == nil ? "0" : "1",
                ref.nhlLeague == nil ? "0" : "1"].joined(separator: "|")
    }

    /// Everything a filter can ask about each of this season's games, lined up with `data.games` (newest first).
    var gameFacts: [GameFact] {
        let key = factsKey
        if let c = factsCache, c.key == key { return c.facts }
        let facts = buildFacts()
        factsCache = (key, facts)
        return facts
    }

    private func buildFacts() -> [GameFact] {
        let games = data.games, sport = row.sport
        let rest = FilterRules.rest(dates: games.map { Fmt.seasonDate($0.meta, sport: sport) })
        // his other numbers: the Game Log's lists, found by the game's tag (the first time a tag appears counts)
        var at: [String: Int] = [:]
        if let gl = gameLog { for (i, t) in gl.games.enumerated() where at[t] == nil { at[t] = i } }
        let keys = statOptions.map(\.key)
        let mates = (card?.mates ?? []).map { (name: $0.player, tags: Set($0.games.map(\.meta))) }
        var ranks: [String: (dvp: RankOf?, def: RankOf?)] = [:]
        return games.enumerated().map { i, g in
            var f = GameFact(tag: g.meta, value: g.value, away: g.isAway, opp: g.opp)
            f.rest = rest[i]
            if let rows = results, let o = DetailModel.outcome(of: g, in: rows) {
                f.won = o.won
                f.margin = o.margin
            }
            if !g.opp.isEmpty {
                if ranks[g.opp] == nil { ranks[g.opp] = defenseRanks(opp: g.opp) }
                f.dvp = ranks[g.opp]?.dvp?.rank
                f.def = ranks[g.opp]?.def?.rank
            }
            if let gl = gameLog, let j = at[g.meta] {
                for k in keys {
                    if let list = gl.stats[k], j < list.count, let v = list[j] { f.stats[k] = v }
                }
            }
            f.mates = Set(mates.filter { $0.tags.contains(g.meta) }.map(\.name))
            f.matesKnown = !mates.isEmpty
            return f
        }
    }

    /// This season's games that pass Home or Away and every filter that is on, newest first.
    var keptFacts: [GameFact] {
        let all = gameFacts
        guard filtersActive else { return all }
        return all.filter { f in
            if homeAway == "Away" && !f.away { return false }
            if homeAway == "Home" && f.away { return false }
            return gf.keeps(f, sport: row.sport)
        }
    }

    // MARK: What the sheet offers

    /// This season's opponents, in ABC order.
    var filterOpponents: [String] { Array(Set(data.games.map(\.opp).filter { !$0.isEmpty })).sorted() }
    var factsHaveResults: Bool { gameFacts.contains { $0.won != nil } }
    var factsHaveRest: Bool { gameFacts.contains { $0.rest != nil } }
    var factsHaveDvP: Bool { gameFacts.contains { $0.dvp != nil } }
    var factsHaveDRank: Bool { gameFacts.contains { $0.def != nil } }

    // MARK: The chips

    /// +1 when a rank helps the side on screen (a weak defense for an Over), -1 when it hurts, 0 in between.
    private func tone(_ r: RankOf) -> Int {
        let t = Double(r.rank) >= Double(r.of) * 2 / 3 ? 1 : Double(r.rank) <= Double(r.of) / 3 ? -1 : 0
        return side == .under ? -t : t
    }

    /// The chips of the row: the ones always shown, and the ones behind More.
    var filterChips: (first: [CollegeChip], more: [CollegeChip]) {
        guard filterByOn, canFilter else { return ([], []) }
        var first: [CollegeChip] = [], more: [CollegeChip] = []
        if let s = tonightSide {
            first.append(CollegeChip(id: "ha", label: s, spoken: "\(s) games", on: homeAway == s))
        }
        let t = tonightRanks
        if let r = t.dvp {
            first.append(CollegeChip(id: "dvp", label: "DvP", value: Fmt.ordinal(r.rank), tone: tone(r),
                                     spoken: "Defense against his position, \(Fmt.ordinal(r.rank)) of \(r.of)", on: gf.dvp != nil))
        }
        if let r = t.def {
            first.append(CollegeChip(id: "def", label: "DRank", value: Fmt.ordinal(r.rank), tone: tone(r),
                                     spoken: "Defense rank overall, \(Fmt.ordinal(r.rank)) of \(r.of)", on: gf.def != nil))
        }
        if let v = volume {
            first.append(CollegeChip(id: "vol", label: "\(v.label) \(Fmt.num(v.min))+",
                                     spoken: "At least \(Fmt.num(v.min)) \(v.label)", on: volumeOn))
        }
        if let b = tonightRest {
            more.append(CollegeChip(id: "rest", label: "Rest: \(b.title)", spoken: "Rest: \(b.title)", on: gf.rest == b.id))
        }
        if factsHaveResults {
            more.append(CollegeChip(id: "W", label: "Wins", spoken: "Wins", on: gf.result == "W"))
            more.append(CollegeChip(id: "L", label: "Losses", spoken: "Losses", on: gf.result == "L"))
        }
        return (first, more)
    }

    func toggleFilterChip(_ id: String) {
        switch id {
        case "ha":
            if let s = tonightSide { homeAway = homeAway == s ? "" : s }
        case "dvp":
            if let r = tonightRanks.dvp { gf.dvp = GameFilterSet.toggled(gf.dvp, third: FilterRules.thirdIndex(rank: r.rank, of: r.of), of: r.of) }
        case "def":
            if let r = tonightRanks.def { gf.def = GameFilterSet.toggled(gf.def, third: FilterRules.thirdIndex(rank: r.rank, of: r.of), of: r.of) }
        case "vol":
            guard let v = volume else { return }
            if volumeOn { gf.stat = ""; gf.statMin = nil } else { gf.stat = v.key; gf.statMin = v.min }
            gf.statMax = nil
        case "rest":
            if let b = tonightRest { gf.rest = gf.rest == b.id ? "" : b.id }
        case "W", "L":
            gf.result = gf.result == id ? "" : id
            gf.margin = ""
        default:
            break
        }
    }

    /// With, W/O or neither for one teammate: choosing one takes him out of the other.
    func setMate(_ name: String, with: Bool) {
        if with {
            gf.without.remove(name)
            if gf.with.contains(name) { gf.with.remove(name) } else { gf.with.insert(name) }
        } else {
            gf.with.remove(name)
            if gf.without.contains(name) { gf.without.remove(name) } else { gf.without.insert(name) }
        }
    }

    // MARK: The secondary chart

    /// The second stat's number for each bar on screen (oldest first), with its name and the top of its own scale.
    /// nil when no dots are drawn: no stat picked, a window whose bars are not this season's games, or no number.
    var secondaryDots: (label: String, values: [Double?], top: Double)? {
        guard filterByOn, !secondary.isEmpty, ["L5", "L10", "L20", "Season"].contains(window),
              let opt = statOptions.first(where: { $0.key == secondary }) else { return nil }
        let values = Array(keptFacts.prefix(limit).reversed()).map { $0.stats[secondary] }
        let real = values.compactMap { $0 }
        guard !real.isEmpty else { return nil }
        return (opt.label, values, max(real.max() ?? 1, 1))
    }
}
