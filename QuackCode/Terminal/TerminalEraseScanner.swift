import Foundation

/// What the erase sequences in one feed of terminal text ask of the view.
struct TerminalEraseScan: Equatable, Sendable {
    /// The screen was erased (`ESC [ 2 J`, `ESC [ 3 J`) or the terminal was
    /// reset (`ESC c`).
    var clearedScreen = false
    /// The scrollback went with it (`ESC [ 3 J` or `ESC c`).
    var clearedScrollback = false
}

/// Finds the erase sequences in the text fed to a terminal, also when one is
/// split between two chunks. The shell's `clear` sends `ESC [ 3 J` (the
/// scrollback goes), `ESC [ H` (the cursor home) and `ESC [ 2 J` (the screen is
/// erased); Ctrl+L and `tput clear` send the screen's alone.
struct TerminalEraseScanner: Equatable, Sendable {
    /// The end of what was fed when it can still grow into an erase sequence.
    private(set) var tail = ""

    /// What the text asks for. The end of the text is kept so a sequence split
    /// between two chunks is found in the next one.
    mutating func consume(_ text: String) -> TerminalEraseScan {
        let stream = tail + text
        tail = Self.partialSequence(stream)
        let scrollback = stream.contains("\u{1B}[3J") || stream.contains("\u{1B}c")
        return TerminalEraseScan(
            clearedScreen: scrollback || stream.contains("\u{1B}[2J"),
            clearedScrollback: scrollback
        )
    }

    private static func partialSequence(_ text: String) -> String {
        for suffix in ["\u{1B}[3", "\u{1B}[2", "\u{1B}[", "\u{1B}"] where text.hasSuffix(suffix) {
            return suffix
        }
        return ""
    }
}
