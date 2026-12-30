import SwiftUI

// MARK: - Soccer cards
// What the player card adds for the Champions League and MLS: the "Filter By" chips (venue and competition)
// and the soccer controls of the Game Filters sheet (Venue, Competition, Stat Filter). The chips and the
// sheet are two views of the same settings, which live in `DetailModel`. The rules behind all of it are
// in SoccerModels.swift.

extension DetailModel {
    /// The three soccer filters as they are set now.
    var soccerFilter: SoccerFilter {
        SoccerFilter(venue: homeAway, comp: scComp, stat: scStat, from: scFrom, to: scTo)
    }

    /// The words an information card fills in on a soccer card: the opponent's name, as the table spells it.
    func soccerInfo(_ key: String) -> InfoRef {
        var ctx = infoContext
        if let n = soccer?.next, !n.oppName.isEmpty { ctx.opp = n.oppName }
        return InfoRef(key: key, ctx: ctx)
    }

    /// The chips this card has, in order, each only when it has something to show.
    var soccerChips: [CollegeChip] {
        guard soccerAdapter, canFilter, let p = soccer else { return [] }
        var out: [CollegeChip] = []
        if let v = Soccer.venueChip(p) {
            out.append(CollegeChip(id: "venue", label: v, spoken: "\(v) games", on: homeAway == v))
        }
        if let c = Soccer.competitionChip(p) {
            out.append(CollegeChip(id: "comp", label: c.name, spoken: "\(c.name) games", on: scComp == c.slug))
        }
        return out
    }

    func toggleSoccerChip(_ id: String) {
        guard let p = soccer else { return }
        withAnimation(.snappy(duration: 0.2)) {
            if id == "venue", let v = Soccer.venueChip(p) {
                homeAway = homeAway == v ? "" : v
            } else if id == "comp", let c = Soccer.competitionChip(p) {
                scComp = scComp == c.slug ? "" : c.slug
            }
        }
    }

    /// Picks the stat of the Stat Filter ("" for none). The range starts at the smallest and largest number.
    func setSoccerStat(_ key: String) {
        scStat = key
        scFrom = nil
        scTo = nil
    }
}

// MARK: - Filter By

/// The "Filter By" card, under the numbers and the chart it filters.
struct SoccerFilterCard: View {
    @ObservedObject var m: DetailModel

    @ViewBuilder
    private func chipViews(_ chips: [CollegeChip]) -> some View {
        ForEach(chips) { chip in
            CollegeChipView(chip: chip) { m.toggleSoccerChip(chip.id) }
        }
    }

    var body: some View {
        let chips = m.soccerChips
        if !chips.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "Filter By", info: m.soccerInfo("scFilter"))
                // at most two chips: side by side when they fit, else one under the other
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { chipViews(chips) }
                    VStack(alignment: .leading, spacing: 8) { chipViews(chips) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .card()
        }
    }
}

// MARK: - Game Filters

/// The controls of the Game Filters sheet for a soccer card: Venue, Competition and Stat Filter, and nothing else.
struct SoccerFilterControls: View {
    @ObservedObject var m: DetailModel

    var body: some View {
        if let p = m.soccer {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    label("Venue")
                    PillSegmented(options: [PillOption(value: "", title: "All Games"), PillOption(value: "Home", title: "Home Games"),
                                            PillOption(value: "Away", title: "Away Games")],
                                  selection: $m.homeAway)
                }
                if p.comps.count > 1 {
                    HStack {
                        label("Competition")
                        Spacer()
                        Picker("Competition", selection: $m.scComp) {
                            Text("All").tag("")
                            ForEach(p.comps, id: \.slug) { c in Text(c.name).tag(c.slug) }
                        }
                        .labelsHidden()
                        .accessibilityIdentifier("soccer.competition")
                    }
                }
                HStack {
                    label("Stat Filter")
                    Spacer()
                    Picker("Stat Filter", selection: Binding(get: { m.scStat }, set: { m.setSoccerStat($0) })) {
                        Text("None").tag("")
                        ForEach(Soccer.filterStats, id: \.key) { s in Text(s.title).tag(s.key) }
                    }
                    .labelsHidden()
                    .accessibilityIdentifier("soccer.stat")
                }
                if !m.scStat.isEmpty { statFilter(p) }
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
    }

    @ViewBuilder
    private func statFilter(_ p: SoccerPlayer) -> some View {
        if let b = Soccer.bounds(p, stat: m.scStat), let r = Soccer.range(p, m.soccerFilter) {
            let bars = Soccer.chart(p, m.soccerFilter)
            VStack(alignment: .leading, spacing: 8) {
                SoccerStatChart(bars: bars, stat: Soccer.filterTitle(m.scStat))
                // minutes move five at a time (25, 30, 35 ...), every other stat one at a time
                let step = m.scStat == "minutes" ? 5 : 1
                rangeRow("From", value: r.from, range: b.lo...max(r.to, b.lo), step: step) { m.scFrom = $0 <= b.lo ? nil : $0 }
                rangeRow("To", value: r.to, range: min(r.from, b.hi)...b.hi, step: step) { m.scTo = $0 >= b.hi ? nil : $0 }
            }
        } else {
            Text("No numbers for this stat yet.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.mute)
        }
    }

    /// One end of the range. A step lands on round numbers and always stops exactly at either end of `range`.
    private func rangeRow(_ title: String, value: Int, range: ClosedRange<Int>, step: Int, set: @escaping (Int) -> Void) -> some View {
        let up = min((value / step + 1) * step, range.upperBound)
        let down = max(((value - 1) / step) * step, range.lowerBound)
        return Stepper(label: {
            HStack {
                Text(title).font(.system(size: 14)).foregroundStyle(Theme.text)
                Spacer()
                Text("\(value)").font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.text)
            }
        }, onIncrement: value < range.upperBound ? { set(up) } : nil, onDecrement: value > range.lowerBound ? { set(down) } : nil)
        .accessibilityLabel(title)
        .accessibilityValue("\(value)")
        .accessibilityIdentifier("soccer.range.\(title.lowercased())")
    }
}

/// One stat of one player, game by game, oldest to newest. A game the range keeps is full color, one it leaves out is dimmed.
/// Every game fits on one screen: a long season gets narrower bars and smaller numbers.
struct SoccerStatChart: View {
    let bars: [Soccer.ChartBar]
    let stat: String

    private let plot: CGFloat = 80
    private let numberRoom: CGFloat = 14

    var body: some View {
        let top = max(bars.compactMap(\.value).max() ?? 1, 1)
        let gap: CGFloat = bars.count > 30 ? 1 : 2
        VStack(spacing: 4) {
            HStack(alignment: .bottom, spacing: gap) {
                ForEach(bars) { b in
                    VStack(spacing: 2) {
                        Text(b.value.map { Fmt.num($0) } ?? "–")
                            .font(.system(size: bars.count > 26 ? 8 : 9, weight: .semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .foregroundStyle(Theme.text)
                        UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 1, bottomTrailingRadius: 1, topTrailingRadius: 3, style: .continuous)
                            .fill(b.value == nil ? Theme.mute : Theme.accent)
                            .frame(height: max(2, CGFloat((b.value ?? 0) / top) * plot))
                    }
                    .frame(maxWidth: bars.count < 6 ? 40 : .infinity, alignment: .bottom)
                    .frame(maxWidth: .infinity)
                    .opacity(b.inRange ? 1 : 0.28)
                }
            }
            .frame(height: plot + numberRoom + 2, alignment: .bottom)
            Text("oldest ← games → newest")
                .font(.system(size: 11))
                .foregroundStyle(Theme.mute)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stat) by game, oldest to newest: " + bars.map { b in
            "\(b.label) \(b.value.map { Fmt.num($0) } ?? "no minutes")\(b.inRange ? "" : ", outside the range")"
        }.joined(separator: "; "))
        .accessibilityIdentifier("soccer.chart")
    }
}
