import Foundation

/// Which keyboards the terminal shows: the system (Apple) one and the app's
/// own one. They are never in view at once: the full own keyboard opens from
/// the key bar and takes the system one's place, and while it is open the
/// terminal does not take the focus, so a tap on it does not bring up the
/// system keyboard over it.
struct TerminalKeyboardState: Equatable {
    /// The app's full keyboard in view.
    private(set) var showsOwn = false
    /// The system keyboard in view (the terminal has the focus).
    private(set) var showsSystem = false

    /// `true` if any keyboard is in view (the system one or the app's).
    var isVisible: Bool { showsOwn || showsSystem }

    /// `true` while the app's own keyboard is open: the terminal does not
    /// take the focus then, so a tap on it does not bring up the system
    /// keyboard over it or in its place.
    var allowsSystemKeyboard: Bool { !showsOwn }

    /// The system keyboard came up (the terminal took the focus): the app's
    /// own keyboard steps aside so the two are not stacked.
    mutating func systemKeyboardShowed() {
        showsSystem = true
        showsOwn = false
    }

    /// The system keyboard went away.
    mutating func systemKeyboardHid() {
        showsSystem = false
    }

    /// The app's full keyboard, from the key bar: showing it dismisses the
    /// system keyboard when it was in view, so only the own one is left;
    /// hiding it leaves the key bar.
    mutating func setOwnKeyboard(_ shown: Bool) -> TerminalKeyboardAction {
        if shown {
            let systemWasInView = showsSystem
            showsOwn = true
            showsSystem = false
            return systemWasInView ? .dismissSystem : .none
        }
        showsOwn = false
        return .none
    }

    /// The top bar's keyboard button, as it looked on screen when it was
    /// tapped: with a keyboard in view it hides it, and with none it shows
    /// the system keyboard (with the key bar over it). It never opens the
    /// app's full keyboard.
    mutating func toggleKeyboardButton(visible: Bool) -> TerminalKeyboardAction {
        visible ? hideAllKeyboards() : showSystemKeyboard()
    }

    /// Hides the app's full keyboard and the system one, leaving the key
    /// bar: what the top bar's button does with a keyboard in view and what
    /// a double tap on the terminal does.
    mutating func hideAllKeyboards() -> TerminalKeyboardAction {
        showsOwn = false
        showsSystem = false
        return .dismissSystem
    }

    /// Shows the system keyboard with the key bar over it: the app's full
    /// keyboard steps aside and the terminal takes the focus.
    mutating func showSystemKeyboard() -> TerminalKeyboardAction {
        showsOwn = false
        return .focusTerminal
    }
}

/// What the terminal has to do with the responder when the keyboard state
/// changes.
enum TerminalKeyboardAction: Equatable {
    /// The terminal gives up the focus so the system keyboard hides.
    case dismissSystem
    /// The terminal takes the focus so the system keyboard comes up.
    case focusTerminal
    /// Nothing to do with the responder.
    case none
}
