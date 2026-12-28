import Foundation

enum APIError: LocalizedError {
    case unauthorized
    case http(Int, String?)
    case transport(String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .unauthorized: return "Please log in again."
        case .http(let code, let message): return message ?? "The server answered with an error (\(code))."
        case .transport(let message): return message
        case .decoding(let message): return message
        }
    }
}

/// Talks to the props-board backend: the same endpoints the web board calls, with the same
/// cookie login. Cookies are kept by URLSession, so a login survives until the server expires it.
@MainActor
final class API {
    static let shared = API()
    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.httpCookieStorage = .shared
        cfg.httpShouldSetCookies = true
        cfg.httpCookieAcceptPolicy = .always
        cfg.timeoutIntervalForRequest = 25
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: cfg)
    }

    var base: URL { ServerConfig.shared.baseURL }

    private func url(_ path: String, _ query: [(String, String)] = []) -> URL {
        var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            comps.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
            // URLComponents leaves "+" alone, and the server would read it as a space ("points+assists").
            comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        return comps.url!
    }

    private var origin: String {
        var s = "\(base.scheme ?? "https")://\(base.host ?? "")"
        if let p = base.port { s += ":\(p)" }
        return s
    }

    private func send(_ req: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else {
                throw APIError.transport("Unexpected response from the server.")
            }
            return (data, http)
        } catch let e as APIError {
            throw e
        } catch let e as URLError where e.code == .cancelled {
            throw CancellationError()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw APIError.transport("Can't reach \(base.host ?? "the server"). Check your connection and try again.")
        }
    }

    /// Runs a request that needs a login. On a 401 it tries the saved login once, then gives up
    /// and sends the user back to the login screen.
    private func perform(_ req: URLRequest, retried: Bool = false) async throws -> Data {
        let (data, http) = try await send(req)
        if http.statusCode == 401 {
            if !retried, await Session.shared.silentLogin() {
                return try await perform(req, retried: true)
            }
            Session.shared.expired()
            throw APIError.unauthorized
        }
        guard (200...299).contains(http.statusCode) else {
            throw APIError.http(http.statusCode, API.errorMessage(data))
        }
        return data
    }

    private static func errorMessage(_ data: Data) -> String? {
        (try? JSONDecoder().decode(OKResponse.self, from: data))?.error
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIError.decoding("The server sent something this app couldn't read.")
        }
    }

    func get<T: Decodable>(_ path: String, _ query: [(String, String)] = []) async throws -> T {
        var req = URLRequest(url: url(path, query))
        req.mainDocumentURL = base   // first-party request, so a SameSite login cookie is sent
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        return try decode(try await perform(req))
    }

    private func postRequest(_ path: String, _ body: [String: Any]) -> URLRequest {
        var req = URLRequest(url: url(path))
        req.mainDocumentURL = base
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(origin, forHTTPHeaderField: "Origin")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return req
    }

    @discardableResult
    func post(_ path: String, _ body: [String: Any]) async throws -> Data {
        try await perform(postRequest(path, body))
    }

    // MARK: Login

    /// Throws `.http(401...)` for a wrong password, 403 when the account isn't approved yet,
    /// 429 after too many tries.
    func login(username: String, password: String) async throws {
        let req = postRequest("login", ["username": username, "password": password])
        let (data, http) = try await send(req)
        guard (200...299).contains(http.statusCode) else {
            throw APIError.http(http.statusCode, API.errorMessage(data))
        }
    }

    func logout() async {
        _ = try? await send(postRequest("logout", [:]))
        if let cookies = HTTPCookieStorage.shared.cookies(for: base) {
            cookies.forEach { HTTPCookieStorage.shared.deleteCookie($0) }
        }
    }

    func me() async throws -> Me { try await get("api/me") }

    // MARK: Board

    func meta() async throws -> Meta { try await get("api/meta") }

    func props(_ query: [(String, String)]) async throws -> PropsResponse { try await get("api/props", query) }

    func games(sport: String) async throws -> [GameEntry] {
        let r: GamesResponse = try await get("api/games", [("sport", sport)])
        return r.games
    }

    func groupPicks(sport: String) async throws -> [String: GroupPick] {
        let r: GroupPicksResponse = try await get("api/grouppicks", [("sport", sport)])
        return r.picks
    }

    // MARK: Detail

    func detail(_ p: Prop) async throws -> DetailData {
        try await get("api/detail", [("player", p.player), ("sport", p.sport), ("stat", p.stat), ("game", p.game)])
    }

    func lineHistory(_ p: Prop) async throws -> [LinePoint] {
        let r: LineHistoryResponse = try await get("api/linehistory", [("player", p.player), ("stat", p.stat), ("game", p.game)])
        return r.history
    }

    func oppStat(_ p: Prop) async throws -> OppStatResponse {
        try await get("api/oppstat", [("sport", p.sport), ("stat", p.stat), ("game", p.game), ("team", p.team), ("line", p.lineText)])
    }

    func nbaCard(_ p: Prop) async throws -> NBACard {
        try await get("api/nbacard", [("sport", p.sport), ("player", p.player), ("team", p.team), ("stat", p.stat)])
    }

    func zones(_ p: Prop, opp: String) async throws -> ZonesResponse {
        try await get("api/zones", [("player", p.player), ("opp", opp), ("team", p.team)])
    }

    func lineup(sport: String, teams: String) async throws -> [LineupTeam?] {
        let r: LineupResponse = try await get("api/lineup", [("sport", sport), ("teams", teams)])
        return r.lineups
    }

    func dvp(_ key: String) async throws -> DvPTable? {
        let r: DvPEnvelope<DvPTable> = try await get("api/dvp", [("sport", key)])
        return r.dvp
    }

    func dvpVs(_ key: String) async throws -> VsTable? {
        let r: DvPEnvelope<VsTable> = try await get("api/dvp", [("sport", key + "vs")])
        return r.dvp
    }

    func collegeLogos() async throws -> [String: [String: String]] {
        let r: LogosResponse = try await get("api/dvp", [("sport", "logos"), ("v", "2")])
        return r.dvp
    }

    /// ESPN's public injury feed, the same one the web board reads. No login, no cookies.
    func injuries(path: String) async throws -> [InjuryTeam] {
        guard let u = URL(string: "https://site.api.espn.com/apis/site/v2/sports/\(path)/injuries") else { return [] }
        let (data, _) = try await URLSession.shared.data(from: u)
        return try JSONDecoder().decode(InjuryResponse.self, from: data).injuries
    }

    // MARK: Watchlist and presets

    func watchlist() async throws -> [Prop] {
        let r: WatchlistResponse = try await get("api/watchlist")
        return r.items
    }

    func watchRecord() async throws -> RecordResponse { try await get("api/watchlist/record") }

    func setWatch(_ p: Prop, side: Side, on: Bool) async throws {
        var body: [String: Any] = [
            "game": p.game, "player": p.player, "stat": p.stat, "game_time": p.gameTimeRaw,
            "sport": p.sport, "team": p.team, "books": p.books, "side": side.rawValue, "on": on,
        ]
        body["line"] = p.line.map { $0 as Any } ?? NSNull()
        try await post("api/watchlist", body)
    }

    func presets() async throws -> [Preset] {
        let r: PresetsResponse = try await get("api/presets")
        return r.items
    }

    func savePreset(name: String, data: [String: Any]) async throws {
        try await post("api/presets", ["name": name, "data": data])
    }

    func deletePreset(name: String) async throws {
        try await post("api/presets", ["name": name, "del": true])
    }
}
