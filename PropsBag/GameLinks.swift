import SwiftUI

// MARK: - Opening a game from a row or a chip
// A Game Log row (a player's game, found by its date and opponent) and a Past Games chip (a game found by its id)
// open the same game page a bar of the chart opens. The page is asked for first and pushed only when the server has
// one; when it has none, a short alert says so and the row or chip remembers it. The words are those of
// props-board-site/tests/game_links_contract.md, sections 2 and 3.

@MainActor
final class GameOpener: ObservableObject {
    @Published var route: GameRoute?
    @Published var showAlert = false
    @Published private(set) var alertTitle = "No Game Page"
    @Published private(set) var alertMessage = "This game's page isn't available."
    /// keys that were asked about, answered, and have no page
    private var missing = Set<String>()
    private var task: Task<Void, Never>?

    /// A game of a player's log: the page the chart's bar would open.
    func open(args: GamePageArgs) {
        let key = [args.sport, args.player, args.date, args.opp, args.window, String(args.newer)].joined(separator: "|")
        open(key: key) { GamePageModel(args: args) }
    }

    /// A game found by its id, with no player of its own.
    func open(sport: String, id: String) {
        open(key: "id|" + sport + "|" + id) { GamePageModel(sport: sport, gameID: id) }
    }

    private func open(key: String, make: @escaping () -> GamePageModel) {
        if missing.contains(key) { notAvailable(); return }
        task?.cancel()
        task = Task {
            let page = make()
            await page.load()
            if Task.isCancelled { return }
            if page.game != nil {
                route = GameRoute(model: page)
            } else if page.phase == .ready {
                missing.insert(key)   // answered, and there is none; a request that failed is asked again on the next tap
                notAvailable()
            } else if case .failed(let message) = page.phase {
                alertTitle = "Couldn't Load Game"
                alertMessage = message
                showAlert = true
            }
        }
    }

    private func notAvailable() {
        alertTitle = "No Game Page"
        alertMessage = "This game's page isn't available."
        showAlert = true
    }
}

private struct GameOpenerHost: ViewModifier {
    @ObservedObject var opener: GameOpener

    func body(content: Content) -> some View {
        content
            .navigationDestination(item: $opener.route) { GamePage(model: $0.model).loudBack() }
            .alert(opener.alertTitle, isPresented: $opener.showAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(opener.alertMessage)
            }
    }
}

extension View {
    /// Pushes the game pages `opener` finds, and says so when there is none.
    func gameOpener(_ opener: GameOpener) -> some View { modifier(GameOpenerHost(opener: opener)) }
}

extension DetailModel {
    /// The page for a Game Log row, asked for the way a bar of the chart asks: the row's date and opponent, window "cur".
    /// nil for a sport without game pages or a row whose tag has no date or opponent.
    func gameArgs(tag: String, newer: Int, siblings: [Prop], info: InfoRef) -> GamePageArgs? {
        guard GamePageArgs.supports(row.sport) else { return nil }
        let parts = tag.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 3, !parts[0].isEmpty, !parts[2].isEmpty else { return nil }
        var lines: [String: Double] = [:]
        for p in siblings.filter({ $0.isMain }) + siblings {
            let k = GameStats.norm(p.stat)
            if lines[k] == nil, let l = p.line { lines[k] = l }
        }
        return GamePageArgs(sport: row.sport, player: row.player, displayName: displayName, team: row.team,
                            date: parts[0], opp: parts[2], ha: parts[1], window: "cur",
                            newer: newer, stat: row.stat, line: row.line, lines: lines, info: info)
    }
}
