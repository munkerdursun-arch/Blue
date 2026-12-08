import SwiftData
import SwiftUI
import UIKit

@main
struct ResumoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        AppSettings.registerDefaults()
        DictationController.shared.onResult = { text in
            UIPasteboard.general.string = text
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(ModelStore.shared)
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        NotificationService.shared.setUp()
        // Notifications silencieuses de CloudKit : synchro rapide avec le Mac.
        application.registerForRemoteNotifications()
        return true
    }
}
