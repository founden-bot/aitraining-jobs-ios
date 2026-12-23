import StoreKit
import SwiftUI
import UserNotifications

@main
struct AITrainingJobsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(Store.shared)
        }
        .onChange(of: phase) { _, now in
            if now == .active {
                UNUserNotificationCenter.current().setBadgeCount(0)
                Task { await Alerts.sync() }
            }
            if now == .background, Store.shared.alertOn, !Store.shared.pushed { Alerts.scheduleNext() }
        }
        .backgroundTask(.appRefresh(Alerts.taskID)) { await Alerts.check() }
    }
}

struct RootView: View {
    @Environment(Store.self) private var store
    @Environment(\.requestReview) private var requestReview
    @Environment(\.scenePhase) private var phase
    @State private var tab = "you"

    var body: some View {
        @Bindable var store = store
        TabView(selection: $tab) {
            ForYouView()
                .tabItem { Label("For you", systemImage: "person.crop.circle.badge.checkmark") }
                .tag("you")
            BoardView()
                .tabItem { Label("All jobs", systemImage: "briefcase") }
                .tag("board")
            SavedView()
                .tabItem { Label("Saved", systemImage: "bookmark") }
                .badge(store.saved.count)
                .tag("saved")
            AlertsView()
                .tabItem { Label("Alerts", systemImage: "bell") }
                .tag("alerts")
            AboutView()
                .tabItem { Label("About", systemImage: "info.circle") }
                .tag("about")
        }
        .tint(Brand.green)
        .sheet(item: $store.alertedRole) { role in
            NavigationStack {
                RoleDetailView(role: role, fromAlert: true, openTo: store.country)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { store.alertedRole = nil } } }
            }
            .tint(Brand.green)
        }
        .onChange(of: store.wantsForYou, initial: true) { _, wants in
            if wants { tab = "you"; store.wantsForYou = false }
        }
        // Asked once a version (iOS decides whether to show it), of someone back in the app after opening a second role to
        // apply: the app has been of use by then.
        .onChange(of: phase) { _, now in
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            if now == .active, store.applied >= 2, UserDefaults.standard.string(forKey: "review.asked") != version {
                UserDefaults.standard.set(version, forKey: "review.asked")
                requestReview()
            }
        }
    }
}

/// The brand green (AccentColor in the asset catalog, lighter in dark mode), set as the app's tint.
enum Brand {
    static let green = Color("AccentColor")
}
