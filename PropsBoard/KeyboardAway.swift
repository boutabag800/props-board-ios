import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

// Putting the keyboard away, the same way on every screen.
//
//   1. A downward swipe that starts anywhere above the keyboard puts it away. One watcher on the app's window
//      does this, so it also works where there is nothing to scroll (a chat channel with no messages), on
//      sheets, and when the swipe starts on the text box itself. iOS gives an app no say over a swipe that
//      starts on the keys.
//   2. A number pad has no key that puts the keyboard away, so those screens get a "Done" bar above it
//      (`numberPadInUse` on the box, `keyboardDoneBar` on its screen). The bar is the app's own: the system's
//      keyboard toolbar left the box being edited hidden behind the keyboard on iOS 26.
//
// A list keeps its own rule on top of this: a search list still puts the keyboard away on any scroll.

extension UIApplication {
    /// Puts the keyboard away without touching the text.
    static func hideKeyboard() {
        shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

extension UIResponder {
    private static weak var caught: UIResponder?

    /// Whatever has the keyboard right now: a text box, or something else when no text is being edited.
    static var holdingKeyboard: UIResponder? {
        caught = nil
        UIApplication.shared.sendAction(#selector(UIResponder.catchFirst(_:)), to: nil, from: nil, for: nil)
        return caught
    }

    @objc private func catchFirst(_ sender: Any?) { UIResponder.caught = self }
}

/// Watches every touch on the window and takes none of them. It never recognizes anything, so it cannot block
/// or delay a button, a scroll, or a text box's own gestures; it only notices a finger moving down.
final class SwipeDownWatcher: UIGestureRecognizer {
    /// How far down the finger travels before the keyboard goes, in points.
    static let distance: CGFloat = 24
    /// A swipe that starts inside several lines of text being edited has to cover that distance within this
    /// many seconds: a slower drag there is the person moving the cursor.
    static let quick: TimeInterval = 0.25

    /// Whether a finger that has moved this far from where it came down has swiped down: far enough, and
    /// clearly more down than sideways (so sliding a row of tabs does not count).
    static func isSwipeDown(dx: CGFloat, dy: CGFloat) -> Bool {
        dy >= distance && dy >= abs(dx) * 1.5
    }

    private weak var finger: UITouch?
    private var start = CGPoint.zero
    private var began: TimeInterval = 0
    private var decided = false

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    // it neither stops another gesture nor is stopped by one
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard finger == nil, let touch = touches.first else { return }
        finger = touch
        start = touch.location(in: view)
        began = touch.timestamp
        decided = false
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard !decided, let touch = finger, touches.contains(touch) else { return }
        let now = touch.location(in: view)
        guard Self.isSwipeDown(dx: now.x - start.x, dy: now.y - start.y) else { return }
        decided = true
        // only when text is being edited
        guard let field = UIResponder.holdingKeyboard as? UIView, field is UITextInput else { return }
        if let from = touch.view, from.isDescendant(of: field), Self.holdsLines(field), touch.timestamp - began > Self.quick {
            return
        }
        UIApplication.hideKeyboard()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { finish(touches, event) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish(touches, event) }

    private func finish(_ touches: Set<UITouch>, _ event: UIEvent) {
        if let touch = finger, touches.contains(touch) { finger = nil }
        let left = (event.allTouches ?? []).contains { $0.phase != .ended && $0.phase != .cancelled }
        if !left { state = .failed }
    }

    override func reset() {
        super.reset()
        finger = nil
        decided = false
    }

    /// Whether the box shows more than one line of text, where dragging up and down moves the cursor.
    private static func holdsLines(_ field: UIView) -> Bool {
        guard let box = field as? UITextView else { return false }
        let line = box.font?.lineHeight ?? 20
        return box.contentSize.height - box.textContainerInset.top - box.textContainerInset.bottom > line * 1.6
    }
}

/// Puts the swipe on the window this view lands in. Used once, at the root of the app; sheets and alerts are
/// shown in the same window, so they are covered too.
struct KeyboardSwipe: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) {}

    final class Probe: UIView {
        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window, !(window.gestureRecognizers ?? []).contains(where: { $0 is SwipeDownWatcher }) else { return }
            window.addGestureRecognizer(SwipeDownWatcher(target: nil, action: nil))
        }
    }
}

/// Whether a number-pad box somewhere under a view has the keyboard.
private struct NumberPadInUse: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

extension View {
    /// On a number-pad box (or anything that holds some): says whether one is being edited, so that the
    /// screen's `keyboardDoneBar` shows.
    func numberPadInUse(_ editing: Bool) -> some View { preference(key: NumberPadInUse.self, value: editing) }

    /// On a screen or sheet with number-pad boxes: a "Done" bar above the keyboard while one is being edited.
    func keyboardDoneBar() -> some View { modifier(KeyboardDoneBar()) }
}

private struct KeyboardDoneBar: ViewModifier {
    @State private var editing = false

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(NumberPadInUse.self) { now in
                Task { @MainActor in editing = now }
            }
            // above the keyboard, and part of the screen's layout, so nothing sits behind it
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if editing {
                    HStack {
                        Spacer()
                        Button("Done") { UIApplication.hideKeyboard() }
                            .font(.system(size: 17, weight: .semibold))
                            .padding(.horizontal, 18)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .background(.bar)
                    .overlay(alignment: .top) { Divider() }
                }
            }
            .onChange(of: editing) { _, now in
                if now { KeyboardDoneBar.showEditedBox() }
            }
    }

    /// The bar takes room after the keyboard has come up, so the box being edited can be left just behind
    /// it: once both are in place, scroll the box back into view.
    static func showEditedBox() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            guard let box = UIResponder.holdingKeyboard as? UIView, box is UITextInput else { return }
            var up = box.superview
            while let view = up, !(view is UIScrollView) { up = view.superview }
            guard let scroll = up as? UIScrollView else { return }
            scroll.scrollRectToVisible(box.convert(box.bounds, to: scroll).insetBy(dx: 0, dy: -12), animated: true)
        }
    }
}
