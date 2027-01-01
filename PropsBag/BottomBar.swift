import SwiftUI
import UIKit

// MARK: - The bar along the bottom
// Drawn the way the Jamba app draws its own (the recording sent with the peach palette, 2026-12-31): a dark panel with
// rounded top corners, light icons and words, and the chosen tab's icon on a pill of the loud color. The system's bar
// on iOS 26 is clear glass that takes its look from whatever scrolls under it; it cannot be given a solid dark color
// (tried: a dark toolbar scheme turns the icons white and leaves the glass pale). So the app hides the system's bar and
// draws this one in its place.

/// The app's tabs.
enum AppTab: String, Hashable {
    case props, movers, picks, discord, dashboard, settings
}

struct BottomBarItem: Identifiable {
    let tab: AppTab
    let title: String
    let symbol: String
    var badge = 0
    var id: AppTab { tab }
}

struct BottomBar: View {
    let items: [BottomBarItem]
    @Binding var selection: AppTab
    /// the tab that is already chosen was tapped again
    var again: (AppTab) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                let on = item.tab == selection
                Button {
                    if on { again(item.tab) } else { selection = item.tab }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: item.symbol)
                            .symbolVariant(on ? .fill : .none)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(on ? Theme.onAccent : Theme.onBar)
                            .frame(width: 54, height: 32)
                            .background(on ? Theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(on ? Theme.rim : Color.clear, lineWidth: Theme.edgeWidth))
                            .overlay(alignment: .topTrailing) { count(item.badge, on: on) }
                        Text(item.title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.onBar)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(item.badge > 0 ? "\(item.title), \(item.badge)" : item.title)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("tab.\(item.tab.rawValue)")
            }
        }
        .padding(.horizontal, 6)
        .background(alignment: .top) {
            // Pebbled leather, like the PropsBag badge (asked for 2026-12-31): the grain is a gray tile cut from the
            // badge's own leather (mid gray where it is flat, lighter on a pebble, darker in a crease), laid over the
            // bar's color so the color itself stays whatever the theme says.
            let shape = UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20, style: .continuous)
            ZStack {
                shape.fill(Theme.bar)
                Image(decorative: "LeatherGrain")
                    .resizable(resizingMode: .tile)
                    .blendMode(.overlay)
                    .opacity(0.7)
                    .accessibilityHidden(true)
            }
            .compositingGroup()
            .clipShape(shape)
            // every brown shape is edged in the cards' cream
            .overlay(shape.strokeBorder(Theme.rim, lineWidth: Theme.edgeWidth))
            .ignoresSafeArea(edges: .bottom)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tab Bar")
        .sensoryFeedback(.selection, trigger: selection)
    }

    /// How many are waiting on a tab (the starred picks), at the icon's top right corner.
    @ViewBuilder
    private func count(_ n: Int, on: Bool) -> some View {
        if n > 0 {
            Text(n > 99 ? "99+" : "\(n)")
                .font(.system(size: 10, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(on ? Theme.accent : Theme.onAccent)
                .padding(.horizontal, 4)
                .frame(minWidth: 16, minHeight: 16)
                .background(on ? Theme.onAccent : Theme.accent, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.rim, lineWidth: Theme.edgeWidth))
                .offset(x: on ? 6 : 2, y: -5)
        }
    }
}

/// Whether the on-screen keyboard is up. The bar steps aside while it is, the way the system's own bar stays under the
/// keyboard; otherwise the bar would ride up on top of the keys.
@MainActor
final class KeyboardWatch: ObservableObject {
    @Published private(set) var up = false
    private var token: NSObjectProtocol?

    init() {
        token = NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { [weak self] note in
            let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero
            // a real keyboard, on screen: a connected hardware keyboard sends a sliver of a frame, which is not one
            let shown = frame.height > 120 && frame.minY < UIScreen.main.bounds.height - 1
            Task { @MainActor in
                guard let self, self.up != shown else { return }
                withAnimation(.easeOut(duration: 0.2)) { self.up = shown }
            }
        }
    }

    deinit {
        if let token { NotificationCenter.default.removeObserver(token) }
    }
}

// MARK: - The back button
// The Jamba app's top-left button is a solid circle of its loud color with an arrow on it. The system's own back button
// cannot be colored, so a pushed screen hides it and puts this one, in the app's highlight color, in its place.

struct LoudBack: ViewModifier {
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if #available(iOS 26.0, *) {
                        // the arrow in the color the app writes on its highlight, not the system's white
                        button.buttonStyle(.glassProminent).tint(Theme.accent).foregroundStyle(Theme.onAccent)
                    } else {
                        button.tint(Theme.link)
                    }
                }
            }
    }

    private var button: some View {
        Button { dismiss() } label: {
            // the arrow's drawing sits a point and a half left of the middle of its own frame (measured on a screenshot:
            // 14.0 points of room on its left, 17.0 on its right); this puts it in the middle of the circle
            Image(systemName: "chevron.left").fontWeight(.semibold).offset(x: 1.5)
        }
        .accessibilityLabel("Back")
    }
}

extension View {
    /// For a screen that is pushed onto a tab's stack: the loud back button in place of the system's.
    func loudBack() -> some View { modifier(LoudBack()) }
}

/// A screen that hides the system's back button, to draw the loud one, would also lose the swipe from the left edge that
/// goes back: UIKit switches that gesture off together with its button. This keeps it on wherever there is a screen to
/// go back to (checked on the Simulator 2026-12-31: without it the swipe did nothing on a player's card).
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}
