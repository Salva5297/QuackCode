import Foundation
import UIKit
import UserNotifications

extension Notification.Name {
    /// A notification of a completed turn was tapped: its object is the target.
    static let turnNotificationOpened = Notification.Name("opencode.turnNotificationOpened")
}

/// Local completion notifications for the end of a turn. Only a full
/// main-agent completion reaches this notifier: `CompletionNotificationGate`
/// decides whether to post, and `announce` refuses any non-notifying decision.
/// They are local notifications posted while iOS still runs the app; tapping
/// one opens its chat (`PermissionNotifier` is the notifications' delegate).
@MainActor
final class TurnNotifier {
    static let shared = TurnNotifier()

    /// Where the switch in Settings is saved: on unless turned off.
    static let enabledKey = "opencode.turn.notifications"
    static let notificationPrefix = "opencode.turn.end."

    private var isForeground = true
    private var visibleSessionID: String?

    /// On unless turned off in Settings.
    static func isEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? true
    }

    static func storeEnabled(_ value: Bool, defaults: UserDefaults = .standard) {
        defaults.set(value, forKey: enabledKey)
    }

    var isEnabled: Bool {
        get { Self.isEnabled() }
        set { Self.storeEnabled(newValue) }
    }

    static func notificationID(forKey key: String) -> String {
        notificationPrefix + key
    }

    static func notificationID(for sessionID: String) -> String {
        notificationID(forKey: sessionID)
    }

    static func notificationID(for source: CompletionSource) -> String {
        notificationID(forKey: source.notificationKey)
    }

    static func questionNotificationID(forKey key: String) -> String {
        HarnessQuestionAlerts.notificationID(forKey: key)
    }

    /// The session of a legacy notification of a finished turn, if it is one.
    static func sessionID(in userInfo: [AnyHashable: Any]) -> String? {
        guard let value = userInfo["turnSessionID"] as? String, !value.isEmpty else {
            return nil
        }
        return value
    }

    /// The chat a completion notification points at, if it is one.
    static func target(in userInfo: [AnyHashable: Any]) -> CompletionNotificationTarget? {
        if let conversation = userInfo["turnConversationID"] as? String,
           let conversationID = UUID(uuidString: conversation),
           let key = userInfo["turnKey"] as? String
        {
            if key == CompletionSource.harnessKey(conversationID: conversationID),
               let connection = userInfo["turnConnectionID"] as? String,
               let connectionID = UUID(uuidString: connection)
            {
                return .harness(conversationID: conversationID, connectionID: connectionID)
            }
            if key == CompletionSource.localModelKey(conversationID: conversationID) {
                return .localModel(conversationID: conversationID)
            }
        }
        if let sessionID = userInfo["turnSessionID"] as? String, !sessionID.isEmpty {
            return .openCode(sessionID: sessionID)
        }
        return nil
    }

    /// The chat on screen: its end is not announced, it is already seen.
    /// `visibleSessionID` carries the visibility/notification key (OpenCode
    /// session id or `harness-<uuid>`).
    func setForeground(_ foreground: Bool, visibleSessionID: String?) {
        isForeground = foreground
        self.visibleSessionID = foreground ? visibleSessionID : nil
    }

    /// Changes the chat on screen without touching whether the app is in front.
    func setVisibleChat(_ sessionID: String?) {
        visibleSessionID = isForeground ? sessionID : nil
    }

    /// Asks iOS for permission to show the notifications, once. Turning the
    /// switch in Settings on asks for it the same way.
    func prepare() {
        guard isEnabled else { return }
        Task { _ = await PermissionNotifier.shared.requestAuthorization() }
    }

    /// Posts a completion notification only when the gate approved a full
    /// main-agent completion. Failures, stops and blocked turns never post.
    func announce(
        decision: CompletionNotificationDecision,
        title: String,
        conversationID: UUID? = nil,
        connectionID: UUID? = nil
    ) {
        guard isEnabled else { return }
        guard decision.shouldNotify, let source = decision.source else { return }
        let key = source.notificationKey
        guard !key.isEmpty else { return }
        if isForeground, key == visibleSessionID { return }

        let userInfo: [String: String]
        switch source.kind {
        case .openCode:
            if let conversationID, let connectionID {
                userInfo = [
                    "turnConversationID": conversationID.uuidString,
                    "turnConnectionID": connectionID.uuidString,
                    "turnKey": key
                ]
            } else {
                userInfo = [
                    "turnSessionID": key,
                    "turnKey": key
                ]
            }
        case .claudeCode, .codex, .antigravity:
            guard let conversationID, let connectionID else { return }
            userInfo = [
                "turnConversationID": conversationID.uuidString,
                "turnConnectionID": connectionID.uuidString,
                "turnKey": key
            ]
        case .localModel:
            guard let conversationID else { return }
            userInfo = [
                "turnConversationID": conversationID.uuidString,
                "turnKey": key
            ]
        }

        let content = UNMutableNotificationContent()
        content.title = Self.title(chatTitle: title)
        content.body = Self.body(.finished)
        content.sound = .default
        content.threadIdentifier = key
        content.userInfo = userInfo

        let request = UNNotificationRequest(
            identifier: Self.notificationID(for: source),
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    func announceForm(sessionID: String, title: String, form: SessionQuestionForm) {
        guard isEnabled, let first = form.fields.first else { return }
        let content = UNMutableNotificationContent()
        content.title = L("Pregunta", "Question") + " · " + title
        content.body = ToolPresentation.collapsedHead(first.prompt, limit: 240)
        content.sound = .default
        content.threadIdentifier = sessionID
        content.userInfo = ["turnSessionID": sessionID]
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: Self.questionNotificationID(forKey: sessionID), content: content, trigger: nil
        ))
    }

    /// A harness is waiting for an answer: the notification says which chat
    /// asks and what it asks, and tapping it opens that chat's question card.
    /// Questions also need attention when the chat is on screen.
    func announceQuestion(_ notice: HarnessQuestionNotice) {
        guard isEnabled else { return }
        let key = CompletionSource.harnessKey(conversationID: notice.conversationID)

        let content = UNMutableNotificationContent()
        content.title = HarnessQuestionAlerts.title(notice)
        content.body = HarnessQuestionAlerts.body(notice)
        content.sound = .default
        content.threadIdentifier = key
        content.userInfo = [
            "turnConversationID": notice.conversationID.uuidString,
            "turnConnectionID": notice.connectionID.uuidString,
            "turnKey": key
        ]

        let request = UNNotificationRequest(
            identifier: Self.questionNotificationID(forKey: key),
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    /// One of the notifications was tapped: it goes away and the app opens the
    /// chat it belongs to.
    func receive(target: CompletionNotificationTarget) {
        let key: String
        switch target {
        case .openCode(let sessionID):
            key = sessionID
        case .localModel(let conversationID):
            key = CompletionSource.localModelKey(conversationID: conversationID)
        case .harness(let conversationID, _):
            key = CompletionSource.harnessKey(conversationID: conversationID)
        }
        UNUserNotificationCenter.current()
            .removeDeliveredNotifications(withIdentifiers: Self.notificationIDs(forKey: key))
        NotificationCenter.default.post(name: .turnNotificationOpened, object: target)
    }

    func receive(sessionID: String) {
        receive(target: .openCode(sessionID: sessionID))
    }

    /// Withdraws a notification by its visibility/notification key.
    func clear(key: String) {
        let identifiers = Self.notificationIDs(forKey: key)
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    /// Withdraws only the question notice of a chat: it was answered, skipped
    /// or expired, and the turn's own notification (if any) stays.
    func clearQuestion(key: String) {
        let identifier = Self.questionNotificationID(forKey: key)
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
    }

    /// Withdraws a chat's notification (its turn started again, say).
    func clear(sessionID: String) {
        clear(key: sessionID)
    }

    private static func notificationIDs(forKey key: String) -> [String] {
        [notificationID(forKey: key), questionNotificationID(forKey: key)]
    }

    private static func title(chatTitle: String) -> String {
        let trimmed = chatTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return L("Sesión terminada", "Session finished")
        }
        return trimmed
    }

    private static func body(_ outcome: TurnOutcome) -> String {
        switch outcome {
        case .finished:
            return L("El agente ha terminado el turno.", "The agent has finished the turn.")
        case .failed(let message):
            let collapsed = ToolPresentation.collapsedHead(message, limit: 240)
            return collapsed.isEmpty
                ? L("El turno ha fallado.", "The turn failed.")
                : L("El turno ha fallado: ", "The turn failed: ") + collapsed
        case .interrupted(let message):
            let collapsed = ToolPresentation.collapsedHead(message, limit: 240)
            return collapsed.isEmpty
                ? L("El turno se ha detenido.", "The turn was interrupted.")
                : L("El turno se ha detenido: ", "The turn was interrupted: ") + collapsed
        }
    }
}
