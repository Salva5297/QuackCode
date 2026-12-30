// swift-tools-version: 6.0
import PackageDescription

/// Test suite for the app's pure logic.
///
/// The app itself is built with `QuackCode.xcodeproj`. This package does not
/// bundle it: it compiles only the files without SwiftUI or UIKit so that
/// `swift test` runs on the Mac, with no simulator and no server. A new pure
/// logic file has to be added to `coreSources` too, and the Xcode project picks
/// it up on its own (it is a synchronized group).
let coreSources = [
    "Models/AgentActivity.swift",
    "Models/ChatModels.swift",
    "Models/CompletionNotificationGate.swift",
    "Models/ClaudeHarness.swift",
    "Models/CodexHarness.swift",
    "Models/CodexAppServer.swift",
    "Models/AntigravityHarness.swift",
    "Models/OpenCodeHarness.swift",
    "Models/ACPClient.swift",
    "Models/ConnectionSettings.swift",
    "Models/FileModels.swift",
    "Models/GitCLIHistory.swift",
    "Models/GitCLIOutput.swift",
    "Models/GitDemoFixtures.swift",
    "Models/GitHostStore.swift",
    "Models/GitModels.swift",
    "Models/HandoffModels.swift",
    "Models/HarnessBoard.swift",
    "Models/HarnessChatModels.swift",
    "Models/HarnessQuestionModels.swift",
    "Models/HarnessQuestionCodecs.swift",
    "Models/HarnessInteractiveProtocol.swift",
    "Models/HarnessConnection.swift",
    "Models/HarnessScript.swift",
    "Models/LocalChatModels.swift",
    "Models/LocalEndpointDetector.swift",
    "Models/LocalEndpointModels.swift",
    "Models/LocalEndpointStore.swift",
    "Models/LocalModelCatalog.swift",
    "Models/PermissionAlerts.swift",
    "Models/PtyModels.swift",
    "Models/RelayModels.swift",
    "Models/ServerCatalog.swift",
    "Models/ServerPairing.swift",
    "Models/SSHProfile.swift",
    "Models/Tab.swift",
    "Networking/DemoLocalFixtures.swift",
    "Networking/DemoServer.swift",
    "Networking/EventStream.swift",
    "Networking/GitAPIClient.swift",
    "Networking/GitCLIExecutor.swift",
    "Networking/LocalChatRequestBuilder.swift",
    "Networking/LocalEndpointClient.swift",
    "Networking/OpenCodeClient.swift",
    "Networking/PairingHandshake.swift",
    "Networking/PtySocket.swift",
    "Networking/TailscaleHost.swift",
    "Networking/TailscaleStatus.swift",
    "Browser/BrowserURL.swift",
    "Files/FilesTreeModel.swift",
    "Files/MarkdownBlocks.swift",
    "Files/TextLayout.swift",
    "Store/WorkspacePersistence.swift",
    "Support/AddressText.swift",
    "Support/AppVersion.swift",
    "Support/ChatMessageCache.swift",
    "Support/ChatScrollPolicy.swift",
    "Support/ColorStyleChoice.swift",
    "Support/ComposerKeyPolicy.swift",
    "Support/ConnectionRecovery.swift",
    "Support/ErrorText.swift",
    "Support/EventStreamBackoff.swift",
    "Support/GitCLI.swift",
    "Support/HandoffEngine.swift",
    "Support/HarnessDemoFixtures.swift",
    "Support/JSONValue.swift",
    "Support/LocalChatEngine.swift",
    "Support/LocalChatStreamDecoder.swift",
    "Support/LocalConversationStore.swift",
    "Support/LocalDemo.swift",
    "Support/LocalFormat.swift",
    "Support/LocalMetricsTracker.swift",
    "Support/LocalReadout.swift",
    "Support/LocalRunLog.swift",
    "Support/Localization.swift",
    "Support/MarkdownBlockCache.swift",
    "Support/PendingPromptQueue.swift",
    "Support/RelayEngine.swift",
    "Support/SelfCheck.swift",
    "Support/TurnActivityPlan.swift",
    "Support/VoiceText.swift",
    "Terminal/TerminalEraseScanner.swift",
    "Terminal/TerminalKeyTable.swift",
    "Terminal/TerminalKeyboardState.swift",
    "Views/LayoutMode.swift"
]

#if os(Linux)
// Files that depend on Apple-only frameworks (or on those files) stay out of
// the Linux lane. The lists are Linux-only: the macOS/iOS package keeps them.
let linuxCoreExcluded: Set<String> = [
    "Files/TextLayout.swift",
    "Networking/DemoServer.swift",
    "Networking/TailscaleStatus.swift",
    "Support/SelfCheck.swift",
    "Views/LayoutMode.swift"
]
let linuxTestExcluded: [String] = [
    "DemoServerTests.swift",
    "LayoutModeTests.swift"
]
#else
let linuxCoreExcluded: Set<String> = []
let linuxTestExcluded: [String] = []
#endif

let package = Package(
    name: "QuackCode",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "QuackCodeCore",
            path: "QuackCode",
            exclude: [
                "Assets.xcassets",
                "Info.plist",
                "PrivacyInfo.xcprivacy",
                "QuackCode.entitlements",
                "en.lproj",
                "es.lproj",
                // Views and everything that depends on SwiftUI, UIKit or the
                // iOS frameworks around them cannot be compiled for macOS:
                // they are left out of the package.
                "QuackCodeApp.swift",
                "Browser/BrowserPane.swift",
                "Chat/AgentActivityBar.swift",
                "Chat/ChatPane.swift",
                "Chat/ChatSessionModel.swift",
                "Chat/HarnessChatPane.swift",
                "Chat/HarnessChatSessionModel.swift",
                "Chat/HarnessQuestionCard.swift",
                "Chat/LocalActivitySheet.swift",
                "Chat/LocalChatPane.swift",
                "Chat/LocalChatSessionModel.swift",
                "Chat/LocalModelInfoSheet.swift",
                "Chat/SubagentBar.swift",
                "Chat/VoiceDictation.swift",
                "Files/FileDocument.swift",
                "Files/FilePane.swift",
                "Files/FilesPane.swift",
                "Files/MarkdownPreview.swift",
                "Networking/Keychain.swift",
                "Networking/LocalChatBackgroundTransport.swift",
                "Networking/SSHCommandRunner.swift",
                "Networking/SSHConnection.swift",
                "Store/AppModel.swift",
                "Store/AppModel+Git.swift",
                "Store/AppModel+Harness.swift",
                "Store/AppModel+Harnesses.swift",
                "Store/AppModel+Local.swift",
                "Support/BackgroundConnectionProbe.swift",
                "Support/BackgroundPermissionCheck.swift",
                "Support/ColorStyle.swift",
                "Support/Haptics.swift",
                "Support/Keyboard.swift",
                "Support/NetworkReachability.swift",
                "Support/OCTheme.swift",
                "Support/PermissionNotifier.swift",
                "Support/SyntaxHighlighter.swift",
                "Support/TurnLiveActivity.swift",
                "Support/TurnNotifier.swift",
                "Terminal/TerminalKeyboard.swift",
                "Terminal/TerminalPane.swift",
                "Terminal/TerminalSession.swift",
                "Views/GitCLISheet.swift",
                "Views/GitHostSheet.swift",
                "Views/HandoffSheet.swift",
                "Views/HarnessBoardSheet.swift",
                "Views/HarnessConnectionDetailSheet.swift",
                "Views/HarnessConnectionsSheet.swift",
                "Views/HelpSheet.swift",
                "Views/LocalServersSheet.swift",
                "Views/NewSSHSheet.swift",
                "Views/PairServerSheet.swift",
                "Views/QRScanner.swift",
                "Views/RelaySheet.swift",
                "Views/RootView.swift",
                "Views/ServerPane.swift",
                "Views/ServerQRSheet.swift",
                "Views/ServersSheet.swift",
                "Views/SessionsSheet.swift",
                "Views/SettingsView.swift",
                "Views/TabStripView.swift",
                "Views/TailscaleStatusRow.swift"
            ] + linuxCoreExcluded.sorted(),
            sources: coreSources.filter { !linuxCoreExcluded.contains($0) },
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "QuackCodeCoreTests",
            dependencies: ["QuackCodeCore"],
            path: "Tests/QuackCodeCoreTests",
            exclude: linuxTestExcluded,
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
