import SwiftUI

// MARK: - Leaderboard
// The standings for My Picks: Today, This Week and All Time, with arrows to earlier days and weeks.
// Everyone starts each pick with 1 unit; the boards rank by units won.

@MainActor
final class LeaderboardModel: ObservableObject {
    @Published private(set) var board = "day"
    /// A day inside the round shown; nil is the current round.
    @Published private(set) var date: String?
    @Published private(set) var data: LBBoard?
    @Published private(set) var failed = false
    @Published var guessText = ""
    @Published var guessNote: (text: String, ok: Bool)?
    @Published private(set) var savingGuess = false
    private var seq = 0

    /// What `.task(id:)` watches.
    var key: String { board + "|" + (date ?? "") }

    func setBoard(_ b: String) {
        guard b != board else { return }
        board = b
        date = nil
        data = nil
        failed = false
        guessNote = nil
    }

    func go(to day: String?) {
        guard let day else { return }
        date = day
        guessNote = nil
    }

    func goCurrent() { date = nil }

    func load() async {
        seq += 1
        let mine = seq
        let wanted = (board: board, date: date)
        do {
            let r = try await API.shared.lbBoard(wanted.board, date: wanted.date)
            guard mine == seq else { return }
            data = r
            failed = false
            if let g = r.finale?.mine { if guessText.isEmpty || r.finale?.open == false { guessText = String(g) } }
        } catch is CancellationError {
        } catch APIError.unauthorized {
        } catch {
            guard mine == seq else { return }
            failed = true
        }
    }

    func saveGuess() async {
        guard let n = Int(guessText.trimmingCharacters(in: .whitespaces)), (0...999).contains(n) else {
            guessNote = ("Enter a whole number from 0 to 999.", false)
            return
        }
        savingGuess = true
        defer { savingGuess = false }
        do {
            try await API.shared.lbGuess(n)
            guessNote = ("Guess saved.", true)
            await load()
        } catch {
            guessNote = (LB.sentence(error), false)
        }
    }
}

struct LeaderboardView: View {
    @StateObject private var model = LeaderboardModel()
    @State private var ownVisible = false
    @FocusState private var guessFocused: Bool

    private var boardBinding: Binding<String> {
        Binding(get: { model.board }, set: { model.setBoard($0) })
    }

    private var me: LBRow? { model.data?.rows.first { $0.me } }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                PillSegmented(options: [PillOption(value: "day", title: "Today"),
                                        PillOption(value: "week", title: "This Week"),
                                        PillOption(value: "all", title: "All Time")],
                              selection: boardBinding)
                header
                if let d = model.data {
                    if d.board == "week" { finaleCard(d) }
                    if d.rows.isEmpty {
                        empty
                    } else {
                        ForEach(d.rows) { row in
                            NavigationLink(value: LBPerson(id: row.u, name: row.name, avatar: row.avatar)) {
                                LBRowView(row: row, showGuess: d.finale.map { !$0.open } ?? false)
                            }
                            .buttonStyle(.plain)
                            .onAppear { if row.me { ownVisible = true } }
                            .onDisappear { if row.me { ownVisible = false } }
                        }
                    }
                } else if model.failed {
                    VStack(spacing: 8) {
                        Image(systemName: "trophy").font(.system(size: 26)).foregroundStyle(Theme.mute)
                        Text("The leaderboard is not answering. Try again.")
                            .font(.system(size: 14)).foregroundStyle(Theme.mute).multilineTextAlignment(.center)
                        Button("Try Again") { Task { await model.load() } }.frame(minHeight: 44)
                    }
                    .padding(40)
                } else {
                    ProgressView().padding(40)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.bg.ignoresSafeArea())
        .refreshable { await model.load() }
        .task(id: model.key) { await model.load() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // the person's own row stays in view when it has scrolled away
            if let me, !ownVisible {
                NavigationLink(value: LBPerson(id: me.u, name: me.name, avatar: me.avatar)) {
                    LBRowView(row: me, showGuess: model.data?.finale.map { !$0.open } ?? false)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(.bar)
            }
        }
        // the guess box is a number pad, which has no key that puts the keyboard away
        .keyboardDoneBar()
    }

    // MARK: Round title and arrows

    private var header: some View {
        let d = model.data
        let isAll = model.board == "all"
        return HStack(spacing: 4) {
            if !isAll {
                arrow("chevron.left", label: "Earlier", enabled: d?.prev != nil) { model.go(to: d?.prev) }
            }
            VStack(spacing: 1) {
                HStack(spacing: 6) {
                    Text(d?.title ?? placeholderTitle)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if let d, d.live, !isAll { TagText(text: "LIVE", color: Theme.good) }
                }
                if let range = d?.rangeText {
                    Text(range).font(.system(size: 12)).foregroundStyle(Theme.mute)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if !isAll {
                arrow("chevron.right", label: "Later", enabled: d?.next != nil) { model.go(to: d?.next) }
            }
            InfoButton(ref: InfoRef(key: "lbRules", ctx: InfoContext()))
        }
        .padding(.top, 2)
    }

    private var placeholderTitle: String {
        switch model.board {
        case "week": return "This Week"
        case "all": return "All Time"
        default: return "Today"
        }
    }

    private func arrow(_ icon: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(enabled ? Theme.text : Theme.mute.opacity(0.35))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "trophy").font(.system(size: 26)).foregroundStyle(Theme.mute)
            Text("No picks on this board yet. Star a prop before its game starts to get on it.")
                .font(.system(size: 14)).foregroundStyle(Theme.mute).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(40)
    }

    // MARK: The finale

    @ViewBuilder
    private func finaleCard(_ d: LBBoard) -> some View {
        if let f = d.finale {
            VStack(alignment: .leading, spacing: 8) {
                Text("Tiebreaker: guess the combined score of \(f.game)")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(Fmt.gameTime(f.gameTime))
                    .font(.system(size: 12)).foregroundStyle(Theme.mute)
                if let total = f.total {
                    Text("Final combined score: \(total)")
                        .font(.system(size: 15, weight: .bold)).monospacedDigit().foregroundStyle(Theme.text)
                    if let mine = f.mine {
                        Text("Your guess: \(mine)").font(.system(size: 13)).foregroundStyle(Theme.mute)
                    }
                } else if f.open {
                    HStack(spacing: 8) {
                        TextField("Your guess", text: $model.guessText)
                            .keyboardType(.numberPad)
                            .focused($guessFocused)
                            .numberPadInUse(guessFocused)
                            .font(.system(size: 17, weight: .semibold))
                            .monospacedDigit()
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(Theme.chip, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .onChange(of: model.guessText) { _, new in
                                let digits = String(new.filter(\.isNumber).prefix(3))
                                if digits != new { model.guessText = digits }
                            }
                        Button {
                            guessFocused = false
                            Task { await model.saveGuess() }
                        } label: {
                            Group {
                                if model.savingGuess { ProgressView().tint(Theme.onAccent) } else { Text("Save Guess").font(.system(size: 15, weight: .semibold)) }
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .foregroundStyle(Theme.onAccent)
                            .accentFill(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(PressStyle())
                        .disabled(model.savingGuess)
                    }
                } else {
                    // the game has started: guesses are in, the total is not known yet
                    Text(f.mine.map { "Your guess: \($0). The final score is not in yet." } ?? "Guesses are closed. The final score is not in yet.")
                        .font(.system(size: 13)).foregroundStyle(Theme.mute)
                }
                if let note = model.guessNote, f.open {
                    Text(note.text).font(.system(size: 13, weight: .medium)).foregroundStyle(note.ok ? Theme.good : Theme.bad)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        } else if d.live {
            Text("The finale is picked once Monday's games are posted.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.mute)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
        }
    }
}

// MARK: - One standing

struct LBRowView: View {
    let row: LBRow
    let showGuess: Bool

    private var medal: String? {
        switch row.rank {
        case 1: return "🥇"
        case 2: return "🥈"
        case 3: return "🥉"
        default: return nil
        }
    }

    private var lockMark: (text: String, spoken: String)? {
        switch row.lock {
        case "hit": return ("🔒✅", "Lock hit")
        case "miss": return ("🔒❌", "Lock missed")
        case "pending": return ("🔒⏳", "Lock pending")
        case "void": return ("🔒➖", "Lock void")
        default: return nil
        }
    }

    private var detail: String {
        var parts = [row.record]
        if row.pending > 0 { parts.append("\(row.pending) pending") }
        if showGuess, let g = row.guess { parts.append("Guess \(Fmt.num(g))") }
        return parts.joined(separator: " · ")
    }

    private var tone: Color { row.net > 0 ? Theme.good : row.net < 0 ? Theme.bad : Theme.text }

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let medal {
                    Text(medal).font(.system(size: 24))
                } else {
                    Text("\(row.rank)").font(.system(size: 16, weight: .bold)).monospacedDigit().foregroundStyle(Theme.mute)
                }
            }
            .frame(width: 32)
            AvatarView(url: row.avatar, name: row.name, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(row.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    if let mark = lockMark {
                        Text(mark.text).font(.system(size: 12)).accessibilityLabel(mark.spoken)
                    }
                }
                Text(detail)
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(Theme.mute)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                Text(LB.units(row.net))
                    .font(.system(size: 18, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(tone)
                Text("ROI \(LB.roi(row.roi))")
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(Theme.mute)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .background(row.me ? Theme.accent.opacity(0.14) : Theme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(row.me ? Theme.accent.opacity(0.7) : Theme.edge, lineWidth: row.me ? 1.5 : Theme.edgeWidth))
        .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rank \(row.rank), \(row.name)\(row.me ? ", you" : ""), \(LB.units(row.net)) units, ROI \(LB.roi(row.roi)), record \(row.record)\(row.pending > 0 ? ", \(row.pending) pending" : "")")
        .accessibilityAddTraits(.isButton)
    }
}
