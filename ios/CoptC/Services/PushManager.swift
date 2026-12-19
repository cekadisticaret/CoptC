import SwiftUI
import UIKit
import UserNotifications

/// iPhone bildirimleri: izin, APNs cihaz kaydı ve sunucuya token gönderimi.
@MainActor
final class PushManager: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = PushManager()

    @Published var status: UNAuthorizationStatus = .notDetermined
    @Published var registered = false
    @Published var lastError: String?

    @Published var trendOn: Bool = UserDefaults.standard.object(forKey: "push.trend") as? Bool ?? true {
        didSet { UserDefaults.standard.set(trendOn, forKey: "push.trend") }
    }
    @Published var upOn: Bool = UserDefaults.standard.object(forKey: "push.up") as? Bool ?? true {
        didSet { UserDefaults.standard.set(upOn, forKey: "push.up") }
    }
    @Published var cryptoOn: Bool = UserDefaults.standard.object(forKey: "push.crypto") as? Bool ?? true {
        didSet { UserDefaults.standard.set(cryptoOn, forKey: "push.crypto") }
    }
    @Published var agentOn: Bool = UserDefaults.standard.object(forKey: "push.agent") as? Bool ?? true {
        didSet { UserDefaults.standard.set(agentOn, forKey: "push.agent") }
    }
    @Published var spotOn: Bool = UserDefaults.standard.object(forKey: "push.spot") as? Bool ?? true {
        didSet { UserDefaults.standard.set(spotOn, forKey: "push.spot") }
    }
    private var token: String {
        get { UserDefaults.standard.string(forKey: "push.token") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "push.token") }
    }

    func start() {
        UNUserNotificationCenter.current().delegate = self
        Task { await requestAndRegister() }
    }

    func requestAndRegister() async {
        let center = UNUserNotificationCenter.current()
        var settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            settings = await center.notificationSettings()
        }
        status = settings.authorizationStatus
        if status == .authorized || status == .provisional {
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    func didRegister(_ deviceToken: Data) {
        token = deviceToken.map { String(format: "%02x", $0) }.joined()
        Task { await upload() }
    }

    func didFail(_ error: Error) {
        lastError = error.localizedDescription
    }

    /// Token ve tercihleri sunucuya yolla (tercih değişince de çağrılır).
    func upload() async {
        guard !token.isEmpty else { return }
        #if DEBUG
        let env = "sandbox"
        #else
        let env = "production"
        #endif
        guard let url = URL(string: APIClient.cemapiBaseURL + "/api/mobile/push/register") else { return }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["token": token, "env": env, "prefs": ["trend": trendOn, "up": upOn, "crypto": cryptoOn, "agent": agentOn, "spot": spotOn]]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            registered = (resp as? HTTPURLResponse)?.statusCode == 200
            lastError = registered ? nil : "Sunucu kaydı başarısız"
        } catch {
            lastError = error.localizedDescription
        }
    }

    // Uygulama açıkken de banner göster.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let side = info["side"] as? String
        let tab = info["tab"] as? String
        Task { @MainActor in
            if tab == "crypto-agent" {
                NotificationCenter.default.post(name: .coptcOpenAgent, object: side)
            } else if tab == "crypto" {
                NotificationCenter.default.post(name: .coptcOpenCrypto, object: nil)
            } else {
                NotificationCenter.default.post(name: .coptcOpenBist, object: side)
            }
        }
        completionHandler()
    }
}

extension Notification.Name {
    static let coptcOpenBist = Notification.Name("coptcOpenBist")
    static let coptcOpenCrypto = Notification.Name("coptcOpenCrypto")
    static let coptcOpenAgent = Notification.Name("coptcOpenAgent")
}

final class CoptCAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Task { @MainActor in PushManager.shared.start() }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in PushManager.shared.didRegister(deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Task { @MainActor in PushManager.shared.didFail(error) }
    }
}
