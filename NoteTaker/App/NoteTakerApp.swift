import SwiftUI
import UIKit

@main
struct NoteTakerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            FolioMainContainerView()
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active {
                CloudSyncManager.shared.appDidBecomeActive()
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // iCloud sync learns about changes from other devices through silent pushes.
        if CloudSyncManager.shared.isICloudConfigured {
            application.registerForRemoteNotifications()
        }
        CloudSyncManager.shared.start()
        return true
    }
}
