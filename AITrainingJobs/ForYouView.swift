import SwiftUI

/// The roles that fit what the person said they do, the closest of the others after them, loaded page by page.
@Observable
@MainActor
final class ForYouModel {
    var roles: [Role] = []
    /// The roles the last tapped alert was about, listed first until the person changes what they said.
    var alerted: [Role] = []
    var matches = 0
    var total = 0
    var loading = false
    var error: String?
    private var generation = 0

    var fitting: [Role] {
        let above = Set(alerted.map(\.id))
        return roles.filter { $0.fits != false && !above.contains($0.id) }
    }
    var others: [Role] { roles.filter { $0.fits == false } }
    var canLoadMore: Bool { roles.count < total }

    /// Reads the person's words and keeps the reading. True when it worked.
    func say(_ said: String, country: String?) async -> Bool {
        generation += 1
        let mine = generation
        loading = true
        error = nil
        defer { if mine == generation { loading = false } }
        do {
            let page = try await JobsAPI.read(said: said, country: country)
            guard mine == generation, let watch = page.watch else { return false }
            alerted = []
            show(page)
            let store = Store.shared
            store.watch = watch
            store.country = page.country ?? ""
            Task { await Alerts.sync() }
            return true
        } catch {
            if mine == generation, (error as? URLError)?.code != .cancelled { self.error = error.localizedDescription }
            return false
        }
    }

    func reload() async {
        guard let watch = Store.shared.watch else { return }
        generation += 1
        let mine = generation
        loading = true
        error = nil
        do {
            let page = try await JobsAPI.roles(for: watch, country: Store.shared.country)
            if mine == generation { show(page) }
        } catch {
            if mine == generation, (error as? URLError)?.code != .cancelled { self.error = error.localizedDescription }
        }
        if mine == generation { loading = false }
    }

    func showAlerted(since: Date) async {
        // Beside the list's own first read (a tap may start the app), and only while the person looks for the same thing.
        guard let watch = Store.shared.watch,
              let new = try? await JobsAPI.newRoles(for: watch, country: Store.shared.country, since: since),
              watch == Store.shared.watch else { return }
        alerted = new
    }

    func loadMore() async {
        guard !loading, canLoadMore, let watch = Store.shared.watch else { return }
        let mine = generation
        loading = true
        defer { if mine == generation { loading = false } }
        guard let page = try? await JobsAPI.roles(for: watch, country: Store.shared.country, offset: roles.count), mine == generation else { return }
        let known = Set(roles.map(\.id))
        let more = page.roles.filter { !known.contains($0.id) }
        roles += more
        // A page with nothing new ends the list, whatever the count said when it began.
        total = more.isEmpty ? roles.count : page.total
    }

    private func show(_ page: RolesPage) {
        roles = page.roles
        matches = page.matches
        total = page.total
    }
}

struct ForYouView: View {
    @Environment(Store.self) private var store
    @State private var model = ForYouModel()
    @State private var changing = false
    @State private var path: [Role] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if store.watch == nil { SayView(model: model) } else { list }
            }
            .navigationDestination(for: Role.self) { RoleDetailView(role: $0, openTo: store.country, from: model.alerted + model.fitting) }
        }
        .task {
            // An alert set in version 1.0 becomes the same wish in words, so it is notified like any other.
            if let before = store.wordsFromBefore() { _ = await model.say(before.said, country: before.country.isEmpty ? "ALL" : before.country) }
        }
        .task(id: store.alertedSince) {
            guard let since = store.alertedSince else { return }
            path = []
            await model.showAlerted(since: since)
            if !Task.isCancelled { store.alertedSince = nil }
        }
        .task(id: store.linkedWords) {
            guard let words = store.linkedWords else { return }
            path = []
            _ = await model.say(words, country: store.country.isEmpty ? "ALL" : store.country)
            // iOS may take the screen down and put it back as the app starts: the words then wait for its next try.
            if !Task.isCancelled { store.linkedWords = nil }
        }
    }

    private var list: some View {
        ScrollViewReader { page in
            rows.onChange(of: model.alerted) { _, new in
                if !new.isEmpty { withAnimation { page.scrollTo("top", anchor: .top) } }
            }
        }
        .navigationTitle("For you")
        .refreshable { await model.reload() }
        .task(id: store.watch) { if model.roles.isEmpty { await model.reload() } }
        .sheet(isPresented: $changing) {
            NavigationStack {
                SayView(model: model, done: { changing = false })
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { changing = false } } }
            }
        }
    }

    private var rows: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(store.watch?.said ?? "").font(.title3.weight(.semibold)).lineLimit(3)
                    if model.matches > 0 {
                        Text("\(model.matches.formatted()) open \(model.matches == 1 ? "role fits" : "roles fit"), \(countryLabel(store.country))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Button("Change") { changing = true }
                        .font(.subheadline)
                        .accessibilityIdentifier("change")
                }
                .padding(.vertical, 4)
                .listRowSeparator(.hidden)
                .id("top")
            }
            if !store.alertOn { AlertOffer().listRowSeparator(.hidden) }

            if let error = model.error, model.roles.isEmpty {
                ContentUnavailableView("Could not load roles", systemImage: "wifi.exclamationmark", description: Text(error))
            }
            if model.alerted.isEmpty {
                ForEach(model.fitting) { row($0) }
            } else {
                Section("\(model.alerted.count) new \(model.alerted.count == 1 ? "role fits" : "roles fit")") { ForEach(model.alerted) { row($0) } }
                if !model.fitting.isEmpty { Section("Other roles that fit") { ForEach(model.fitting) { row($0) } } }
            }
            if !model.roles.isEmpty && model.fitting.isEmpty && model.alerted.isEmpty {
                Text("No open role fits right now. New ones are listed every day.")
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }
            if !model.others.isEmpty {
                Section("Other open roles") { ForEach(model.others) { row($0) } }
            }
            if model.loading {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowSeparator(.hidden)
            } else if !model.roles.isEmpty {
                PartnerNote().listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
    }

    private func row(_ role: Role) -> some View {
        NavigationLink(value: role) { RoleRow(role: role) }
            .task { if role.id == model.roles.last?.id { await model.loadMore() } }
    }
}

/// The one question of the app: what do you do?
struct SayView: View {
    @Environment(Store.self) private var store
    var model: ForYouModel
    var done: (() -> Void)?
    @State private var said = ""
    @State private var country = ""
    @FocusState private var typing: Bool

    private let examples = ["ICU nurse, 8 years", "Python developer", "I speak Spanish and English", "Tax lawyer", "PhD in chemistry", "No degree, good written English"]

    private var words: String { said.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("What do you do?").font(.largeTitle.bold())
                    Text("Your job, your degree, the languages you speak. AI companies pay people who know something to teach and check their models.")
                        .foregroundStyle(.secondary)
                }
                TextField("Type it here, in any language", text: $said, axis: .vertical)
                    .lineLimit(2...5)
                    .focused($typing)
                    .submitLabel(.search)
                    .padding(14)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                    .contentShape(RoundedRectangle(cornerRadius: 14))
                    .onTapGesture { typing = true }
                    .accessibilityIdentifier("said")
                    .onChange(of: said) { _, text in
                        // Return sends it: what a person does is one thought, not paragraphs.
                        if text.hasSuffix("\n") { said = text.trimmingCharacters(in: .newlines); show() }
                        if text.count > 300 { said = String(text.prefix(300)) }
                    }
                if words.isEmpty {
                    FlowChips(words: examples) { said = $0; show() }
                }
                HStack {
                    Text("Roles open to people in")
                    Spacer()
                    Picker("Roles open to people in", selection: $country) {
                        ForEach(filterCountries, id: \.code) { Text($0.name).tag($0.code) }
                    }
                    .labelsHidden()
                }
                .font(.subheadline)
                if let error = model.error { Text(error).font(.subheadline).foregroundStyle(.red) }
                Button(action: show) {
                    Group {
                        if model.loading { ProgressView().tint(.white) } else { Text("Show my roles").font(.headline) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(words.count < 2 || model.loading)
                .accessibilityIdentifier("show")
                Text("No account needed.").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            said = store.watch?.said ?? store.linkedWords ?? ""
            country = store.country
        }
        .onChange(of: store.linkedWords) { _, words in if let words, done == nil { said = words } }
    }

    private func show() {
        guard words.count >= 2, !model.loading else { return }
        typing = false
        Task { if await model.say(words, country: country.isEmpty ? "ALL" : country) { done?() } }
    }
}

/// Chips that wrap onto as many lines as they need.
struct FlowChips: View {
    let words: [String]
    let pick: (String) -> Void

    var body: some View {
        Wrap(spacing: 8) {
            ForEach(words, id: \.self) { word in
                Button { pick(word) } label: {
                    Text(word)
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.secondary.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private struct Wrap: Layout {
        var spacing: CGFloat

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let width = proposal.width ?? 320
            return CGSize(width: width, height: places(subviews, width: width).height)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for (view, point) in zip(subviews, places(subviews, width: bounds.width).points) {
                view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .init(width: bounds.width, height: nil))
            }
        }

        private func places(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], height: CGFloat) {
            var points: [CGPoint] = []
            var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
            for view in subviews {
                let size = view.sizeThatFits(.init(width: width, height: nil))
                if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
                points.append(CGPoint(x: x, y: y))
                x += size.width + spacing
                line = max(line, size.height)
            }
            return (points, y + line)
        }
    }
}

/// Offered beside the roles that fit until alerts are on: the moment the person sees what the alert would bring.
struct AlertOffer: View {
    @Environment(\.openURL) private var openURL
    @State private var refused = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Hear about the next one", systemImage: "bell.badge").font(.headline)
            Text(refused ? "Notifications are off for this app. Turn them on in Settings." : "This phone tells you when a new role that fits opens.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button(refused ? "Open Settings" : "Turn on alerts") {
                if refused, let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) } else {
                    Task { refused = !(await Alerts.turnOn()) }
                }
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("turn-on")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
    }
}

/// Said once, under the list.
struct PartnerNote: View {
    var body: some View {
        Text("Some of the links are from our partners. We might earn a commission if you click one.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.vertical, 8)
    }
}
