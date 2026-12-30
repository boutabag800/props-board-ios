import SwiftUI
import UIKit

// MARK: - Search across every sport
// With 2 or more characters in the Props search box, the board gives way to the players whose
// names match, in every sport at once, grouped by sport with a count for each. Tapping a player
// switches to that sport and puts the full name in the box, which shows the board's own cards.

@MainActor
final class SearchModel: ObservableObject {
    @Published var text = ""
    /// The sport chip: empty for All.
    @Published var chip = ""
    @Published private(set) var response: SearchResponse?
    @Published private(set) var loading = false
    @Published private(set) var failed = false
    /// The full name of the player just picked. While the box holds exactly this, the board shows.
    var chosen: String?

    private var task: Task<Void, Never>?
    private var seq = 0

    var query: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Results replace the board while the box holds 2 or more characters, until a player is picked.
    var showsResults: Bool { query.count >= 2 && query != chosen }

    /// Waits a quarter of a second, then asks; an older answer never replaces a newer one.
    func textChanged() {
        task?.cancel()
        guard showsResults else {
            seq += 1
            loading = false
            failed = false
            if query.count < 2 { response = nil; chip = "" }
            return
        }
        let q = query
        seq += 1
        let mine = seq
        loading = true
        task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            if Task.isCancelled { return }
            do {
                let r = try await API.shared.search(q)
                guard let self, mine == self.seq else { return }
                self.response = r
                self.failed = false
                self.loading = false
                if !self.chip.isEmpty && !r.sports.contains(where: { $0.sport == self.chip }) { self.chip = "" }
            } catch is CancellationError {
            } catch {
                guard let self, mine == self.seq else { return }
                self.failed = true
                self.loading = false
            }
        }
    }

    func retry() { textChanged() }
}

struct SearchResultsView: View {
    @ObservedObject var model: SearchModel
    /// The board's sport tabs in their usual order
    let order: [String]
    let pick: (SearchPlayer) -> Void
    let pickGame: (SearchGame) -> Void

    private var sports: [SearchSport] {
        guard let r = model.response else { return [] }
        return r.sports.sorted { a, b in
            let i = order.firstIndex(of: a.sport) ?? Int.max, j = order.firstIndex(of: b.sport) ?? Int.max
            return i != j ? i < j : a.sport < b.sport
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            if model.failed {
                message("Search is not answering. Try again.", retry: true)
            } else if let r = model.response {
                let games = r.games.filter { model.chip.isEmpty || $0.sport == model.chip }
                if r.sports.isEmpty && r.games.isEmpty {
                    message("Nothing matches “\(r.q)”.")
                } else {
                    if !r.sports.isEmpty { chips(r) }
                    ForEach(sports.filter { model.chip.isEmpty || $0.sport == model.chip }) { section($0, query: r.q) }
                    if !games.isEmpty { gamesSection(games) }
                }
            } else {
                ProgressView().padding(40)
            }
        }
        .accessibilityIdentifier("search.results")
    }

    private func message(_ text: String, retry: Bool = false) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 26)).foregroundStyle(Theme.mute)
            Text(text).font(.system(size: 14)).foregroundStyle(Theme.mute).multilineTextAlignment(.center)
            if retry { Button("Try Again") { model.retry() }.frame(minHeight: 44) }
        }
        .padding(40)
        .frame(maxWidth: .infinity)
    }

    private func chips(_ r: SearchResponse) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ChipButton(title: "All \(r.total)", selected: model.chip.isEmpty) { model.chip = "" }
                ForEach(sports) { s in
                    ChipButton(title: "\(Teams.sportName(s.sport)) \(s.n)", logo: Teams.leagueLogo(s.sport), selected: model.chip == s.sport) {
                        model.chip = s.sport
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }

    private func section(_ s: SearchSport, query: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(Teams.sportName(s.sport)) · \(LB.plural(s.n, "Player", "Players"))")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.mute)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 4)
            VStack(spacing: 0) {
                ForEach(Array(s.players.enumerated()), id: \.element.id) { i, p in
                    if i > 0 { Rectangle().fill(Theme.fill).frame(height: 1).padding(.leading, 56) }
                    Button { pick(p) } label: { row(p, query: query) }
                        .buttonStyle(PressStyle())
                }
            }
            .card(0)
        }
        .padding(.horizontal, 14)
    }

    private func gamesSection(_ games: [SearchGame]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Games · \(games.count)")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.mute)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 4)
            VStack(spacing: 0) {
                ForEach(Array(games.enumerated()), id: \.element.id) { i, g in
                    if i > 0 { Rectangle().fill(Theme.fill).frame(height: 1).padding(.leading, 48) }
                    Button { pickGame(g) } label: {
                        HStack(spacing: 10) {
                            LogoView(url: Teams.leagueLogo(g.sport), size: 26).frame(width: 26)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(g.game)
                                    .font(.system(size: 15)).foregroundStyle(Theme.text).lineLimit(2).minimumScaleFactor(0.8)
                                Text(Fmt.gameTime(g.gameTime)).font(.system(size: 12)).foregroundStyle(Theme.mute)
                            }
                            Spacer(minLength: 6)
                            Text(LB.plural(g.props, "Prop", "Props"))
                                .font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(Theme.mute)
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.mute)
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .card(0)
        }
        .padding(.horizontal, 14)
    }

    private func row(_ p: SearchPlayer, query: String) -> some View {
        HStack(spacing: 10) {
            PlayerBadge(name: p.player, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                highlighted(p.player, query)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if !p.team.isEmpty {
                    Text(p.team).font(.system(size: 12)).foregroundStyle(Theme.mute)
                }
            }
            Spacer(minLength: 6)
            Text(LB.plural(p.props, "Prop", "Props"))
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.mute)
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.mute)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// The name with the typed part in bold.
    private func highlighted(_ name: String, _ q: String) -> Text {
        guard let r = name.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) else { return Text(name) }
        return Text(name[name.startIndex..<r.lowerBound])
            + Text(name[r]).bold()
            + Text(name[r.upperBound...])
    }
}

// MARK: - Your Price

/// Long-press on a star: star the pick at a price bought somewhere else.
struct PriceSheet: View {
    let prop: Prop
    let side: Side
    @EnvironmentObject private var board: BoardModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var busy = false
    @State private var problem: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Your Price", subtitle: "\(prop.name) · \(side.label) \(prop.lineText) \(Fmt.prettyStat(prop.stat))") { dismiss() }
            VStack(alignment: .leading, spacing: 10) {
                TextField("35 for 35¢, or +150", text: $text)
                    .keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($focused)
                    .font(.system(size: 17, weight: .semibold))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 48)
                    .background(Theme.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .onSubmit(save)
                Text("Leave it empty to use the board's best price.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.mute)
                if let problem {
                    Text(problem).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.bad)
                }
                Button(action: save) {
                    Group {
                        if busy { ProgressView().tint(Theme.onAccent) } else { Text("Star Pick").font(.system(size: 16, weight: .semibold)) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(Theme.onAccent)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(PressStyle())
                .disabled(busy)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            Spacer(minLength: 0)
        }
        .background(Theme.bg.ignoresSafeArea())
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .onAppear { focused = true }
    }

    private func save() {
        guard !busy else { return }
        busy = true
        problem = nil
        Task {
            let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let result = await board.starWithPrice(prop, side: side, price: typed)
            busy = false
            if let result { problem = result } else { dismiss() }
        }
    }
}

extension UIApplication {
    /// Puts the keyboard away without touching the text.
    static func hideKeyboard() {
        shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
