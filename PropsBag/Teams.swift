import Foundation

/// Static league and team tables, ported from the web board.
enum Teams {
    static let tabOrder = ["NBA", "NFL", "NCAAB", "NHL", "UCL", "MLS", "WNBA", "WNCAAB"]
    static let basketball: Set<String> = ["NBA", "WNBA", "NCAAB", "WNCAAB"]

    static func sportName(_ sport: String) -> String {
        sport == "NCAAB" ? "NCAAMB" : sport
    }

    static func leagueLogo(_ sport: String) -> URL? {
        switch sport {
        case "NBA", "NFL", "NHL", "WNBA", "MLB":
            return URL(string: "https://a.espncdn.com/i/teamlogos/leagues/500/\(sport.lowercased()).png")
        case "NCAAB", "WNCAAB", "NCAAFB":
            return URL(string: "https://a.espncdn.com/i/espn/misc_logos/500/ncaa.png")
        case "UCL":
            return URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500/2.png")
        case "MLS":
            return URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500/19.png")
        default:
            return nil
        }
    }

    static let lists: [String: [String]] = [
        "NFL": "ARI ATL BAL BUF CAR CHI CIN CLE DAL DEN DET GB HOU IND JAX KC LAC LAR LV MIA MIN NE NO NYG NYJ PHI PIT SEA SF TB TEN WAS".components(separatedBy: " "),
        "NBA": "ATL BKN BOS CHA CHI CLE DAL DEN DET GSW HOU IND LAC LAL MEM MIA MIL MIN NOP NYK OKC ORL PHI PHX POR SAC SAS TOR UTA WAS".components(separatedBy: " "),
        "WNBA": "ATL CHI CON DAL GS IND LV LA MIN NY PHX POR SEA TOR WSH".components(separatedBy: " "),
        "NHL": "ANA BOS BUF CAR CBJ CGY CHI COL DAL DET EDM FLA LAK MIN MTL NJD NSH NYI NYR OTT PHI PIT SEA SJS STL TBL TOR UTA VAN VGK WPG WSH".components(separatedBy: " "),
    ]

    private static let aliases: [String: [String: [String]]] = [
        "NFL": ["WAS": ["WSH"], "JAX": ["JAC"], "LV": ["LVR"]],
        "NBA": ["GSW": ["GS"], "NOP": ["NO"], "NYK": ["NY"], "SAS": ["SA"], "UTA": ["UTAH"], "WAS": ["WSH"], "BKN": ["BRK"], "CHA": ["CHO"]],
        "NHL": ["LAK": ["LA"], "NJD": ["NJ"], "SJS": ["SJ"], "TBL": ["TB"], "UTA": ["UTAH"], "WSH": ["WAS"]],
    ]

    /// The API stores some teams under a second abbreviation, so a team filter sends both.
    static func teamAliases(_ code: String, sport: String) -> [String] {
        var out = [code]
        let sports = sport.isEmpty ? Array(lists.keys) : [sport]
        for s in sports {
            for a in aliases[s]?[code] ?? [] where !out.contains(a) { out.append(a) }
        }
        return out
    }

    static let positions: [String: [String]] = [
        "NBA": ["G", "F", "C"], "WNBA": ["G", "F", "C"], "WNCAAB": ["G", "F", "C"],
        "UCL": ["G", "D", "M", "F"], "MLS": ["G", "D", "M", "F"],
    ]

    private static let espnLeague = ["NBA": "nba", "NFL": "nfl", "NHL": "nhl", "WNBA": "wnba"]
    private static let logoAlias: [String: [String: String]] = [
        "NBA": ["GSW": "gs", "NOP": "no", "NYK": "ny", "SAS": "sa", "UTA": "utah", "WAS": "wsh", "BKN": "bkn"],
        "NHL": ["LAK": "la", "NJD": "nj", "SJS": "sj", "TBL": "tb", "UTA": "utah"],
        "NFL": ["WAS": "wsh", "JAC": "jax", "LVR": "lv"],
    ]

    /// `college` is the id table the API serves for NCAA logos (sport -> team key -> ESPN id).
    /// `name` is the team's full name when it is known; the college table is mostly keyed by name,
    /// so it finds logos the short code alone can't.
    /// `dark` asks for the version drawn for a dark background. Only the hockey cards use it: all 32
    /// NHL clubs have one (checked), the other leagues are not checked.
    static func logoURL(team: String?, sport: String, college: [String: [String: String]] = [:], name: String? = nil, dark: Bool = false) -> URL? {
        let t = (team ?? "").trimmingCharacters(in: .whitespaces).uppercased()
        if sport == "NCAAB" || sport == "WNCAAB" {
            guard let map = college[sport] else { return nil }
            var keys: [String] = []
            if !t.isEmpty { keys += [t, "n:" + String(Fmt.norm(team).prefix(48))] }
            if let name, !name.isEmpty { keys.append("n:" + String(Fmt.norm(name).prefix(48))) }
            guard let id = keys.compactMap({ map[$0] }).first else { return nil }
            return URL(string: "https://a.espncdn.com/i/teamlogos/ncaa/500/\(id).png")
        }
        guard !t.isEmpty else { return nil }
        guard let league = espnLeague[sport], t.count >= 2, t.count <= 4, t.allSatisfy({ $0.isLetter }) else { return nil }
        let code = logoAlias[sport]?[t] ?? t.lowercased()
        return URL(string: "https://a.espncdn.com/i/teamlogos/\(league)/\(dark ? "500-dark" : "500")/\(code).png")
    }

    /// NBA nickname (last word of the team name) -> the abbreviation the defence tables are keyed by.
    static let nbaNick: [String: String] = [
        "hawks": "ATL", "celtics": "BOS", "nets": "BKN", "hornets": "CHA", "bulls": "CHI", "cavaliers": "CLE",
        "mavericks": "DAL", "nuggets": "DEN", "pistons": "DET", "warriors": "GS", "rockets": "HOU", "pacers": "IND",
        "clippers": "LAC", "lakers": "LAL", "grizzlies": "MEM", "heat": "MIA", "bucks": "MIL", "timberwolves": "MIN",
        "pelicans": "NO", "knicks": "NY", "thunder": "OKC", "magic": "ORL", "76ers": "PHI", "suns": "PHX",
        "blazers": "POR", "kings": "SAC", "spurs": "SA", "raptors": "TOR", "jazz": "UTAH", "wizards": "WSH",
    ]

    /// Defence-table key -> nickname, as it is written out ("GS" -> "Warriors", "POR" -> "Trail Blazers").
    private static let nbaNames: [String: String] = {
        var out: [String: String] = [:]
        for (nick, key) in nbaNick { out[key] = nick == "blazers" ? "Trail Blazers" : nick.prefix(1).uppercased() + nick.dropFirst() }
        return out
    }()

    /// A team's nickname where the app knows it, else its abbreviation.
    static func nickname(_ key: String?, sport: String) -> String {
        let k = key ?? ""
        if sport == "NBA", let name = nbaNames[k] ?? nbaNames[dataKey(k)] { return name }
        return display(k, sport: sport)
    }

    private static let espnAb = ["GSW": "GS", "NOP": "NO", "NYK": "NY", "SAS": "SA", "UTA": "UTAH", "WAS": "WSH"]
    private static let displayAb = ["GS": "GSW", "NO": "NOP", "NY": "NYK", "SA": "SAS", "UTAH": "UTA", "WSH": "WAS"]

    /// Board abbreviation -> the key used by the defence-vs-position tables.
    static func dataKey(_ team: String?) -> String {
        let t = (team ?? "").uppercased()
        return espnAb[t] ?? t
    }

    /// Defence-table key -> the abbreviation shown on screen.
    static func display(_ abbr: String?, sport: String) -> String {
        let a = abbr ?? ""
        return sport == "NBA" ? (displayAb[a] ?? a) : a
    }
}
