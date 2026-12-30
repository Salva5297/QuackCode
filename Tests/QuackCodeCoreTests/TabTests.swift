import XCTest
@testable import QuackCodeCore

final class TabTests: XCTestCase {
    func testRoundTrip() throws {
        let tabs: [Tab] = [
            .chat(sessionID: "ses_1"),
            .terminal(ptyID: "pty_1", cwd: "/tmp"),
            .ssh(profile: SSHProfile(host: "0.0.0.0", username: "usuario")),
            .browser(url: "http://0.0.0.0:3000", title: "REST"),
            .file(path: "Sources/App.swift", directory: "/Users/ana/proyecto")
        ]

        for tab in tabs {
            let data = try JSONEncoder().encode(tab)
            XCTAssertEqual(try JSONDecoder().decode(Tab.self, from: data), tab)
        }
    }

    func testDecodesOlderPayloadWithoutOptionalKeys() throws {
        let browser = try JSONDecoder().decode(
            Tab.self,
            from: Data(#"{"kind":"browser","url":"http://x"}"#.utf8)
        )
        XCTAssertEqual(browser, .browser(url: "http://x", title: ""))

        let terminal = try JSONDecoder().decode(
            Tab.self,
            from: Data(#"{"kind":"terminal","ptyID":"pty_1"}"#.utf8)
        )
        XCTAssertEqual(terminal, .terminal(ptyID: "pty_1", cwd: ""))

        let file = try JSONDecoder().decode(
            Tab.self,
            from: Data(#"{"kind":"file","path":"a.swift"}"#.utf8)
        )
        XCTAssertEqual(file, .file(path: "a.swift", directory: ""))
    }

    func testDecodingUnknownKindThrows() {
        XCTAssertThrowsError(
            try JSONDecoder().decode(Tab.self, from: Data(#"{"kind":"dibujo"}"#.utf8))
        )
    }

    func testKindAndIcon() {
        XCTAssertEqual(Tab.chat(sessionID: "a").kind, .chat)
        XCTAssertEqual(Tab.terminal(ptyID: "a", cwd: "").kind, .terminal)
        XCTAssertEqual(
            Tab.ssh(profile: SSHProfile(host: "0.0.0.0", username: "usuario")).kind,
            .ssh
        )
        XCTAssertEqual(Tab.browser(url: "http://x", title: "").kind, .browser)
        XCTAssertEqual(Tab.file(path: "a", directory: "").kind, .file)

        let icons = [
            Tab.chat(sessionID: "a").iconName,
            Tab.terminal(ptyID: "a", cwd: "").iconName,
            Tab.ssh(profile: SSHProfile(host: "0.0.0.0", username: "usuario")).iconName,
            Tab.browser(url: "http://x", title: "").iconName,
            Tab.file(path: "a", directory: "").iconName
        ]
        XCTAssertEqual(Set(icons).count, 5)
        XCTAssertEqual(TabKind.chat.label, "Chat")
        XCTAssertEqual(TabKind.ssh.label, "SSH")
        withLanguage(.spanish) {
            XCTAssertEqual(TabKind.file.label, "Archivo")
        }
        withLanguage(.english) {
            XCTAssertEqual(TabKind.file.label, "File")
        }
    }

    func testAccessorsOnlyMatchTheirCase() {
        let chat = Tab.chat(sessionID: "ses_1")
        XCTAssertEqual(chat.chatSessionID, "ses_1")
        XCTAssertNil(chat.terminalPtyID)
        XCTAssertNil(chat.terminalCwd)

        let terminal = Tab.terminal(ptyID: "pty_1", cwd: "/tmp")
        XCTAssertEqual(terminal.terminalPtyID, "pty_1")
        XCTAssertEqual(terminal.terminalCwd, "/tmp")
        XCTAssertNil(terminal.chatSessionID)
        XCTAssertNil(terminal.sshProfile)

        let ssh = Tab.ssh(profile: SSHProfile(host: "0.0.0.0", username: "usuario"))
        XCTAssertEqual(ssh.sshProfile?.host, "0.0.0.0")
        XCTAssertNil(ssh.terminalPtyID)
        XCTAssertNil(ssh.chatSessionID)

        let file = Tab.file(path: "a.swift", directory: "/repo")
        XCTAssertNil(file.chatSessionID)
        XCTAssertNil(file.terminalPtyID)
        XCTAssertNil(file.terminalCwd)
    }

    func testEqualityAndHashing() {
        XCTAssertEqual(Tab.chat(sessionID: "a"), Tab.chat(sessionID: "a"))
        XCTAssertNotEqual(Tab.chat(sessionID: "a"), Tab.chat(sessionID: "b"))
        XCTAssertEqual(Set([Tab.chat(sessionID: "a"), .chat(sessionID: "a")]).count, 1)
    }

    func testTabItemRoundTrip() throws {
        let item = TabItem(tab: .chat(sessionID: "ses_1"), titleOverride: "Login")
        let data = try JSONEncoder().encode(item)
        let decoded = try JSONDecoder().decode(TabItem.self, from: data)

        XCTAssertEqual(decoded.id, item.id)
        XCTAssertEqual(decoded.tab, item.tab)
        XCTAssertEqual(decoded.titleOverride, "Login")
        XCTAssertNil(decoded.customTitle)
    }

    func testTabItemKeepsTheUsersOwnTitle() throws {
        let item = TabItem(
            tab: .chat(sessionID: "ses_1"),
            titleOverride: "Login",
            customTitle: "Mi login"
        )
        let decoded = try JSONDecoder().decode(TabItem.self, from: JSONEncoder().encode(item))

        XCTAssertEqual(decoded.customTitle, "Mi login")
        XCTAssertEqual(decoded.titleOverride, "Login")
    }

    func testBrowserTabMatcherFindsTheOpenSettingsTab() {
        let chat = TabItem(tab: .chat(sessionID: "a"))
        let settings = TabItem(tab: .browser(url: "https://mac.ts.net/settings", title: "OpenCode"))
        let other = TabItem(tab: .browser(url: "https://example.com", title: "Example"))
        let tabs = [chat, other, settings]

        XCTAssertEqual(
            BrowserTabMatcher.existingTabID(for: "https://mac.ts.net", in: tabs),
            settings.id
        )
        XCTAssertNil(
            BrowserTabMatcher.existingTabID(for: "https://other.ts.net", in: tabs)
        )
        XCTAssertNil(
            BrowserTabMatcher.existingTabID(for: "", in: tabs)
        )
    }

    func testBrowserTabMatcherPrefersTheExactTabOverAnEarlierSameOriginOne() {
        let otherPage = TabItem(tab: .browser(url: "https://mac.ts.net/other", title: "Other"))
        let settings = TabItem(tab: .browser(url: "https://mac.ts.net", title: "OpenCode"))
        let tabs = [otherPage, settings]

        XCTAssertEqual(
            BrowserTabMatcher.existingTabID(for: "https://mac.ts.net", in: tabs),
            settings.id
        )
    }

    func testBrowserTabMatcherExactOnlyMatchesTheSamePage() {
        let otherPage = TabItem(tab: .browser(url: "https://mac.ts.net/other", title: "Other"))
        let docs = TabItem(tab: .browser(url: "https://mac.ts.net/docs", title: "Docs"))
        let tabs = [otherPage, docs]

        XCTAssertEqual(
            BrowserTabMatcher.exactTabID(for: "https://mac.ts.net/docs", in: tabs),
            docs.id
        )
        XCTAssertNil(
            BrowserTabMatcher.exactTabID(for: "https://mac.ts.net/docs#intro", in: tabs)
        )
        XCTAssertNil(
            BrowserTabMatcher.exactTabID(for: "https://mac.ts.net", in: tabs)
        )
    }

    func testBrowserTabMatcherExactTreatsEmptyAndRootPathAsTheSamePage() {
        let root = TabItem(tab: .browser(url: "https://example.com/", title: "Example"))
        XCTAssertEqual(
            BrowserTabMatcher.exactTabID(for: "https://example.com", in: [root]),
            root.id
        )
    }

    func testTabItemDecodesWorkspaceWithoutCustomTitle() throws {
        let json = """
        {"id":"\(UUID().uuidString)","tab":{"kind":"chat","sessionID":"ses_1"},"titleOverride":"Login"}
        """
        let item = try JSONDecoder().decode(TabItem.self, from: Data(json.utf8))

        XCTAssertNil(item.customTitle)
        XCTAssertEqual(item.titleOverride, "Login")
    }

    func testReplacingTerminalKeepsIdentityNamesAndPlace() {
        let first = TabItem(tab: .chat(sessionID: "a"))
        let terminal = TabItem(
            tab: .terminal(ptyID: "pty_old", cwd: "/repo"),
            titleOverride: "Servidor",
            customTitle: "Mi terminal"
        )
        let last = TabItem(tab: .browser(url: "http://x", title: "x"))

        let replaced = terminal.replacingTerminal(ptyID: "pty_new", cwd: "/repo/sub")

        XCTAssertEqual(replaced.id, terminal.id)
        XCTAssertEqual(replaced.tab, .terminal(ptyID: "pty_new", cwd: "/repo/sub"))
        XCTAssertEqual(replaced.titleOverride, "Servidor")
        XCTAssertEqual(replaced.customTitle, "Mi terminal")
        XCTAssertEqual([first.id, replaced.id, last.id], [first.id, terminal.id, last.id])

        let chat = first.replacingTerminal(ptyID: "pty_new", cwd: "/repo")
        XCTAssertEqual(chat, first)
    }
}

final class WorkspaceTests: XCTestCase {
    func testStateRoundTripKeepsOrderAndActiveTab() throws {
        let first = TabItem(tab: .chat(sessionID: "a"))
        let second = TabItem(tab: .terminal(ptyID: "b", cwd: "/tmp"))
        let state = WorkspaceState(
            tabs: [first, second],
            activeTabID: second.id,
            splitTabID: first.id
        )

        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(WorkspaceState.self, from: data)

        XCTAssertEqual(decoded.tabs.map(\.tab), state.tabs.map(\.tab))
        XCTAssertEqual(decoded.activeTabID, second.id)
        XCTAssertEqual(decoded.splitTabID, first.id)
    }

    func testWorkspaceIgnoresTheOldBottomTab() throws {
        // A workspace saved before the stacked pane was removed still has
        // `bottomTabID`: it is ignored instead of failing to decode.
        let item = TabItem(tab: .chat(sessionID: "ses_1"))
        let data = try JSONSerialization.data(withJSONObject: [
            "tabs": [[
                "id": item.id.uuidString,
                "tab": ["kind": "chat", "sessionID": "ses_1"]
            ]],
            "activeTabID": item.id.uuidString,
            "bottomTabID": item.id.uuidString
        ])
        let decoded = try JSONDecoder().decode(WorkspaceState.self, from: data)

        XCTAssertEqual(decoded.tabs.map(\.id), [item.id])
        XCTAssertEqual(decoded.activeTabID, item.id)
        XCTAssertNil(decoded.splitTabID)
    }

    func testStateNormalizesSplitOnActiveAndMissingTabs() {
        let first = TabItem(tab: .chat(sessionID: "a"))
        let second = TabItem(tab: .browser(url: "http://x", title: "x"))

        let duplicate = WorkspaceState(
            tabs: [first],
            activeTabID: first.id,
            splitTabID: first.id
        ).normalized()
        XCTAssertEqual(duplicate.activeTabID, first.id)
        XCTAssertNil(duplicate.splitTabID)

        let missingSplit = WorkspaceState(
            tabs: [first],
            activeTabID: first.id,
            splitTabID: second.id
        ).normalized()
        XCTAssertEqual(missingSplit.activeTabID, first.id)
        XCTAssertNil(missingSplit.splitTabID)

        let missingActive = WorkspaceState(
            tabs: [first, second],
            activeTabID: UUID(),
            splitTabID: second.id
        ).normalized()
        XCTAssertEqual(missingActive.activeTabID, first.id)
        XCTAssertEqual(missingActive.splitTabID, second.id)
    }

    func testStorageSavesAndLoadsTheStateNormalized() throws {
        let defaults = Fixture.defaults()
        let id = UUID()
        let item = TabItem(tab: .chat(sessionID: "ses_1"))
        let state = WorkspaceState(
            tabs: [item],
            activeTabID: item.id,
            splitTabID: item.id
        )
        WorkspaceStorage.save(state, for: id, defaults: defaults)

        let loaded = try XCTUnwrap(WorkspaceStorage.load(for: id, defaults: defaults))
        XCTAssertEqual(loaded.tabs.map(\.id), [item.id])
        XCTAssertEqual(loaded.activeTabID, item.id)
        XCTAssertNil(loaded.splitTabID)
    }

    func testStorageUsesPerServerKeys() {
        let id = UUID()
        XCTAssertEqual(WorkspaceStorage.key(for: nil), "opencode.workspace.v1")
        XCTAssertEqual(WorkspaceStorage.key(for: id), "opencode.workspace.\(id.uuidString)")
    }

    func testStorageSaveLoadAndRemove() {
        let defaults = Fixture.defaults()
        let id = UUID()
        let state = WorkspaceState(tabs: [TabItem(tab: .chat(sessionID: "ses_1"))])

        XCTAssertNil(WorkspaceStorage.load(for: id, defaults: defaults))

        WorkspaceStorage.save(state, for: id, defaults: defaults)
        XCTAssertEqual(WorkspaceStorage.load(for: id, defaults: defaults)?.tabs.count, 1)

        WorkspaceStorage.remove(for: id, defaults: defaults)
        XCTAssertNil(WorkspaceStorage.load(for: id, defaults: defaults))
    }

    func testWorkspacesDoNotLeakBetweenServers() {
        let defaults = Fixture.defaults()
        let one = UUID()
        let two = UUID()

        WorkspaceStorage.save(WorkspaceState(tabs: [TabItem(tab: .chat(sessionID: "uno"))]), for: one, defaults: defaults)
        WorkspaceStorage.save(WorkspaceState(tabs: [TabItem(tab: .chat(sessionID: "dos"))]), for: two, defaults: defaults)

        XCTAssertEqual(WorkspaceStorage.load(for: one, defaults: defaults)?.tabs.first?.tab, .chat(sessionID: "uno"))
        XCTAssertEqual(WorkspaceStorage.load(for: two, defaults: defaults)?.tabs.first?.tab, .chat(sessionID: "dos"))
    }

    func testLocalChatTabRoundTripKindIconAndHelpers() throws {
        let conversationID = UUID()
        let endpointID = UUID()
        let tab = Tab.localChat(conversationID: conversationID, endpointID: endpointID)

        let data = try JSONEncoder().encode(tab)
        XCTAssertEqual(try JSONDecoder().decode(Tab.self, from: data), tab)
        XCTAssertEqual(tab.kind, .localChat)
        XCTAssertEqual(tab.kind.rawValue, "localChat")
        XCTAssertEqual(tab.iconName, "cpu")
        XCTAssertEqual(tab.localChatConversationID, conversationID)
        XCTAssertEqual(tab.localEndpointID, endpointID)
        XCTAssertNil(Tab.chat(sessionID: "s").localChatConversationID)
        XCTAssertNil(Tab.chat(sessionID: "s").localEndpointID)

        withLanguage(.spanish) { XCTAssertEqual(TabKind.localChat.label, "Local") }
        withLanguage(.english) { XCTAssertEqual(TabKind.localChat.label, "Local") }

        let legacyChat = try JSONDecoder().decode(
            Tab.self,
            from: Data(#"{"kind":"chat","sessionID":"ses_1"}"#.utf8)
        )
        XCTAssertEqual(legacyChat, .chat(sessionID: "ses_1"))
        let legacyBrowser = try JSONDecoder().decode(
            Tab.self,
            from: Data(#"{"kind":"browser","url":"http://x"}"#.utf8)
        )
        XCTAssertEqual(legacyBrowser, .browser(url: "http://x", title: ""))
    }

    func testWorkspaceStateWithLocalTabRoundTrips() throws {
        let conversationID = UUID()
        let endpointID = UUID()
        let item = TabItem(tab: .localChat(conversationID: conversationID, endpointID: endpointID))
        let state = WorkspaceState(tabs: [item], activeTabID: item.id, splitTabID: nil)
        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(WorkspaceState.self, from: data)
        XCTAssertEqual(decoded.tabs.map(\.tab), [.localChat(conversationID: conversationID, endpointID: endpointID)])
        XCTAssertEqual(decoded.activeTabID, item.id)
    }

    func testHarnessTabRoundTripKindIconAndAccessors() throws {
        let conversationID = UUID()
        let connectionID = UUID()
        let tab = Tab.harness(conversationID: conversationID, connectionID: connectionID)
        let data = try JSONEncoder().encode(tab)
        XCTAssertEqual(try JSONDecoder().decode(Tab.self, from: data), tab)

        XCTAssertEqual(tab.kind, .harness)
        XCTAssertEqual(tab.iconName, "hammer")
        withLanguage(.spanish) { XCTAssertEqual(TabKind.harness.label, "Arnés") }
        withLanguage(.english) { XCTAssertEqual(TabKind.harness.label, "Harness") }

        XCTAssertEqual(tab.harnessConversationID, conversationID)
        XCTAssertEqual(tab.harnessConnectionID, connectionID)
        XCTAssertNil(tab.chatSessionID)
        XCTAssertNil(tab.terminalPtyID)
        XCTAssertNil(tab.terminalCwd)
        XCTAssertNil(tab.sshProfile)
        XCTAssertNil(tab.localChatConversationID)
        XCTAssertNil(tab.localEndpointID)

        let chat = Tab.chat(sessionID: "ses_1")
        XCTAssertNil(chat.harnessConversationID)
        XCTAssertNil(chat.harnessConnectionID)

        let item = TabItem(tab: tab)
        let itemData = try JSONEncoder().encode(item)
        let decodedItem = try JSONDecoder().decode(TabItem.self, from: itemData)
        XCTAssertEqual(decodedItem.id, item.id)
        XCTAssertEqual(decodedItem.tab, tab)

        let legacy = try JSONDecoder().decode(
            Tab.self,
            from: Data(#"{"kind":"chat","sessionID":"ses_1"}"#.utf8)
        )
        XCTAssertEqual(legacy, .chat(sessionID: "ses_1"))
        XCTAssertThrowsError(
            try JSONDecoder().decode(Tab.self, from: Data(#"{"kind":"unknownKind"}"#.utf8))
        )
    }

    func testTabStripKeepsTheActiveTabInView() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appendingPathComponent("QuackCode/Views/TabStripView.swift"),
            encoding: .utf8
        )
        for marker in [
            "ScrollViewReader { proxy in",
            ".id(item.id)",
            "onChange(of: model.activeTabID, initial: true)",
            "proxy.scrollTo(id, anchor: .center)"
        ] {
            XCTAssertTrue(source.contains(marker), "Falta \(marker) en TabStripView.swift")
        }
    }
}
