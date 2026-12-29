import Foundation
import Observation
import UserNotifications
import BackgroundTasks
import UIKit

/// What the app keeps on this phone: what the person said they do, the roles they saved, and whether alerts are on.
@Observable
final class Store {
    static let shared = Store()

    var watch: Watch? { didSet { persist(watch, key: Keys.watch) } }
    /// ISO code the roles must be open to; "" for any country.
    var country: String { didSet { UserDefaults.standard.set(country, forKey: Keys.country) } }
    var saved: [Role] = [] { didSet { persist(saved, key: Keys.saved) } }
    var alertOn = false { didSet { UserDefaults.standard.set(alertOn, forKey: Keys.alertOn) } }
    /// AITraining.jobs notifies this phone itself; until it can, the app looks for new roles in the background.
    var pushed = false { didSet { UserDefaults.standard.set(pushed, forKey: Keys.pushed) } }
    var lastCheck: Date? { didSet { UserDefaults.standard.set(lastCheck, forKey: Keys.lastCheck) } }

    /// What a tapped notification is about: its one role, shown over whatever is open, or for several since when they are
    /// new, shown first under "For you".
    var alertedRole: Role?
    var alertedSince: Date?
    /// What a link into the app asks for (Links.swift): words to look for, and the roles first listed since a day.
    var linkedWords: String?
    var linkedSince: String?
    /// The tab a notification or a link opens.
    var wantsTab: String?
    /// Roles opened to apply; the review question waits for the second.
    var applied: Int { didSet { UserDefaults.standard.set(applied, forKey: Keys.applied) } }
    /// Which roles those were, the last 200: a row says so, and they are not suggested again.
    private(set) var opened: [String] { didSet { UserDefaults.standard.set(opened, forKey: Keys.opened) } }

    private enum Keys {
        static let watch = "watch"
        static let country = "watch.country"
        static let saved = "saved.roles"
        static let alertOn = "alert.on"
        static let pushed = "alert.pushed"
        static let lastCheck = "alert.lastCheck"
        static let applied = "applied.count"
        static let opened = "opened.roles"
        /// Version 1.0 kept an alert by kind of work; it is read once, into the person's words (`wordsFromBefore`).
        static let oldFilter = "alert.filter"
    }

    private init() {
        let d = UserDefaults.standard
        country = d.string(forKey: Keys.country) ?? (Locale.current.region?.identifier ?? "")
        applied = d.integer(forKey: Keys.applied)
        opened = d.stringArray(forKey: Keys.opened) ?? []
        watch = load(Watch.self, key: Keys.watch)
        saved = load([Role].self, key: Keys.saved) ?? []
        alertOn = d.bool(forKey: Keys.alertOn)
        pushed = d.bool(forKey: Keys.pushed)
        lastCheck = d.object(forKey: Keys.lastCheck) as? Date
    }

    /// What an alert set in version 1.0 looked for, in words the site can read; nil when there was none.
    func wordsFromBefore() -> (said: String, country: String)? {
        guard alertOn, watch == nil, let old = load(RoleFilter.self, key: Keys.oldFilter) else { return nil }
        let kinds = old.kinds.isEmpty ? "any AI training work" : old.kinds.map(\.label).sorted().joined(separator: ", ")
        return (old.minHourly > 0 ? "\(kinds), at least $\(old.minHourly) an hour" : kinds, old.country)
    }

    func openedToApply(_ role: Role) {
        applied += 1
        opened = [role.id] + opened.filter { $0 != role.id }.prefix(199)
    }

    func hasOpened(_ role: Role) -> Bool { opened.contains(role.id) }

    /// The roles to look at after this one: the list it came from, in the site's own order, without those already opened.
    func next(after role: Role, in list: [Role]) -> [Role] {
        Array(list.filter { $0.id != role.id && $0.fits != false && !hasOpened($0) }.prefix(5))
    }

    func isSaved(_ role: Role) -> Bool { saved.contains { $0.id == role.id } }

    func toggleSaved(_ role: Role) {
        if let i = saved.firstIndex(where: { $0.id == role.id }) { saved.remove(at: i) } else { saved.insert(role, at: 0) }
    }

    private func persist<T: Encodable>(_ value: T?, key: String) {
        guard let value else { return UserDefaults.standard.removeObject(forKey: key) }
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }

    private func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
