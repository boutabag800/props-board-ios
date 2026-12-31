import SwiftUI
import Charts

// MARK: - A person's card
// Picture, name and handle; the totals row (Wins, Total Won, Top Win); All Time, This Week and Today; the
// streak; the five top cards (LeaderboardTop.swift); the bankroll and by-sport graphs; the nine milestones with their bars; and the latest entries.

@MainActor
final class ProfileModel: ObservableObject {
    @Published private(set) var profile: LBProfile?
    @Published private(set) var failed = false
    /// true while the Follow button waits for its answer
    @Published private(set) var following = false
    /// the entries whose Copy button waits for its answer
    @Published private(set) var copying: Set<UUID> = []
    @Published var note: LBNote?
    private var seq = 0
    /// bumped by every change made from an answer, so a card that was on its way is not drawn over it
    private var changes = 0

    func load(_ id: String) async {
        seq += 1
        let mine = seq, seen = changes
        do {
            let p = try await API.shared.lbProfile(id)
            guard mine == seq, seen == changes else { return }
            profile = p
            failed = false
        } catch is CancellationError {
        } catch APIError.unauthorized {
        } catch {
            if profile == nil { failed = true }
        }
    }

    /// Follow, or stop following. The button and the Followers number change from the answer.
    func toggleFollow(_ id: String) async {
        guard !following, let s = profile?.social else { return }
        following = true
        defer { following = false }
        do {
            let a = try await API.shared.lbFollow(id, on: !s.follows)
            guard profile?.u == id else { return }
            changes += 1
            profile?.social?.follows = a.follows
            profile?.social?.followers = a.followers
        } catch is CancellationError {
        } catch APIError.unauthorized {
        } catch {
            note = LBNote(text: LB.followSentence(error), ok: false)
        }
    }

    /// Copies an entry into My Picks. True when it worked (the caller then refreshes My Picks and the stars).
    func copy(_ e: LBEntry, owner: String) async -> Bool {
        guard let ref = e.copy, !copying.contains(e.id) else { return false }
        copying.insert(e.id)
        defer { copying.remove(e.id) }
        do {
            let a = try await API.shared.lbCopy(owner: owner, ref: ref)
            guard profile?.u == owner else { return true }
            changes += 1
            if let i = profile?.recent.firstIndex(where: { $0.id == e.id }) { profile?.recent[i].have = true }
            if let n = a.copies { profile?.social?.copies = n }
            note = LBNote(text: ref.slip != nil ? "Slip added to My Picks." : "Added to My Picks.", ok: true)
            return true
        } catch is CancellationError {
            return false
        } catch APIError.unauthorized {
            return false
        } catch {
            note = LBNote(text: LB.copySentence(error, slip: ref.slip != nil), ok: false)
            if LB.copyRefreshes(error) { await load(owner) }
            return false
        }
    }
}

struct LBProfileView: View {
    let person: LBPerson
    @StateObject private var model = ProfileModel()
    @EnvironmentObject private var board: BoardModel
    @State private var loadedOnce = false

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if let p = model.profile {
                    header(p)
                    social(p)
                    if let top = p.top { LBTotalsRow(profile: p, top: top) }
                    tiles(p)
                    streak(p)
                    if let top = p.top { LBTopSections(top: top) }
                    bankroll(p)
                    bySport(p)
                    milestones(p)
                    recent(p)
                } else {
                    header(nil)
                    if model.failed {
                        VStack(spacing: 8) {
                            Text("This card is not answering. Try again.")
                                .font(.system(size: 14)).foregroundStyle(Theme.mute).multilineTextAlignment(.center)
                            Button("Try Again") { Task { await model.load(person.id) } }.frame(minHeight: 44)
                        }
                        .padding(30)
                    } else {
                        ProgressView().padding(40)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 24)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle(person.name)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.load(person.id) }
        .task {
            await model.load(person.id)
            loadedOnce = true
        }
        // coming back from a list: a Follow made there may have changed these numbers
        .onAppear { if loadedOnce { Task { await model.load(person.id) } } }
        .overlay(alignment: .bottom) {
            if let note = model.note {
                LBNoteBanner(note: note) { model.note = nil }
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.note)
    }

    // MARK: Follow and the counters (round 14)

    @ViewBuilder
    private func social(_ p: LBProfile) -> some View {
        if let s = p.social {
            VStack(spacing: 4) {
                if !p.me {
                    LBFollowButton(name: p.name, following: s.follows, busy: model.following) {
                        Task { await model.toggleFollow(p.u) }
                    }
                }
                LBCounters(person: LBPerson(id: p.u, name: p.name, avatar: p.avatar), social: s)
            }
        }
    }

    // MARK: Header and tiles

    private func header(_ p: LBProfile?) -> some View {
        VStack(spacing: 6) {
            AvatarView(url: p?.avatar ?? person.avatar, name: p?.name ?? person.name, size: 76)
            Text(p?.name ?? person.name)
                .font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.text)
            if let h = p?.handle {
                Text(h.hasPrefix("@") ? h : "@" + h).font(.system(size: 14)).foregroundStyle(Theme.mute)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
    }

    private func tiles(_ p: LBProfile) -> some View {
        HStack(spacing: 8) {
            tile("All Time", p.all)
            tile("This Week", p.week)
            tile("Today", p.day)
        }
    }

    private func tile(_ title: String, _ s: LBStats) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.mute).lineLimit(1).minimumScaleFactor(0.8)
            Text(LB.units(s.net))
                .font(.system(size: 21, weight: .bold)).monospacedDigit()
                .foregroundStyle(s.net > 0 ? Theme.good : s.net < 0 ? Theme.bad : Theme.text)
                .minimumScaleFactor(0.7).lineLimit(1)
            Text("ROI \(LB.roi(s.roi))").font(.system(size: 11)).monospacedDigit().foregroundStyle(Theme.mute)
            Text("\(s.w)-\(s.l)-\(s.v)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Theme.mute)
        }
        .frame(maxWidth: .infinity)
        .card(10)
        .accessibilityElement(children: .combine)
    }

    private func streak(_ p: LBProfile) -> some View {
        HStack {
            Text("Current Streak: \(LB.plural(p.streakNow, "win", "wins"))")
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
            Spacer(minLength: 6)
            Text("Best: \(p.streakBest)").font(.system(size: 14)).monospacedDigit().foregroundStyle(Theme.mute)
        }
        .card()
    }

    // MARK: Bankroll (30 days)

    /// One run of the line: green while above zero, red below. A crossing is placed where the line meets zero.
    private struct Segment: Identifiable {
        let id: Int
        let positive: Bool
        let points: [(x: Double, y: Double)]
    }

    private func segments(_ series: [LBPoint]) -> [Segment] {
        func sign(_ v: Double) -> Int { v > 0 ? 1 : v < 0 ? -1 : 0 }
        var out: [Segment] = []
        var current: [(x: Double, y: Double)] = []
        var runSign = 0   // 0 while the run has only sat on zero
        for (i, pt) in series.enumerated() {
            let p = (x: Double(i), y: pt.value)
            if let q = current.last, sign(p.y) != 0, runSign != 0, sign(p.y) != runSign {
                // the line crosses zero between q and p: end this run there and start the next one
                var start = q
                if q.y != 0 {
                    let t = q.y / (q.y - p.y)
                    start = (x: q.x + t * (p.x - q.x), y: 0)
                    current.append(start)
                }
                out.append(Segment(id: out.count, positive: runSign > 0, points: current))
                current = [start]
                runSign = sign(p.y)
            }
            current.append(p)
            if runSign == 0 { runSign = sign(p.y) }
        }
        if !current.isEmpty { out.append(Segment(id: out.count, positive: runSign >= 0, points: current)) }
        return out
    }

    private func bankroll(_ p: LBProfile) -> some View {
        let series = p.series
        let segs = segments(series)
        let values = series.map(\.value)
        let lo = min(values.min() ?? 0, 0), hi = max(values.max() ?? 0, 0)
        let pad = max((hi - lo) * 0.12, 0.5)
        let last = series.count - 1
        return VStack(alignment: .leading, spacing: 8) {
            CardTitle(text: "Bankroll")
            if series.count < 2 {
                Text("No results yet.").font(.system(size: 13)).foregroundStyle(Theme.mute)
            } else {
                Chart {
                    RuleMark(y: .value("Zero", 0))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .foregroundStyle(Theme.mute.opacity(0.8))
                    ForEach(segs) { seg in
                        ForEach(Array(seg.points.enumerated()), id: \.offset) { _, pt in
                            LineMark(x: .value("Day", pt.x), y: .value("Units", pt.y), series: .value("Run", seg.id))
                                .foregroundStyle(seg.positive ? Theme.good : Theme.bad)
                                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                                .interpolationMethod(.linear)
                        }
                    }
                    if let end = values.last {
                        PointMark(x: .value("Day", Double(last)), y: .value("Units", end))
                            .foregroundStyle(end >= 0 ? Theme.good : Theme.bad)
                            .symbolSize(50)
                            .annotation(position: end >= 0 ? .top : .bottom, spacing: 2,
                                        overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                                Text(LB.units(end)).font(.system(size: 11, weight: .bold)).monospacedDigit()
                                    .foregroundStyle(end >= 0 ? Theme.good : Theme.bad)
                            }
                    }
                }
                .chartYScale(domain: (lo - pad)...(hi + pad))
                .chartXScale(domain: 0...Double(max(last, 1)))
                .chartPlotStyle { $0.padding(.trailing, 36).padding(.top, 8) }
                .chartXAxis {
                    AxisMarks(values: [0.0, Double(last) / 2, Double(last)]) { value in
                        AxisGridLine().foregroundStyle(Theme.fill)
                        AxisValueLabel(anchor: value.index == 0 ? .topLeading : value.index == 2 ? .topTrailing : .top) {
                            if let x = value.as(Double.self) {
                                Text(LB.shortDate(series[min(max(Int(x.rounded()), 0), last)].day))
                                    .font(.system(size: 10)).foregroundStyle(Theme.mute)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine().foregroundStyle(Theme.fill)
                        AxisValueLabel {
                            if let y = value.as(Double.self) {
                                Text(LB.units(y)).font(.system(size: 10)).foregroundStyle(Theme.mute)
                            }
                        }
                    }
                }
                .frame(height: 180)
                .accessibilityLabel("Bankroll over the last \(series.count) days, now \(LB.units(values.last)) units")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // MARK: By sport

    private func bySport(_ p: LBProfile) -> some View {
        let sports = p.sports
        let values = sports.map(\.net)
        let lo = min(values.min() ?? 0, 0), hi = max(values.max() ?? 0, 0)
        let pad = max((hi - lo) * 0.2, 0.5)
        return VStack(alignment: .leading, spacing: 8) {
            CardTitle(text: "By Sport")
            if sports.isEmpty {
                Text("No results yet.").font(.system(size: 13)).foregroundStyle(Theme.mute)
            } else {
                Chart {
                    RuleMark(y: .value("Zero", 0))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                        .foregroundStyle(Theme.mute.opacity(0.8))
                    ForEach(sports) { s in
                        BarMark(x: .value("Sport", Teams.sportName(s.sport)), y: .value("Units", s.net))
                            .foregroundStyle(s.net >= 0 ? Theme.good : Theme.bad)
                            .cornerRadius(4)
                            .annotation(position: s.net >= 0 ? .top : .bottom, spacing: 2) {
                                Text(LB.units(s.net)).font(.system(size: 11, weight: .bold)).monospacedDigit()
                                    .foregroundStyle(s.net >= 0 ? Theme.good : Theme.bad)
                            }
                    }
                }
                .chartYScale(domain: (lo - pad)...(hi + pad))
                .chartXAxis {
                    AxisMarks { _ in
                        AxisValueLabel().font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.text)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine().foregroundStyle(Theme.fill)
                        AxisValueLabel {
                            if let y = value.as(Double.self) {
                                Text(LB.units(y)).font(.system(size: 10)).foregroundStyle(Theme.mute)
                            }
                        }
                    }
                }
                .frame(height: 180)
                .accessibilityLabel(sports.map { "\(Teams.sportName($0.sport)) \(LB.units($0.net)) units" }.joined(separator: ", "))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // MARK: Milestones

    private func milestones(_ p: LBProfile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(text: "Milestones")
            ForEach(p.milestones) { m in milestone(m) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func milestone(_ m: LBMilestone) -> some View {
        let complete = m.next == nil
        return HStack(alignment: .top, spacing: 10) {
            Text(m.emoji).font(.system(size: 26)).frame(width: 34)
                .opacity(m.tier == 0 ? 0.55 : 1)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(m.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                    Spacer(minLength: 6)
                    HStack(spacing: 3) {
                        ForEach(0..<max(m.tiers.count, 1), id: \.self) { i in
                            Circle()
                                .fill(i < m.tier ? (complete ? Theme.gold : Theme.accent) : Color.clear)
                                .overlay(Circle().stroke(i < m.tier ? Color.clear : Theme.mute.opacity(0.5), lineWidth: 1))
                                .frame(width: 8, height: 8)
                        }
                    }
                    .accessibilityHidden(true)
                }
                Text(m.what).font(.system(size: 12)).foregroundStyle(Theme.mute)
                HStack(spacing: 8) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.fill)
                            Capsule()
                                .fill(complete ? Theme.gold : Theme.accent)
                                .frame(width: max(m.progress > 0 ? 6 : 0, geo.size.width * CGFloat(m.progress)))
                        }
                    }
                    .frame(height: 8)
                    Text(complete ? "Complete" : "\(Fmt.num(m.value)) of \(Fmt.num(m.next))")
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(complete ? Theme.gold : Theme.text)
                        .fixedSize()
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(m.name). \(m.what). \(complete ? "Complete" : "\(Fmt.num(m.value)) of \(Fmt.num(m.next))"). \(m.tier) of \(m.tiers.count) tiers reached.")
    }

    // MARK: Recent

    private func recent(_ p: LBProfile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: "Recent")
            if p.recent.isEmpty {
                Text("No results yet.").font(.system(size: 13)).foregroundStyle(Theme.mute)
            } else {
                ForEach(Array(p.recent.enumerated()), id: \.element.id) { i, e in
                    if i > 0 { Rectangle().fill(Theme.fill).frame(height: 1) }
                    entry(e)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func entry(_ e: LBEntry) -> some View {
        let tone: Color = e.state == "hit" ? Theme.good : e.state == "miss" ? Theme.bad : Theme.mute
        let title = e.kind == "slip" ? "\(e.legs.count)-Pick Slip" : nil
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                if let title { Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text) }
                ForEach(Array(e.legs.enumerated()), id: \.offset) { _, leg in
                    HStack(spacing: 4) {
                        if e.kind == "slip" { Text(legMark(leg.result)).font(.system(size: 11)) }
                        Text(e.kind == "slip" ? leg.text : "\(Fmt.playerName(leg.player)) · \(LB.legText(side: leg.side, line: leg.line, stat: leg.stat))")
                            .font(.system(size: e.kind == "slip" ? 12 : 14, weight: e.kind == "slip" ? .regular : .semibold))
                            .foregroundStyle(e.kind == "slip" ? Theme.mute : Theme.text)
                            .lineLimit(2)
                    }
                }
                HStack(spacing: 6) {
                    Text(LB.shortDate(e.day)).font(.system(size: 12)).foregroundStyle(Theme.mute)
                    if let price = e.price {
                        Text(price).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.mute)
                        if e.typed { TagText(text: "TYPED") }
                    }
                    if let name = lockName(e.lk) { Text("🔒 \(name)").font(.system(size: 12)).foregroundStyle(Theme.mute) }
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 3) {
                VStack(alignment: .trailing, spacing: 3) {
                    Text(stateWord(e.state))
                        .font(.system(size: 12, weight: .bold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .foregroundStyle(tone)
                        .background(tone.opacity(0.16), in: Capsule())
                    if e.state != "pending" {
                        Text(LB.units(e.units)).font(.system(size: 15, weight: .bold)).monospacedDigit().foregroundStyle(tone)
                    }
                }
                .accessibilityElement(children: .combine)
                if e.copy != nil { copyControl(e) }
            }
        }
    }

    /// Under the state of an entry that has not started: Copy, or "In My Picks" once the viewer holds it.
    @ViewBuilder
    private func copyControl(_ e: LBEntry) -> some View {
        if e.have {
            Text("In My Picks")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.mute)
                .frame(minHeight: 30)
        } else {
            let busy = model.copying.contains(e.id)
            Button {
                guard let p = model.profile else { return }
                Task {
                    if await model.copy(e, owner: p.u) { await board.loadWatch() }
                }
            } label: {
                ZStack {
                    Text("Copy").font(.system(size: 13, weight: .semibold)).opacity(busy ? 0 : 1)
                    if busy { ProgressView().tint(Theme.accent) }
                }
                .foregroundStyle(Theme.accent)
                .frame(minWidth: 62, minHeight: 28)
                .overlay(Capsule().stroke(Theme.accent, lineWidth: 1.5))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .disabled(busy)
            .accessibilityLabel("Copy \(copySummary(e))")
        }
    }

    private func copySummary(_ e: LBEntry) -> String {
        if e.kind == "slip" { return "\(e.legs.count)-pick slip" }
        guard let leg = e.legs.first else { return "pick" }
        return "\(Fmt.playerName(leg.player)), \(LB.legText(side: leg.side, line: leg.line, stat: leg.stat))"
    }

    private func stateWord(_ s: String) -> String {
        switch s {
        case "hit": return "Won"
        case "miss": return "Lost"
        case "void": return "Void"
        default: return "Pending"
        }
    }

    private func lockName(_ lk: String?) -> String? { lk == "d" ? "Lock Of The Day" : lk == "w" ? "Lock Of The Week" : nil }

    private func legMark(_ result: String) -> String {
        switch result {
        case "hit": return "✅"
        case "miss": return "❌"
        case "push", "dnp": return "➖"
        default: return "⏳"
        }
    }
}
