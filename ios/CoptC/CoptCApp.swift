import SwiftUI

@main
struct CoptCApp: App {
    @UIApplicationDelegateAdaptor(CoptCAppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()
    @StateObject private var push = PushManager.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .environmentObject(push)
                .preferredColorScheme(.dark)
        }
    }
}
