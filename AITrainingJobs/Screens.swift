import SwiftUI

struct RoleDetailView: View {
    let role: Role
    /// Opened from a notification: the visit it brings is counted as the notification's.
    var fromAlert = false
    /// The country its list was made for: the role is open to people there, whatever office its posting names.
    var openTo: String? = nil
    /// The list it was opened from: what else in it fits is shown below, so one role is not where a visit ends.
    var from: [Role] = []
    @Environment(Store.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var next: [Role] = []

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(role.title).font(.title2.bold())
                    Text(role.platform).font(.headline).foregroundStyle(.secondary)
                    Text(role.payHeadline ?? "Pay not listed")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(role.payHeadline == nil ? Color.secondary : Brand.green)
                        .padding(.top, 4)
                    if let note = role.payNote {
                        Text(note.prefix(1).uppercased() + note.dropFirst())
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            }
            Section {
                if let kind = role.kind { LabeledContent("Kind of work", value: kind) }
                if let openTo, !openTo.isEmpty {
                    if let place = role.shortPlace { LabeledContent("Where", value: place) }
                    LabeledContent("Open to people in", value: countryLabel(openTo))
                } else if let location = role.location {
                    LabeledContent("Where", value: location)
                }
                if let seen = role.firstSeen {
                    LabeledContent("Listed", value: seen.formatted(date: .abbreviated, time: .omitted))
                } else if let listed = role.listed {
                    LabeledContent("Listed", value: listed)
                }
            }
            Section {
                Text("The pay is what the platform advertises for the role. You apply on the role's page; AITraining.jobs never charges you to apply.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
            if !next.isEmpty {
                Section("More roles to look at") {
                    ForEach(next) { other in
                        NavigationLink(value: other) { RoleRow(role: other) }
                    }
                }
            }
        }
        // Taken once: a role opened to apply stays where it was while its page is up.
        .onAppear { if next.isEmpty { next = store.next(after: role, in: from) } }
        .safeAreaInset(edge: .bottom) {
            // The phone's own browser, never a web view in the app: the site's visit counts and ads load there, so what
            // the app itself sends stays the search and the alert (PrivacyInfo.xcprivacy).
            Button {
                guard let url = role.pageURL(fromAlert: fromAlert) else { return }
                store.openedToApply(role)
                openURL(url)
            } label: {
                Label("Read the role and apply", systemImage: "arrow.up.forward.app")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.bar)
            .accessibilityIdentifier("apply")
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let url = role.pageURL() {
                    ShareLink(item: url, subject: Text(role.title), message: Text("\(role.title) · \(role.platform) · \(role.pay ?? "")"))
                }
                Button { store.toggleSaved(role) } label: {
                    Label(store.isSaved(role) ? "Saved" : "Save", systemImage: store.isSaved(role) ? "bookmark.fill" : "bookmark")
                }
            }
        }
    }
}

struct SavedView: View {
    @Environment(Store.self) private var store

    var body: some View {
        NavigationStack {
            List {
                if store.saved.isEmpty {
                    ContentUnavailableView("No saved roles", systemImage: "bookmark",
                                           description: Text("Tap the bookmark on a role to keep it here."))
                }
                ForEach(store.saved) { role in
                    NavigationLink(value: role) { RoleRow(role: role) }
                }
                .onDelete { store.saved.remove(atOffsets: $0) }
            }
            .listStyle(.plain)
            .navigationTitle("Saved")
            .navigationDestination(for: Role.self) { RoleDetailView(role: $0, from: store.saved) }
            .toolbar { if !store.saved.isEmpty { EditButton() } }
        }
    }
}

struct AlertsView: View {
    @Environment(Store.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var denied = false
    @State private var working = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Tell me about new roles", isOn: Binding(
                        get: { store.alertOn },
                        set: { on in
                            working = true
                            Task {
                                if on { denied = !(await Alerts.turnOn()) } else { await Alerts.turnOff() }
                                working = false
                            }
                        }
                    ))
                    .disabled(working || store.watch == nil)
                    if denied {
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                        }
                    }
                } footer: {
                    Text(words)
                }

                Section("Roles that fit") {
                    if let watch = store.watch {
                        LabeledContent("What you do", value: watch.said)
                        LabeledContent("Open to people in", value: countryLabel(store.country))
                    }
                    Button(store.watch == nil ? "Say what you do" : "Change") { store.wantsTab = "you" }
                }
            }
            .navigationTitle("Alerts")
        }
    }

    private var words: String {
        if store.watch == nil { return "Say what you do first, so the alerts are about roles that fit." }
        if denied { return "Notifications are off for this app. Turn them on in Settings." }
        if store.alertOn, !store.pushed { return "The app looks for new roles that fit every few hours and tells you when some open." }
        return "When a new role that fits opens, this phone tells you within the hour, between 8 in the morning and 9 in the evening. If you leave an alert unopened, the next one waits a day."
    }
}

struct AboutView: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Paid work training AI, in one place").font(.headline)
                        Text("AI Training Jobs lists the open roles for AI trainers, RLHF evaluators, data annotators and domain experts (coders, nurses, lawyers, mathematicians, translators) from about 60 platforms, read from the platforms' own job feeds every day, with the hourly pay each role advertises.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }
                Section {
                    Link(destination: JobsAPI.review) { Label("Rate this app", systemImage: "star") }
                    Link(destination: JobsAPI.site) { Label("aitraining.jobs", systemImage: "safari") }
                    Link(destination: JobsAPI.privacy) { Label("Privacy", systemImage: "hand.raised") }
                    Link(destination: URL(string: "mailto:hello@aitraining.jobs")!) { Label("hello@aitraining.jobs", systemImage: "envelope") }
                } footer: {
                    Text("No account and no tracking. What you say you do goes to our server to find roles. With alerts on, we keep it with this phone's notification address, your country and time zone, and delete them when you turn alerts off or Apple tells us the app was removed. Your saved roles stay on this phone.\n\nVersion \(version) · AITraining.jobs by O-mega Enterprise, Inc.")
                }
            }
            .navigationTitle("About")
        }
    }
}
