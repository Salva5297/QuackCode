import CoreGraphics
import Foundation

/// What the scroll view's geometry says about the end of the thread.
///
/// The thread can change height without the scroll view moving its offset:
/// a step folds, the window rotates, the activity bar appears or the answer
/// is parsed into Markdown. When the content becomes shorter, the old offset
/// can leave the viewport below the thread, an empty area where the text has
/// disappeared. These rules are pure so they can be tested apart from the
/// scroll view.
struct ChatScrollMetrics: Equatable {
    let contentHeight: CGFloat
    let containerHeight: CGFloat
    let contentOffsetY: CGFloat
    let topInset: CGFloat
    let bottomInset: CGFloat
    let visibleMaxY: CGFloat
    /// The width of the viewport; a rotation or a split pane changes it.
    var containerWidth: CGFloat = 0

    /// The furthest the scroll view can be offset towards the end. This is
    /// the scroll view's own offset, with its safe-area insets, so a thread
    /// shorter than the viewport sits at its top inset instead of below it.
    var maxContentOffsetY: CGFloat {
        max(-topInset, contentHeight + bottomInset - containerHeight)
    }

    /// The viewport is scrolled beyond the end of the thread: the content
    /// shrank (or was laid out again) and the offset was left where it was.
    var isPastBottom: Bool {
        contentOffsetY > maxContentOffsetY + 1
    }

    /// The end of the thread is in view. Content shorter than the viewport is
    /// at its end too, even when its visible rectangle is taller than it.
    var isAtBottom: Bool {
        contentHeight - visibleMaxY < 8
    }

    /// Whether the content or the container changed height, which can move
    /// the end without changing the thread itself.
    func changedSize(from old: ChatScrollMetrics) -> Bool {
        abs(old.contentHeight - contentHeight) > 0.5
            || abs(old.containerHeight - containerHeight) > 0.5
    }

    /// Whether the viewport changed width, as a rotation or a split pane does.
    func changedWidth(from old: ChatScrollMetrics) -> Bool {
        abs(old.containerWidth - containerWidth) > 0.5
    }
}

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

/// The place a chat tab was left at, kept on its session model so switching
/// tabs returns to the same place instead of jumping to the end again.
///
/// `pointY` is the offset from the top of the scroll content (the scroll
/// view's content offset plus its top inset), so it does not depend on the
/// safe area changing between views.
struct ChatScrollMemory: Equatable, Sendable {
    var followsEnd: Bool
    var pointY: CGFloat?

    init(followsEnd: Bool = true, pointY: CGFloat? = nil) {
        self.followsEnd = followsEnd
        self.pointY = pointY
    }

    /// The offset to restore when the tab is opened again, or nil when the
    /// tab was at the end and should keep following it.
    var restorePointY: CGFloat? {
        followsEnd ? nil : pointY
    }

    mutating func remember(followsEnd: Bool, pointY: CGFloat) {
        self.followsEnd = followsEnd
        self.pointY = pointY
    }
}
