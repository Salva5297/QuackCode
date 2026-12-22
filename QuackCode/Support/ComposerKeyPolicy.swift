import Foundation

/// What the user pressed in a chat composer.
enum ComposerKey: Equatable {
    case returnKey
    case sendArrow
}

/// What a composer key does.
enum ComposerKeyAction: Equatable {
    case insertNewline
    case send
}

/// Return adds a line; only the send arrow sends.
enum ComposerKeyPolicy {
    static func action(for key: ComposerKey) -> ComposerKeyAction {
        switch key {
        case .returnKey:
            return .insertNewline
        case .sendArrow:
            return .send
        }
    }
}

/// Pure edits the composers share, so the Return rule can be tested off-device.
enum ComposerTextEditing {
    static func insertingNewline(into draft: String) -> String {
        draft + "\n"
    }

    static func canSend(_ draft: String) -> Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
