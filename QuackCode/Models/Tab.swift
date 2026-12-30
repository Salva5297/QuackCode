import Foundation

/// A tab of the app: an agent chat, a server terminal, a direct SSH terminal
/// or a browser.
enum Tab: Hashable {
    case chat(sessionID: String)
    case terminal(ptyID: String, cwd: String)
    case ssh(profile: SSHProfile)
    case browser(url: String, title: String)
    case file(path: String, directory: String)
    case localChat(conversationID: UUID, endpointID: UUID)
    case harness(conversationID: UUID, connectionID: UUID)
}

enum TabKind: String, Codable {
    case chat
    case terminal
    case ssh
    case browser
    case file
    case localChat
    case harness

    var label: String {
        switch self {
        case .chat:
            return "Chat"
        case .terminal:
            return "Terminal"
        case .ssh:
            return "SSH"
        case .browser:
            return L("Navegador", "Browser")
        case .file:
            return L("Archivo", "File")
        case .localChat:
            return L("Local", "Local")
        case .harness:
            return L("Arnés", "Harness")
        }
    }
}

extension Tab {
    var kind: TabKind {
        switch self {
        case .chat:
            return .chat
        case .terminal:
            return .terminal
        case .ssh:
            return .ssh
        case .browser:
            return .browser
        case .file:
            return .file
        case .localChat:
            return .localChat
        case .harness:
            return .harness
        }
    }

    var iconName: String {
        switch self {
        case .chat:
            return "bubble.left.and.text.bubble.right"
        case .terminal:
            return "terminal"
        case .ssh:
            return "network"
        case .browser:
            return "globe"
        case .file:
            return "doc.text"
        case .localChat:
            return "cpu"
        case .harness:
            return "hammer"
        }
    }

    var chatSessionID: String? {
        if case .chat(let sessionID) = self { return sessionID }
        return nil
    }

    var terminalPtyID: String? {
        if case .terminal(let ptyID, _) = self { return ptyID }
        return nil
    }

    var terminalCwd: String? {
        if case .terminal(_, let cwd) = self { return cwd }
        return nil
    }

    var sshProfile: SSHProfile? {
        if case .ssh(let profile) = self { return profile }
        return nil
    }

    var localChatConversationID: UUID? {
        if case .localChat(let conversationID, _) = self { return conversationID }
        return nil
    }

    var localEndpointID: UUID? {
        if case .localChat(_, let endpointID) = self { return endpointID }
        return nil
    }

    var harnessConversationID: UUID? {
        if case .harness(let conversationID, _) = self { return conversationID }
        return nil
    }

    var harnessConnectionID: UUID? {
        if case .harness(_, let connectionID) = self { return connectionID }
        return nil
    }
}

extension Tab: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind
        case sessionID
        case ptyID
        case cwd
        case profile
        case url
        case title
        case path
        case directory
        case conversationID
        case endpointID
        case connectionID
    }

    private enum Kind: String, Codable {
        case chat
        case terminal
        case ssh
        case browser
        case file
        case localChat
        case harness
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .chat:
            self = .chat(sessionID: try container.decode(String.self, forKey: .sessionID))
        case .terminal:
            self = .terminal(
                ptyID: try container.decode(String.self, forKey: .ptyID),
                cwd: try container.decodeIfPresent(String.self, forKey: .cwd) ?? ""
            )
        case .ssh:
            self = .ssh(profile: try container.decode(SSHProfile.self, forKey: .profile))
        case .browser:
            self = .browser(
                url: try container.decode(String.self, forKey: .url),
                title: try container.decodeIfPresent(String.self, forKey: .title) ?? ""
            )
        case .file:
            self = .file(
                path: try container.decode(String.self, forKey: .path),
                directory: try container.decodeIfPresent(String.self, forKey: .directory) ?? ""
            )
        case .localChat:
            self = .localChat(
                conversationID: try container.decode(UUID.self, forKey: .conversationID),
                endpointID: try container.decode(UUID.self, forKey: .endpointID)
            )
        case .harness:
            self = .harness(
                conversationID: try container.decode(UUID.self, forKey: .conversationID),
                connectionID: try container.decode(UUID.self, forKey: .connectionID)
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .chat(let sessionID):
            try container.encode(Kind.chat, forKey: .kind)
            try container.encode(sessionID, forKey: .sessionID)
        case .terminal(let ptyID, let cwd):
            try container.encode(Kind.terminal, forKey: .kind)
            try container.encode(ptyID, forKey: .ptyID)
            try container.encode(cwd, forKey: .cwd)
        case .ssh(let profile):
            try container.encode(Kind.ssh, forKey: .kind)
            try container.encode(profile, forKey: .profile)
        case .browser(let url, let title):
            try container.encode(Kind.browser, forKey: .kind)
            try container.encode(url, forKey: .url)
            try container.encode(title, forKey: .title)
        case .file(let path, let directory):
            try container.encode(Kind.file, forKey: .kind)
            try container.encode(path, forKey: .path)
            try container.encode(directory, forKey: .directory)
        case .localChat(let conversationID, let endpointID):
            try container.encode(Kind.localChat, forKey: .kind)
            try container.encode(conversationID, forKey: .conversationID)
            try container.encode(endpointID, forKey: .endpointID)
        case .harness(let conversationID, let connectionID):
            try container.encode(Kind.harness, forKey: .kind)
            try container.encode(conversationID, forKey: .conversationID)
            try container.encode(connectionID, forKey: .connectionID)
        }
    }
}

/// Tab with a stable identity: the view and persistence use `id`, the
/// server content lives in `tab`.
struct TabItem: Identifiable, Hashable, Codable {
    let id: UUID
    var tab: Tab
    var titleOverride: String?
    /// Name the user set with "Rename"; it wins over the server's and over the
    /// one the app caches in `titleOverride`.
    var customTitle: String?

    init(
        id: UUID = UUID(),
        tab: Tab,
        titleOverride: String? = nil,
        customTitle: String? = nil
    ) {
        self.id = id
        self.tab = tab
        self.titleOverride = titleOverride
        self.customTitle = customTitle
    }
}

extension TabItem {
    /// The same tab pointing at a new terminal: its identity, its names and
    /// its place stay, so the strip and the active or split pane keep it.
    func replacingTerminal(ptyID: String, cwd: String) -> TabItem {
        guard case .terminal = tab else { return self }
        var copy = self
        copy.tab = .terminal(ptyID: ptyID, cwd: cwd)
        return copy
    }
}

/// Finds the browser tab already opened for a server's web UI: an exact
/// address wins, otherwise the first tab on the same origin (even after it
/// navigated inside the server).
enum BrowserTabMatcher {
    static func existingTabID(for address: String, in tabs: [TabItem]) -> UUID? {
        guard let target = BrowserURL.normalize(address) else { return nil }

        var sameOrigin: UUID?
        for item in tabs {
            guard case .browser(let raw, _) = item.tab,
                  let candidate = BrowserURL.normalize(raw)
            else {
                continue
            }

            if samePage(candidate, target) {
                return item.id
            }
            if sameOrigin == nil, BrowserURL.sameOrigin(candidate, target) {
                sameOrigin = item.id
            }
        }
        return sameOrigin
    }

    /// The browser tab already showing exactly this page, if any. A link in
    /// an answer reuses it instead of stacking duplicate browser tabs.
    static func exactTabID(for address: String, in tabs: [TabItem]) -> UUID? {
        guard let target = BrowserURL.normalize(address) else { return nil }
        for item in tabs {
            guard case .browser(let raw, _) = item.tab,
                  let candidate = BrowserURL.normalize(raw),
                  samePage(candidate, target)
            else {
                continue
            }
            return item.id
        }
        return nil
    }

    private static func samePage(_ first: URL, _ second: URL) -> Bool {
        guard BrowserURL.sameOrigin(first, second) else { return false }
        let firstPath = first.path.isEmpty ? "/" : first.path
        let secondPath = second.path.isEmpty ? "/" : second.path
        return firstPath == secondPath
            && first.query == second.query
            && first.fragment == second.fragment
    }
}
