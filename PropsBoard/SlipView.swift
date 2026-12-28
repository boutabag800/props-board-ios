import SwiftUI

/// "My picks": the slip borrowed from Outlier. Collect props, choose which book's price to
/// track, and see what they come to as one parlay. Kept on this device; nothing is placed anywhere.
struct SlipView: View {
    @EnvironmentObject private var slip: SlipStore
    @EnvironmentObject private var prefs: Prefs
    @State private var confirmClear = false
    @State private var stakeText = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if slip.picks.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "checklist").font(.system(size: 26)).foregroundStyle(Theme.mute)
                            Text("No picks yet.\nTap the + on any prop to add it here.")
                                .font(.system(size: 14)).foregroundStyle(Theme.mute).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(40)
                    } else {
                        ForEach(slip.picks) { pick in pickCard(pick) }
                        totals
                        Text("For tracking only. Props doesn't place bets, and prices can change before you bet. Books price same-game picks differently from the simple product shown here.")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.mute)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("My picks")
            .toolbar {
                if !slip.picks.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Clear") { confirmClear = true }
                    }
                }
            }
            .confirmationDialog("Remove all \(slip.picks.count) picks?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear my picks", role: .destructive) { slip.clear() }
                Button("Cancel", role: .cancel) {}
            }
            .onAppear { stakeText = Fmt.num(slip.stake) }
        }
    }

    private func pickCard(_ pick: SlipPick) -> some View {
        HStack(spacing: 10) {
            PlayerBadge(name: pick.player, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(pick.player).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                HStack(spacing: 4) {
                    Text(pick.side.letter).font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.good)
                    Text("\(Fmt.num(pick.line)) \(Fmt.prettyStat(pick.stat))")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.8)
                }
                Text("\(pick.matchup ?? pick.game) · \(Fmt.compactTime(pick.gameTime))")
                    .font(.system(size: 11)).foregroundStyle(Theme.mute).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 6)
            Menu {
                Picker("Book", selection: Binding(get: { pick.book }, set: { slip.setBook(pick.id, book: $0) })) {
                    ForEach(pick.options, id: \.book) { o in
                        Text("\(Books.name(o.book))  \(prefs.price(o.odds))").tag(o.book)
                    }
                }
            } label: {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(prefs.price(pick.odds)).font(.system(size: 16, weight: .bold)).monospacedDigit().foregroundStyle(Theme.text)
                    HStack(spacing: 2) {
                        Text(Books.abbr(pick.book))
                        if pick.options.count > 1 { Image(systemName: "chevron.up.chevron.down").font(.system(size: 8)) }
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.mute)
                }
            }
            .accessibilityLabel("\(Books.name(pick.book)) \(prefs.price(pick.odds)). Change book.")
            Button {
                slip.remove(pick.id)
            } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.mute).frame(width: 30, height: 34)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove pick")
        }
        .card(10)
    }

    private var totals: some View {
        VStack(spacing: 10) {
            CardTitle(text: slip.picks.count == 1 ? "1 pick" : "\(slip.picks.count) picks as one parlay")
            if let d = slip.parlayDecimal {
                row("Parlay odds", "\(Odds.american(fromDecimal: d))  (\(String(format: "%.2f", d)))")
                row("Break-even chance", "\(Fmt.f1(100 / d))%")
                HStack {
                    Text("Stake").font(.system(size: 14)).foregroundStyle(Theme.text)
                    Spacer()
                    TextField("10", text: $stakeText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 100)
                        .onChange(of: stakeText) { _, new in
                            if let v = Double(new), v >= 0 { slip.stake = v }
                        }
                }
                row("Would return", String(format: "%.2f", slip.stake * d), strong: true)
                row("Profit", String(format: "%.2f", slip.stake * (d - 1)))
            } else {
                Text("One of these picks has no price right now, so the parlay can't be worked out.")
                    .font(.system(size: 13)).foregroundStyle(Theme.mute)
            }
            if slip.sameGameCount > 0 {
                Label("\(slip.sameGameCount == 1 ? "One game has" : "\(slip.sameGameCount) games have") more than one pick. Those results are related, so the real price will differ.", systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.mid)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .card()
    }

    private func row(_ label: String, _ value: String, strong: Bool = false) -> some View {
        HStack {
            Text(label).font(.system(size: 14)).foregroundStyle(Theme.text)
            Spacer()
            Text(value).font(.system(size: strong ? 17 : 14, weight: strong ? .bold : .semibold)).monospacedDigit().foregroundStyle(Theme.text)
        }
    }
}
