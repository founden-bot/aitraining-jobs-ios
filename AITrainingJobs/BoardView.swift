import SwiftUI

/// Every open role, narrowed by search and filters, loaded page by page.
@Observable
final class BoardModel {
    /// Starts with the roles open to people where the person is, as the site's own board does; any other country is a pick.
    var filter = RoleFilter(country: Store.shared.country)
    var roles: [Role] = []
    var total = 0
    var loading = false
    var error: String?
    private var generation = 0

    var canLoadMore: Bool { roles.count < total }

    @MainActor
    func reload() async {
        generation += 1
        let mine = generation
        loading = true
        error = nil
        do {
            let page = try await JobsAPI.board(filter)
            guard mine == generation else { return }
            roles = page.roles
            total = page.total
        } catch {
            guard mine == generation else { return }
            if (error as? URLError)?.code != .cancelled { self.error = error.localizedDescription }
        }
        if mine == generation { loading = false }
    }

    @MainActor
    func loadMore() async {
        guard !loading, canLoadMore else { return }
        let mine = generation
        loading = true
        defer { if mine == generation { loading = false } }
        guard let page = try? await JobsAPI.board(filter, offset: roles.count) else { return }
        guard mine == generation else { return }
        let known = Set(roles.map(\.id))
        let more = page.roles.filter { !known.contains($0.id) }
        roles += more
        // A page with nothing new ends the list, whatever the count said when it began.
        total = more.isEmpty ? roles.count : page.total
    }
}

struct BoardView: View {
    @State private var model = BoardModel()
    @State private var showFilters = false
    @Environment(Store.self) private var store
    @State private var searchText = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    KindChips(selected: $model.filter.kinds)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                        .listRowBackground(Color.clear)
                    if let since = model.filter.since {
                        HStack {
                            Label("First listed since \(RoleFilter.said(since))", systemImage: "calendar").font(.subheadline.weight(.semibold))
                            Spacer()
                            Button("Show all") { model.filter.since = nil }.font(.subheadline)
                        }
                        .listRowSeparator(.hidden)
                        .accessibilityIdentifier("since")
                    }
                } footer: {
                    if model.total > 0 {
                        Text("\(model.total.formatted()) open \(model.total == 1 ? "role" : "roles"), \(countryLabel(model.filter.country))")
                    }
                }

                if let error = model.error, model.roles.isEmpty {
                    ContentUnavailableView("Could not load roles", systemImage: "wifi.exclamationmark", description: Text(error))
                } else if !model.loading && model.roles.isEmpty {
                    if let since = model.filter.since, let day = RoleFilter.date(since), day > Date() {
                        // The link of an App Store event can be opened before its first day.
                        ContentUnavailableView("Starts \(RoleFilter.said(since))", systemImage: "calendar", description: Text("Roles first listed from \(RoleFilter.said(since)) on gather here as they open. Until then, Show all lists every open role."))
                    } else {
                        ContentUnavailableView("No roles match", systemImage: "magnifyingglass", description: Text("Try fewer filters or another search."))
                    }
                }

                ForEach(model.roles) { role in
                    NavigationLink(value: role) { RoleRow(role: role) }
                        .task { if role.id == model.roles.last?.id { await model.loadMore() } }
                }

                if model.loading {
                    HStack { Spacer(); ProgressView(); Spacer() }.listRowSeparator(.hidden)
                } else if !model.roles.isEmpty {
                    PartnerNote().listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .navigationTitle("All jobs")
            .navigationDestination(for: Role.self) { RoleDetailView(role: $0, openTo: model.filter.country, from: model.roles) }
            .searchable(text: $searchText, prompt: "Physician, Python, Spanish…")
            .onSubmit(of: .search) { model.filter.query = searchText }
            .onChange(of: searchText) { _, text in if text.isEmpty { model.filter.query = "" } }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Sort", selection: $model.filter.sort) {
                            ForEach(SortOrder.allCases) { Text($0.label).tag($0) }
                        }
                    } label: { Label(model.filter.sort.label, systemImage: "arrow.up.arrow.down") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showFilters = true } label: {
                        Label("Filters", systemImage: model.filter.isNarrowed ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                }
            }
            .sheet(isPresented: $showFilters) { FilterSheet(filter: $model.filter) }
            .refreshable { await model.reload() }
            .task(id: model.filter) { await model.reload() }
            .onChange(of: store.country) { _, now in model.filter.country = now }
            .onChange(of: store.linkedSince, initial: true) { _, day in
                guard let day else { return }
                searchText = ""
                model.filter = RoleFilter(country: store.country, since: day)
                store.linkedSince = nil
            }
        }
    }
}

/// The kinds of work as one row of chips: tap to show only that kind.
struct KindChips: View {
    @Binding var selected: Set<WorkKind>

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(WorkKind.allCases) { kind in
                    let on = selected.contains(kind)
                    Button {
                        if on { selected.remove(kind) } else { selected.insert(kind) }
                    } label: {
                        Label(kind.label, systemImage: kind.symbol)
                            .font(.subheadline)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(on ? Brand.green : Color.secondary.opacity(0.12), in: Capsule())
                            .foregroundStyle(on ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

struct RoleRow: View {
    let role: Role
    @Environment(Store.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(role.title).font(.headline).lineLimit(2)
                if store.hasOpened(role) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("You opened this role")
                } else if role.isNew {
                    Text("New")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Brand.green.opacity(0.15), in: Capsule())
                        .foregroundStyle(Brand.green)
                }
            }
            HStack(spacing: 6) {
                Text(role.platform)
                if let kind = role.kind { Text("·"); Text(kind) }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            HStack {
                Text(role.payHeadline ?? "Pay not listed")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(role.payHeadline == nil ? Color.secondary : Brand.green)
                Spacer()
                if let place = role.shortPlace {
                    Text(place).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// Kinds, minimum pay and country, for the whole board.
struct FilterSheet: View {
    @Binding var filter: RoleFilter
    @Environment(\.dismiss) private var dismiss

    private let payFloors = [0, 15, 25, 40, 60, 80, 100, 150]

    private var days: [(day: String?, name: String)] {
        let usual: [(day: String?, name: String)] = [(nil, "Any time"), (RoleFilter.daysAgo(1), "Since yesterday"), (RoleFilter.daysAgo(7), "In the last 7 days"), (RoleFilter.daysAgo(30), "In the last 30 days")]
        guard let since = filter.since, !usual.contains(where: { $0.day == since }) else { return usual }
        return usual + [(since, "Since \(RoleFilter.said(since))")]
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Kinds of work") {
                    ForEach(WorkKind.allCases) { kind in
                        Toggle(isOn: Binding(
                            get: { filter.kinds.contains(kind) },
                            set: { on in if on { filter.kinds.insert(kind) } else { filter.kinds.remove(kind) } }
                        )) { Label(kind.label, systemImage: kind.symbol) }
                    }
                }
                Section("Pay") {
                    Picker("At least", selection: $filter.minHourly) {
                        ForEach(payFloors, id: \.self) { Text($0 == 0 ? "Any pay" : "$\($0)/hr").tag($0) }
                    }
                }
                Section("New") {
                    Picker("First listed", selection: $filter.since) {
                        ForEach(days, id: \.name) { Text($0.name).tag($0.day) }
                    }
                }
                Section {
                    Picker("Open to people in", selection: $filter.country) {
                        ForEach(filterCountries, id: \.code) { Text($0.name).tag($0.code) }
                    }
                } footer: {
                    Text("Roles open where you can work from, as each platform lists them.")
                }
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") {
                        filter.kinds = []
                        filter.minHourly = 0
                        filter.country = ""
                        filter.since = nil
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
