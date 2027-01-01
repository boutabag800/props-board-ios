import SwiftUI

// MARK: - My Picks: price, locks and slips
// The pieces the leaderboard adds to My Picks. MyPicksView owns the state and the calls; these
// views only draw and report taps.

/// The Lock control: a menu on a pick or slip that can still be locked, else just the tag.
struct LockMenu: View {
    /// "d", "w" or nil
    let current: String?
    let canChange: Bool
    let set: (String) -> Void

    static func name(_ lk: String?) -> String? {
        switch lk {
        case "d": return "Lock Of The Day"
        case "w": return "Lock Of The Week"
        default: return nil
        }
    }

    var body: some View {
        if canChange {
            Menu {
                Button("Lock Of The Day (2x)") { set("d") }
                Button("Lock Of The Week (3x)") { set("w") }
                if current != nil { Button("Remove Lock", role: .destructive) { set("") } }
            } label: {
                chip(current.flatMap(LockMenu.name).map { "🔒 \($0)" } ?? "🔓 Lock", filled: current != nil)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(current.flatMap(LockMenu.name).map { "\($0). Change lock" } ?? "Lock")
        } else if let n = LockMenu.name(current) {
            chip("🔒 \(n)", filled: true)
        }
    }

    private func chip(_ text: String, filled: Bool) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(filled ? Theme.gold : Theme.text)
            // Every label here starts with a padlock emoji, and that glyph carries about 3 points of empty space on its
            // left. A little less room before it and a little more after puts what is drawn in the capsule's middle.
            .padding(.leading, 8.5)
            .padding(.trailing, 11.5)
            .frame(minHeight: 28)
            .background(filled ? Theme.gold.opacity(0.16) : Theme.chip, in: Capsule())
    }
}

/// Under a pick: the price kept for it, its lock, and why it is not on the leaderboard.
struct PickExtrasView: View {
    let price: String?
    let typed: Bool
    let lockable: Bool
    let lock: String?
    let inSlip: Bool
    /// "Not on the leaderboard: ..." when the pick does not count
    let note: String?
    let setLock: (String) -> Void

    var hasContent: Bool { price != nil || lockable || lock != nil || inSlip || note != nil }

    var body: some View {
        if hasContent {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    if let price {
                        HStack(spacing: 5) {
                            Text("Price").font(.system(size: 12)).foregroundStyle(Theme.mute)
                            Text(price).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.text)
                            if typed { TagText(text: "TYPED") }
                        }
                    }
                    if inSlip { TagText(text: "IN A SLIP", color: Theme.link) }
                    Spacer(minLength: 0)
                    LockMenu(current: lock, canChange: lockable, set: setLock)
                }
                if let note {
                    Text(note).font(.system(size: 12)).foregroundStyle(Theme.mute)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 6)
            .overlay(alignment: .top) { Rectangle().fill(Theme.fill).frame(height: 1) }
        }
    }
}

/// A slip on My Picks: its legs, how it stands, the Lock control, and Break Slip while it can be broken.
struct SlipCardView: View {
    let slip: LBSlip
    let setLock: (String) -> Void
    let breakSlip: () -> Void

    private var tone: Color { slip.state == "hit" ? Theme.good : slip.state == "miss" ? Theme.bad : Theme.mute }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(slip.legs.count)-Pick Slip · pays \(Fmt.num(slip.mult))x")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                Spacer(minLength: 6)
                Text(slip.stateText)
                    .font(.system(size: 12, weight: .bold))
                    .monospacedDigit()
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .foregroundStyle(tone)
                    .background(tone.opacity(0.16), in: Capsule())
            }
            ForEach(Array(slip.legs.enumerated()), id: \.offset) { _, leg in
                HStack(alignment: .top, spacing: 8) {
                    Text(mark(leg.result)).font(.system(size: 13)).frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(Fmt.playerName(leg.player)) · \(Fmt.prettyStat(leg.stat))")
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.8)
                        Text("\(leg.side == "under" ? "Under" : "Over") \(Fmt.num(leg.line)) · \(Fmt.gameTime(Fmt.parseISO(leg.gameTime)))")
                            .font(.system(size: 12)).foregroundStyle(Theme.mute).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if slip.canLock || slip.lk != nil || slip.canBreak {
                HStack(spacing: 8) {
                    LockMenu(current: slip.lk, canChange: slip.canLock, set: setLock)
                    Spacer(minLength: 0)
                    if slip.canBreak {
                        Button("Break Slip", role: .destructive, action: breakSlip)
                            .font(.system(size: 14, weight: .semibold))
                            .frame(minHeight: 44)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func mark(_ result: String) -> String {
        switch result {
        case "hit": return "✅"
        case "miss": return "❌"
        case "push", "dnp": return "➖"
        default: return "⏳"
        }
    }
}

/// The pending picks as a checklist for making a slip.
struct SlipBuilderView: View {
    let rows: [Prop]
    let metas: [String: PickMeta]
    let side: (Prop) -> Side
    let mult: (Int) -> Double?
    @Binding var ticked: Set<String>
    let problem: String?
    let busy: Bool
    let make: () -> Void
    let cancel: () -> Void

    static let most = 6

    static func eligible(_ p: Prop, _ m: PickMeta?) -> Bool {
        guard let m, m.counted == true, m.slip == nil, m.lk == nil else { return false }
        return (p.gameTime ?? .distantPast) > Date()
    }

    private func reason(_ p: Prop, _ m: PickMeta?) -> String? {
        guard let m else { return "Not on the leaderboard." }
        if m.counted != true { return "Not on the leaderboard." }
        if m.slip != nil { return "Already in a slip." }
        if m.lk != nil { return "Has a lock. Remove it to add the pick." }
        if (p.gameTime ?? .distantPast) <= Date() { return "The game has started." }
        return nil
    }

    private var countLine: String {
        let n = ticked.count
        switch n {
        case 0: return "Tick 2 to \(SlipBuilderView.most) picks."
        case 1: return "1 pick: tick at least 1 more."
        default:
            if let m = mult(n) { return "\(n) picks: pays \(Fmt.num(m))x" }
            return "\(n) picks"
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(text: "Build A Slip")
                Text(countLine)
                    .font(.system(size: 17, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.text)
                Text("Every pick on a slip has to hit. A slip risks 1 unit.")
                    .font(.system(size: 12)).foregroundStyle(Theme.mute)
                if ticked.count >= SlipBuilderView.most {
                    Text("A slip holds \(SlipBuilderView.most) picks at most.").font(.system(size: 12)).foregroundStyle(Theme.mute)
                }
                if let problem {
                    Text(problem).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.bad)
                }
                HStack(spacing: 10) {
                    if (2...SlipBuilderView.most).contains(ticked.count) {
                        Button(action: make) {
                            Group {
                                if busy { ProgressView().tint(Theme.onAccent) } else { Text("Make Slip").font(.system(size: 15, weight: .semibold)) }
                            }
                            .padding(.horizontal, 18)
                            .frame(minHeight: 44)
                            .foregroundStyle(Theme.onAccent)
                            .accentFill(Capsule())
                        }
                        .buttonStyle(PressStyle())
                        .disabled(busy)
                    }
                    Button("Cancel", action: cancel)
                        .font(.system(size: 15))
                        .frame(minHeight: 44)
                        .disabled(busy)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            ForEach(rows) { p in checkRow(p) }
        }
    }

    private func checkRow(_ p: Prop) -> some View {
        let m = metas[p.id]
        let ok = SlipBuilderView.eligible(p, m)
        let on = ticked.contains(p.id)
        let blocked = reason(p, m)
        return Button {
            if on { ticked.remove(p.id) } else if ticked.count < SlipBuilderView.most { ticked.insert(p.id) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(on ? Theme.accent : Theme.mute)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(p.name) · \(Fmt.prettyStat(p.stat))")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.8)
                    Text("\(side(p).label) \(p.lineText) · \(Fmt.gameTime(p.gameTime))")
                        .font(.system(size: 12)).foregroundStyle(Theme.mute).lineLimit(1).minimumScaleFactor(0.8)
                    if let blocked { Text(blocked).font(.system(size: 12)).foregroundStyle(Theme.mute) }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(ok ? 1 : 0.55)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!ok && !on)
        .card(10)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
