import SwiftUI

// MARK: - Shared controls
// The toggles, tabs and badges used across the prop card and the Team Breakdown sheet. Each one
// answers a touch at once (a dip while pressed, a tick of haptic feedback) and moves its marker
// to the new choice instead of jumping there.

/// Press feedback for the app's own buttons: a slight dip and dim while the finger is down.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.72 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// One choice in a `PillSegmented` control.
struct PillOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var logo: URL? = nil
    /// read out instead of the title when the title is an abbreviation
    var spoken: String? = nil
    var id: Value { value }
}

/// A segmented control whose filled pill slides to the chosen segment.
struct PillSegmented<Value: Hashable>: View {
    let options: [PillOption<Value>]
    @Binding var selection: Value
    var compact = false
    /// A choice that needs more than an equal share of the width (a long name) takes it from the others.
    var fitted = false
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                let on = option.value == selection
                Button {
                    withAnimation(.snappy(duration: 0.24)) { selection = option.value }
                } label: {
                    HStack(spacing: 6) {
                        if let logo = option.logo { LogoView(url: logo, size: compact ? 15 : 18, hug: true) }
                        Text(option.title)
                            .font(.system(size: compact ? 12 : 14, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .fixedSize(horizontal: fitted, vertical: false)
                    }
                    .foregroundStyle(on ? Theme.onAccent : Theme.mute)
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, minHeight: compact ? 28 : 36)
                    .background {
                        if on {
                            RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                                .fill(Theme.accent)
                                .overlay(RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous).strokeBorder(Theme.rim, lineWidth: Theme.edgeWidth))
                                .shadow(color: .black.opacity(0.14), radius: 2, y: 1)
                                .matchedGeometryEffect(id: "pill", in: pill)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(option.spoken ?? option.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.chip, in: RoundedRectangle(cornerRadius: compact ? 10 : 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: compact ? 10 : 12, style: .continuous).stroke(Theme.line.opacity(0.5), lineWidth: 1))
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// One tab in an `UnderlineTabs` strip.
struct TextTab<ID: Hashable>: Identifiable {
    let id: ID
    let title: String
    var spoken: String? = nil
}

/// Text tabs on one line that scrolls sideways. A bar under the chosen tab slides to wherever the
/// choice moves, and the strip scrolls to keep that tab in view.
struct UnderlineTabs<ID: Hashable>: View {
    let tabs: [TextTab<ID>]
    let selection: ID
    var size: CGFloat = 14
    var spacing: CGFloat = 20
    var inset: CGFloat = 14
    let pick: (ID) -> Void
    @Namespace private var bar

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: spacing) {
                    ForEach(tabs) { tab in
                        let on = tab.id == selection
                        Button {
                            pick(tab.id)
                        } label: {
                            Text(tab.title)
                                .font(.system(size: size, weight: on ? .bold : .semibold))
                                .foregroundStyle(on ? Theme.text : Theme.mute)
                                .lineLimit(1)
                                .padding(.top, 6)
                                .padding(.bottom, 9)
                                .overlay(alignment: .bottom) {
                                    if on {
                                        Capsule()
                                            .fill(Theme.accent)
                                            .frame(height: 3)
                                            .matchedGeometryEffect(id: "bar", in: bar)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        .id(tab.id)
                        .accessibilityLabel(tab.spoken ?? tab.title)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, inset)
            }
            .onChange(of: selection) { _, new in
                withAnimation(.snappy(duration: 0.25)) { proxy.scrollTo(new, anchor: .center) }
            }
            .onAppear { proxy.scrollTo(selection, anchor: .center) }
        }
        .animation(.snappy(duration: 0.25), value: selection)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

extension View {
    /// The insets of the small tiles on a card's main panel (Matchup, Pos Rank): a ring or a number, and a label under
    /// it. The ring's stroke reaches 2 points past its frame and the label's line keeps room under its letters, so equal
    /// insets leave the pair sitting high in the tile. These put the same room above the ring as under the label, and
    /// every tile uses them so the labels of two tiles side by side stay on one line.
    func tileInsets() -> some View {
        padding(.horizontal, 9).padding(.top, 10).padding(.bottom, 6)
    }
}

/// A league rank in a tinted capsule: green when it helps the side being looked at, red when it
/// works against it, amber in between.
struct RankBadge: View {
    let rank: Int
    /// +1 helps, -1 hurts, 0 in between
    let tone: Int

    var body: some View {
        Text("\(rank)")
            .font(.system(size: 12, weight: .bold))
            .monospacedDigit()
            .frame(minWidth: 30, minHeight: 22)
            .foregroundStyle(tone > 0 ? Theme.good : tone < 0 ? Theme.bad : Theme.mid)
            .background(tone > 0 ? Theme.hiBg : tone < 0 ? Theme.loBg : Theme.mdBg, in: Capsule())
            .accessibilityLabel("ranked \(Fmt.ordinal(rank))")
    }
}

/// A pill that opens a menu: the current choice, then a chevron, centered together.
struct MenuPill: View {
    let title: String

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
        }
        // The pill still takes its whole share of the row, and the choice and its arrow sit in the middle of it as one
        // group. (They used to be pushed apart, the words against the left edge and the arrow against the right.)
        .frame(maxWidth: .infinity)
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
        .background(Theme.chip, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.line.opacity(0.5), lineWidth: 1))
        .contentShape(Rectangle())
    }
}
