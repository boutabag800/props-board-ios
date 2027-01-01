import SwiftUI

// MARK: - Filter By: the chip row and the sheet
// The pro cards' game filters (NBA, WNBA, NFL, NHL), drawn the way props-board-site/tests/filters_contract.md lays
// them out: a row of chips under the chart for the filters one tap away (tonight's side, tonight's two defense
// ranks, the volume chip, and behind More the rest group, Wins, Losses and All Filters), and a sheet with every
// filter in a section that folds open. The facts are in FilterBy.swift and the rules in GameFilters.swift.

/// A chip of the row that is an action, not a filter: More, Less, All Filters.
private struct ActionChip: View {
    let title: String
    let symbol: String
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                Image(systemName: symbol).font(.system(size: 10, weight: .bold))
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.mute)
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier("filterby." + id)
    }
}

/// "Filter By": the chips under the main card's chart.
struct FilterByRow: View {
    @ObservedObject var m: DetailModel
    let openSheet: () -> Void
    @State private var more = false

    private func tap(_ id: String) {
        withAnimation(.snappy(duration: 0.2)) { m.toggleFilterChip(id) }
    }

    var body: some View {
        let chips = m.filterChips
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Filter By")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if m.filterCount > 0 {
                    Button("Clear All") { withAnimation(.snappy(duration: 0.2)) { m.clearFilters() } }
                        .font(.system(size: 13, weight: .medium))
                        .accessibilityIdentifier("filterby.clear")
                }
            }
            FlowLayout(spacing: 8) {
                ForEach(chips.first) { chip in
                    CollegeChipView(chip: chip, idPrefix: "filterby.chip.") { tap(chip.id) }
                }
                if more {
                    ForEach(chips.more) { chip in
                        CollegeChipView(chip: chip, idPrefix: "filterby.chip.") { tap(chip.id) }
                    }
                    ActionChip(title: "All Filters", symbol: "slider.horizontal.3", id: "all", action: openSheet)
                }
                ActionChip(title: more ? "Less" : "More", symbol: more ? "chevron.up" : "chevron.down", id: "more") {
                    withAnimation(.snappy(duration: 0.2)) { more.toggle() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // a rank filter that is on shows its run, with the three shortcuts and the two ends to move
            if let run = m.gf.dvp {
                RankRunPanel(name: "DvP", run: run, of: m.rankCount(positional: true)) { m.gf.dvp = $0 }
            }
            if let run = m.gf.def {
                RankRunPanel(name: "DRank", run: run, of: m.rankCount(positional: false)) { m.gf.def = $0 }
            }
            if m.filtersActive {
                Text("Showing \(m.baseGames.count) of \(Fmt.games(m.data.games.count)) this season.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.mute)
                    .accessibilityIdentifier("filterby.showing")
            }
        }
    }
}

/// A run of league ranks: its words, the shortcuts (the three thirds, and in the sheet the two halves) and one slider
/// for each end.
struct RankRunPanel: View {
    /// "DvP" or "DRank"
    let name: String
    let run: ClosedRange<Int>
    /// how many clubs the ranking has
    let of: Int
    var halves = false
    /// false in the sheet while the filter is off: the controls show the whole league, and touching one switches it on
    var on = true
    let set: (ClosedRange<Int>?) -> Void

    var body: some View {
        if of >= 2 {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(name) \(Fmt.ordinal(run.lowerBound)) - \(Fmt.ordinal(run.upperBound))")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(on ? Theme.text : Theme.mute)
                    .accessibilityIdentifier("filterby.run." + name)
                FlowLayout(spacing: 8) {
                    shortcut("Strongest", FilterRules.third(0, of: of))
                    shortcut("Average", FilterRules.third(1, of: of))
                    shortcut("Weakest", FilterRules.third(2, of: of))
                    if halves {
                        shortcut("Good Defenses", FilterRules.half(good: true, of: of))
                        shortcut("Poor Defenses", FilterRules.half(good: false, of: of))
                    }
                }
                end("From", value: run.lowerBound) { v in set(v...max(v, run.upperBound)) }
                end("To", value: run.upperBound) { v in set(min(v, run.lowerBound)...v) }
            }
        }
    }

    private func shortcut(_ title: String, _ r: ClosedRange<Int>) -> some View {
        let isOn = on && run == r
        let spoken = "\(title): \(Fmt.ordinal(r.lowerBound)) to \(Fmt.ordinal(r.upperBound))"
        return CollegeChipView(chip: CollegeChip(id: name + "." + title, label: title, spoken: spoken, on: isOn), idPrefix: "filterby.run.") {
            withAnimation(.snappy(duration: 0.2)) { set(isOn ? nil : r) }
        }
    }

    private func end(_ title: String, value: Int, move: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(Theme.mute)
                .frame(width: 40, alignment: .leading)
            Slider(value: Binding(get: { Double(value) }, set: { move(min(max(Int($0.rounded()), 1), of)) }), in: 1...Double(of), step: 1)
                .tint(Theme.accent)
                .accessibilityLabel("\(name) \(title)")
                .accessibilityValue(Fmt.ordinal(value))
                .accessibilityIdentifier("filterby.run.\(name).\(title.lowercased())")
            Text("\(value)")
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
                .frame(width: 26, alignment: .trailing)
        }
    }
}

// MARK: - The sheet

/// Everything in the Filter By sheet above its two buttons.
struct FilterByPanel: View {
    @ObservedObject var m: DetailModel
    @State private var open: Set<String> = []

    private var rateColor: Color {
        guard let v = m.pct else { return Theme.mute }
        return v >= 70 ? Theme.good : v >= 50 ? Theme.mid : Theme.bad
    }

    var body: some View {
        VStack(spacing: 12) {
            summary
            PillSegmented(options: [PillOption(value: "", title: "All Games"), PillOption(value: "Home", title: "Home"), PillOption(value: "Away", title: "Away")],
                          selection: $m.homeAway)
            PillSegmented(options: DetailModel.windowKeys.map { PillOption(value: $0, title: m.shortLabel($0), spoken: m.label($0)) },
                          selection: $m.window, compact: true)
            sections
        }
    }

    /// Who and what the sheet is filtering, and what the filters leave right now.
    private var summary: some View {
        HStack(spacing: 10) {
            PlayerBadge(name: m.row.player, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(m.displayName)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text("\(m.side.label) \(m.row.lineText) \(Fmt.prettyStat(m.row.stat))")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.mute)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(m.shortLabel(m.window)) Hit Rate")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.mute)
                Text(Fmt.pct(m.pct))
                    .font(.system(size: 22, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(rateColor)
                    .contentTransition(.numericText())
                Text(Fmt.games(m.sample.count))
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(Theme.mute)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("filterby.summary")
        }
        .card()
    }

    // MARK: Sections

    private struct Fold: Identifiable {
        let id: String
        let title: String
        /// what is on inside, shown at the right of the heading ("2 On", or the secondary stat's name)
        let on: String
        let body: AnyView
    }

    private func count(_ n: Int) -> String { n > 0 ? "\(n) On" : "" }

    private var folds: [Fold] {
        var out: [Fold] = []
        let sport = m.row.sport
        let mates = m.filterMates
        if !mates.isEmpty {
            out.append(Fold(id: "players", title: "Players", on: count(m.gf.with.count + m.gf.without.count), body: AnyView(players(mates))))
        }
        if m.factsHaveResults {
            out.append(Fold(id: "games", title: "Games", on: count(m.gf.result.isEmpty ? 0 : 1), body: AnyView(results(sport))))
        }
        if m.factsHaveRest {
            out.append(Fold(id: "rest", title: "Rest", on: count(m.gf.rest.isEmpty ? 0 : 1), body: AnyView(rest(sport))))
        }
        let opps = m.filterOpponents
        if !opps.isEmpty {
            out.append(Fold(id: "opp", title: "Opponent", on: count(m.gf.opps.isEmpty ? 0 : 1), body: AnyView(opponents(opps, sport))))
        }
        let stats = m.statOptions
        if !stats.isEmpty {
            out.append(Fold(id: "stat", title: "Stat Filters", on: count(m.gf.statOn ? 1 : 0), body: AnyView(statFilter(stats))))
            out.append(Fold(id: "sec", title: "Secondary Chart", on: stats.first { $0.key == m.secondary }?.label ?? "", body: AnyView(secondary(stats))))
        }
        let ofD = m.rankCount(positional: true), ofR = m.rankCount(positional: false)
        if m.factsHaveDvP, ofD >= 2 {
            out.append(Fold(id: "dvp", title: "Defense vs Position Rank", on: count(m.gf.dvp == nil ? 0 : 1),
                            body: AnyView(RankRunPanel(name: "DvP", run: m.gf.dvp ?? 1...ofD, of: ofD, halves: true, on: m.gf.dvp != nil) { m.gf.dvp = $0 })))
        }
        if m.factsHaveDRank, ofR >= 2 {
            out.append(Fold(id: "def", title: "Overall Defense Rank", on: count(m.gf.def == nil ? 0 : 1),
                            body: AnyView(RankRunPanel(name: "DRank", run: m.gf.def ?? 1...ofR, of: ofR, halves: true, on: m.gf.def != nil) { m.gf.def = $0 })))
        }
        return out
    }

    @ViewBuilder
    private var sections: some View {
        let all = folds
        if all.isEmpty {
            Text("No more filters for this card yet.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.mute)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(all.enumerated()), id: \.element.id) { i, fold in
                    let isOpen = open.contains(fold.id)
                    VStack(spacing: 0) {
                        if i > 0 { Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1) }
                        Button {
                            withAnimation(.snappy(duration: 0.22)) { if isOpen { open.remove(fold.id) } else { open.insert(fold.id) } }
                        } label: {
                            HStack(spacing: 8) {
                                Text(fold.title)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Theme.text)
                                Spacer(minLength: 8)
                                if !fold.on.isEmpty {
                                    Text(fold.on)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(Theme.link)
                                }
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(Theme.mute)
                                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel(fold.on.isEmpty ? fold.title : "\(fold.title), \(fold.on)")
                        .accessibilityValue(isOpen ? "Open" : "Closed")
                        .accessibilityIdentifier("filterby.fold." + fold.id)
                        if isOpen {
                            fold.body
                                .padding(.horizontal, 14)
                                .padding(.bottom, 14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .card(0)
        }
    }

    private func chip(_ id: String, _ title: String, on: Bool, spoken: String? = nil, action: @escaping () -> Void) -> some View {
        CollegeChipView(chip: CollegeChip(id: id, label: title, spoken: spoken ?? title, on: on), idPrefix: "filterby.sheet.") {
            withAnimation(.snappy(duration: 0.2)) { action() }
        }
    }

    private func players(_ mates: [Mate]) -> some View {
        VStack(spacing: 8) {
            ForEach(mates) { mate in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(Fmt.playerName(mate.player))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if !mate.pos.isEmpty {
                            Text(mate.pos.uppercased()).font(.system(size: 11)).foregroundStyle(Theme.mute)
                        }
                    }
                    Spacer(minLength: 8)
                    chip("with." + mate.player, "With", on: m.gf.with.contains(mate.player), spoken: "With \(mate.player)") { m.setMate(mate.player, with: true) }
                    chip("wo." + mate.player, "W/O", on: m.gf.without.contains(mate.player), spoken: "Without \(mate.player)") { m.setMate(mate.player, with: false) }
                }
            }
        }
    }

    private func results(_ sport: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            FlowLayout(spacing: 8) {
                chip("W", "Wins", on: m.gf.result == "W") { m.toggleFilterChip("W") }
                chip("L", "Losses", on: m.gf.result == "L") { m.toggleFilterChip("L") }
            }
            if !m.gf.result.isEmpty {
                Text(m.gf.result == "W" ? "Won By" : "Lost By")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.mute)
                FlowLayout(spacing: 8) {
                    ForEach(FilterRules.marginBuckets(sport)) { b in
                        chip("margin." + b.id, b.title, on: m.gf.margin == b.id) { m.gf.margin = m.gf.margin == b.id ? "" : b.id }
                    }
                }
            }
        }
    }

    private func rest(_ sport: String) -> some View {
        let current = m.tonightRest?.id
        return FlowLayout(spacing: 8) {
            ForEach(FilterRules.restBuckets(sport)) { b in
                chip("rest." + b.id, b.id == current ? "\(b.title) (Current)" : b.title, on: m.gf.rest == b.id) {
                    m.gf.rest = m.gf.rest == b.id ? "" : b.id
                }
            }
        }
    }

    private func opponents(_ opps: [String], _ sport: String) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(opps, id: \.self) { o in
                chip("opp." + o, Teams.display(o, sport: sport), on: m.gf.opps.contains(o), spoken: "Against \(Teams.display(o, sport: sport))") {
                    if m.gf.opps.contains(o) { m.gf.opps.remove(o) } else { m.gf.opps.insert(o) }
                }
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
    }

    private func statFilter(_ stats: [DetailModel.StatOption]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                label("Stat")
                Spacer()
                Picker("Stat Filter", selection: Binding(get: { m.gf.stat }, set: { m.gf.stat = $0; m.gf.statMin = nil; m.gf.statMax = nil })) {
                    Text("None").tag("")
                    ForEach(stats) { s in Text(s.label).tag(s.key) }
                }
                .labelsHidden()
                .accessibilityIdentifier("filterby.stat")
            }
            if !m.gf.stat.isEmpty {
                if let b = m.statBounds(m.gf.stat) {
                    let span = b.upperBound - b.lowerBound
                    let step: Double = span > 100 ? 10 : span > 30 ? 5 : 1
                    let lo = m.gf.statMin ?? b.lowerBound, hi = m.gf.statMax ?? b.upperBound
                    endRow("Least", value: lo, canUp: lo < hi, canDown: lo > b.lowerBound,
                           up: { m.gf.statMin = min((lo / step).rounded(.down) * step + step, hi) },
                           down: { let v = (lo / step).rounded(.up) * step - step; m.gf.statMin = v <= b.lowerBound ? nil : v })
                    endRow("Most", value: hi, canUp: hi < b.upperBound, canDown: hi > lo,
                           up: { let v = (hi / step).rounded(.down) * step + step; m.gf.statMax = v >= b.upperBound ? nil : v },
                           down: { m.gf.statMax = max((hi / step).rounded(.up) * step - step, lo) })
                    Text("Games with no number for this stat are left out.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.mute)
                } else {
                    Text("No numbers for this stat yet.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.mute)
                }
            }
        }
    }

    /// One end of the Stat Filter: a step lands on round numbers and stops at the other end and at the season's own range.
    private func endRow(_ title: String, value: Double, canUp: Bool, canDown: Bool, up: @escaping () -> Void, down: @escaping () -> Void) -> some View {
        Stepper(label: {
            HStack {
                Text(title).font(.system(size: 14)).foregroundStyle(Theme.text)
                Spacer()
                Text(Fmt.num(value)).font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.text)
            }
        }, onIncrement: canUp ? up : nil, onDecrement: canDown ? down : nil)
        .accessibilityLabel(title)
        .accessibilityValue(Fmt.num(value))
        .accessibilityIdentifier("filterby.stat.\(title.lowercased())")
    }

    private func secondary(_ stats: [DetailModel.StatOption]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                label("Stat")
                Spacer()
                Picker("Secondary Chart", selection: $m.secondary) {
                    Text("None").tag("")
                    ForEach(stats) { s in Text(s.label).tag(s.key) }
                }
                .labelsHidden()
                .accessibilityIdentifier("filterby.secondary")
            }
            Text("Draws this stat as dots over the bars, on a scale of its own.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.mute)
        }
    }
}

/// The sheet's two buttons: Reset switches every filter off, View closes the sheet.
struct FilterByButtons: View {
    @ObservedObject var m: DetailModel
    let done: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.snappy(duration: 0.2)) { m.clearFilters() }
            } label: {
                Text("Reset")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(m.filterCount > 0 || !m.secondary.isEmpty ? Theme.text : Theme.mute)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .panelFill(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(PressStyle())
            .disabled(m.filterCount == 0 && m.secondary.isEmpty)
            .accessibilityIdentifier("filterby.reset")
            Button(action: done) {
                Text("View")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .accentFill(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("filterby.view")
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(Theme.bg)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line.opacity(0.7)).frame(height: 1) }
    }
}
