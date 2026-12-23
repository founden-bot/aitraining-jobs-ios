import os
import SwiftUI
import UserNotifications
import BackgroundTasks

/// This phone's address at Apple's push service.
enum Phone {
    /// Which of Apple's two services knows the address: a build run from Xcode or in the simulator is on the test one.
    static var environment: String {
        #if DEBUG
        return "sandbox"
        #else
        return "production"
        #endif
    }

    static var token: String? {
        get { UserDefaults.standard.string(forKey: "push.token") }
        set { UserDefaults.standard.set(newValue, forKey: "push.token") }
    }
}

/// New roles on this phone. Apple gives the app an address, the app gives it to AITraining.jobs with what the person does,
/// and the site notifies the phone when a role that fits opens. Until the site can, iOS wakes the app now and then and the
/// app looks itself.
enum Alerts {
    static let taskID = "jobs.aitraining.app.refresh"

    /// Asks iOS, then registers. False when the person (or their settings) said no.
    @MainActor
    static func turnOn() async -> Bool {
        let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
        let store = Store.shared
        store.alertOn = allowed
        guard allowed else { return false }
        store.lastCheck = Date()
        UIApplication.shared.registerForRemoteNotifications()
        await sync()
        return true
    }

    @MainActor
    static func turnOff() async {
        let store = Store.shared
        store.alertOn = false
        store.pushed = false
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskID)
        if let token = Phone.token { try? await JobsAPI.forget(token: token) }
    }

    /// Each time the app opens, and whenever what it looks for changes: the site learns that the phone is still there and
    /// that its last alert was seen.
    @MainActor
    static func sync() async {
        let store = Store.shared
        guard store.alertOn, let watch = store.watch else { return }
        if let token = Phone.token {
            store.pushed = (try? await JobsAPI.watch(watch, country: store.country, token: token)) ?? store.pushed
        }
        if !store.pushed { scheduleNext() }
    }

    static func scheduleNext() {
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// The app's own look, only while the site cannot notify this phone.
    static func check() async {
        let store = Store.shared
        guard store.alertOn, !store.pushed, let watch = store.watch else { return }
        let since = store.lastCheck ?? Date(timeIntervalSinceNow: -24 * 60 * 60)
        guard let fresh = try? await JobsAPI.newRoles(for: watch, country: store.country, since: since) else { return }
        await MainActor.run { store.lastCheck = Date() }
        if let first = fresh.first {
            let content = UNMutableNotificationContent()
            content.title = fresh.count == 1 ? "New role for you\(first.payHeadline.map { ": \($0)" } ?? "")" : "\(fresh.count) new roles fit what you do"
            content.body = "\(first.title) at \(first.platform)"
            content.sound = .default
            if let role = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(first)) {
                content.userInfo = ["role": role, "roles": fresh.count, "since": since.formatted(.iso8601)]
            }
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "phone-roles", content: content, trigger: nil))
        }
        scheduleNext()
    }
}

/// What only UIKit is told: the phone's push address, and a tap on a notification.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // Apple may change the address at any launch, so it is asked for at each one.
        if Store.shared.alertOn { application.registerForRemoteNotifications() }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        Phone.token = token.map { String(format: "%02x", $0) }.joined()
        Task { await Alerts.sync() }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Logger(subsystem: "jobs.aitraining.app", category: "push").error("no push address: \(error.localizedDescription, privacy: .public)")
        Alerts.scheduleNext()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let role = AlertedRole.read(info)
        let since = (info["since"] as? String).flatMap(Role.moment)
        await MainActor.run {
            Store.shared.wantsForYou = true
            Store.shared.alertedRole = role
            if role == nil { Store.shared.alertedSince = since }
        }
    }
}

/// The one role a notification is about, from what it carries; nil when it is about several (they open
/// first under "For you" instead).
enum AlertedRole {
    static func read(_ info: [AnyHashable: Any]) -> Role? {
        guard (info["roles"] as? Int ?? 1) == 1, var role = info["role"] as? [String: Any] else { return nil }
        if role["url"] == nil, let path = info["url"] as? String, path.hasPrefix("/") {
            role["url"] = JobsAPI.site.absoluteString + path
        }
        guard let data = try? JSONSerialization.data(withJSONObject: role) else { return nil }
        return try? JSONDecoder().decode(Role.self, from: data)
    }
}
