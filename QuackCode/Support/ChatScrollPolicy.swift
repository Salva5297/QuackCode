import Foundation

/// Who owns the end of the thread: the app while it follows the newest
/// content, the reader as soon as they touch the thread to read further up.
///
/// It is pure state, apart from the scroll view, so the rule can be tested:
/// touching stops following, letting go at the end follows again, and an
/// explicit request (a prompt just sent, the activity bar or **New steps**)
/// follows again and jumps to the end once.
struct ChatScrollPolicy: Equatable {
    /// The thread is followed: the scroll view keeps its end in view when
    /// the content or the container changes size.
    private(set) var followsLatest: Bool
    /// Content arrived while the reader was further up.
    private(set) var hasNewWhilePaused: Bool

    init(followsLatest: Bool = true) {
        self.followsLatest = followsLatest
        self.hasNewWhilePaused = false
    }

    /// The thread changed (a new message, streamed text or a new step).
    /// While following, the view moves the end with each published change;
    /// while paused, the new content is announced with the **New steps**
    /// button.
    mutating func contentChanged() {
        if !followsLatest {
            hasNewWhilePaused = true
        }
    }

    /// A finger holds the thread: following stops right away, before the
    /// gesture ends, so a step of the agent cannot pull the view away from
    /// the reader.
    mutating func userTouched() {
        followsLatest = false
    }

    /// The finger let go: at the end following returns, so the next content
    /// is followed; further up, the reader keeps the thread where it is.
    mutating func userLetGo(atBottom: Bool) {
        guard atBottom else { return }
        followsLatest = true
        hasNewWhilePaused = false
    }

    /// A prompt was just sent: it is followed wherever the thread was, and
    /// the jump to the end is requested once.
    mutating func sentPrompt() {
        followsLatest = true
        hasNewWhilePaused = false
    }

    /// **New steps** (or the activity bar): follow again and jump to the end.
    mutating func resume() {
        followsLatest = true
        hasNewWhilePaused = false
    }
}
