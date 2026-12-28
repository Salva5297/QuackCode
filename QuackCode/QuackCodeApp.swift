// AppIntents is imported so Xcode's App Intents metadata extractor finds the
// framework dependency; without it every clean build logs a spurious
// "Metadata extraction skipped, no AppIntents.framework dependency found"
// warning even though the app defines no App Intents.
import AppIntents
import SwiftUI
import UIKit

/// Background `URLSession` events reach the app through the delegate, also
/// when iOS wakes it just to hand over a finished local-chat answer.
final class QuackCodeAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        LocalChatBackgroundTransport.shared.handleLaunchEvents(
            identifier: identifier,
            completionHandler: completionHandler
        )
    }
}

@main
struct QuackCodeApp: App {
    @UIApplicationDelegateAdaptor(QuackCodeAppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    init() {
        // The notification delegate has to be set and the background refresh
        // registered before the launch finishes; both are idempotent.
        PermissionNotifier.shared.configure(serverName: nil)
        BackgroundPermissionCheck.register()
        BackgroundPermissionCheck.schedule()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .task {
                    await model.bootstrap()
                }
        }
    }
}
