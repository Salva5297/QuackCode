import SwiftUI
import UIKit

extension Notification.Name {
    /// Notice so the terminal also closes its own keyboard when something
    /// outside it is tapped (without closing it when its own keys are pressed).
    static let dismissTerminalKeyboard = Notification.Name("opencode.dismissTerminalKeyboard")
}

/// Dismisses the system keyboard.
@MainActor
func dismissKeyboard() {
    // `endEditing` forces any text view in the window to give up the focus;
    // `resignFirstResponder` alone is not always enough (for example,
    // SwiftTerm's terminal).
    let windows = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap(\.windows)

    for window in windows {
        window.endEditing(true)
    }

    UIApplication.shared.sendAction(
        #selector(UIResponder.resignFirstResponder),
        to: nil,
        from: nil,
        for: nil
    )
}

/// Dismisses the system keyboard and the terminal's own one.
@MainActor
func dismissAllKeyboards() {
    dismissKeyboard()
    NotificationCenter.default.post(name: .dismissTerminalKeyboard, object: nil)
}

extension View {
    /// Dismisses the system keyboard on a tap without blocking gestures.
    func dismissKeyboardOnTap() -> some View {
        simultaneousGesture(
            TapGesture().onEnded {
                dismissKeyboard()
            }
        )
    }

    /// Dismisses the terminal's own keyboard too.
    func dismissAllKeyboardsOnTap() -> some View {
        simultaneousGesture(
            TapGesture().onEnded {
                dismissAllKeyboards()
            }
        )
    }

    /// Dismisses the keyboard when tapping anywhere other than a text field or
    /// the terminal. A SwiftUI `TapGesture` on the container would dismiss the
    /// keyboard when tapping a field too (and there would be no way to type), so
    /// the gesture lives in the window and its delegate ignores touches on the
    /// views that receive the keyboard. It is installed once, at the app's root.
    func tapOutsideDismissesKeyboard() -> some View {
        background(
            KeyboardTapOutsideDismisser()
                .allowsHitTesting(false)
        )
    }
}

/// Views that belong to the terminal's own keyboard (the key bar and the full
/// keyboard): a tap on them is a key, not a tap outside the terminal, so the
/// window does not dismiss the system keyboard that stays above the bar.
@MainActor
enum KeyboardTapRegions {
    private final class Entry {
        weak var view: UIView?

        init(_ view: UIView) {
            self.view = view
        }
    }

    private static var entries: [ObjectIdentifier: Entry] = [:]

    static func register(_ view: UIView) {
        entries[ObjectIdentifier(view)] = Entry(view)
    }

    /// Drops the views that are gone and says whether the point is inside
    /// one of the views in `window`.
    static func contains(_ point: CGPoint, in window: UIWindow) -> Bool {
        entries = entries.filter { _, entry in entry.view != nil }

        return entries.values.contains { entry in
            guard let view = entry.view, view.window === window else { return false }
            return view.bounds.contains(view.convert(point, from: window))
        }
    }
}

/// Backs a view with the region that marks it as part of the terminal's own
/// keyboard (see `KeyboardTapRegions`).
struct KeyboardTapRegion: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = RegionView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        KeyboardTapRegions.register(view)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        KeyboardTapRegions.register(uiView)
    }

    final class RegionView: UIView {}
}

/// Installs a tap gesture on the window while this view is in the hierarchy. It
/// does not depend on `onAppear`/`onDisappear`: if the view reaches a window,
/// the gesture is installed; if it leaves, it is removed.
private struct KeyboardTapOutsideDismisser: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = WindowReportingView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.onWindow = { window in
            context.coordinator.attach(to: window)
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if let window = uiView.window {
            context.coordinator.attach(to: window)
        }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.detach()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class WindowReportingView: UIView {
        var onWindow: ((UIWindow?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onWindow?(window)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private weak var gesture: UITapGestureRecognizer?
        private weak var window: UIWindow?

        func attach(to window: UIWindow?) {
            guard let window else {
                detach()
                return
            }

            if self.window === window, gesture != nil { return }

            detach()

            let tap = UITapGestureRecognizer(target: self, action: #selector(handle(_:)))
            tap.cancelsTouchesInView = false
            tap.delegate = self
            window.addGestureRecognizer(tap)

            self.gesture = tap
            self.window = window
        }

        func detach() {
            if let gesture {
                gesture.view?.removeGestureRecognizer(gesture)
            }
            gesture = nil
            window = nil
        }

        @objc private func handle(_ gesture: UITapGestureRecognizer) {
            dismissKeyboard()
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldReceive touch: UITouch
        ) -> Bool {
            // A tap on a text field (or on the terminal, which also receives
            // the keyboard) moves the focus; dismissing the keyboard there would
            // make typing impossible. A tap on the terminal's own key bar is a
            // key: the system keyboard stays above it.
            guard !isTextInput(touch.view) else { return false }
            if let window, KeyboardTapRegions.contains(touch.location(in: window), in: window) {
                return false
            }
            return true
        }

        private func isTextInput(_ view: UIView?) -> Bool {
            var current = view
            while let value = current {
                if value is UITextField
                    || value is UITextView
                    || value is UISearchBar
                    || value is UITextInput
                    || value is UIKeyInput {
                    return true
                }
                current = value.superview
            }
            return false
        }
    }
}
