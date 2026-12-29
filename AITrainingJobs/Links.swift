import Foundation

/// A place inside the app, opened by the App Store's own pages and events (29 Dec 2026; store-apps/listing/apple.py):
///
///   aitrainingjobs://for-you?say=Doctor%20or%20nurse   the roles that fit those words, for a person who has not yet said
///                                                      what they do; someone who has keeps their own words
///   aitrainingjobs://new?since=2027-01-01              every open role first listed since that day (UTC)
///
/// Anything else only opens the app.
enum Links {
    @MainActor
    static func open(_ url: URL) {
        let asked = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String { asked.first { $0.name == name }?.value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        let store = Store.shared
        switch url.host() {
        case "for-you":
            store.wantsTab = "you"
            let words = value("say")
            if store.watch == nil, (2...300).contains(words.count) { store.linkedWords = words }
        case "new":
            guard RoleFilter.date(value("since")) != nil else { return }
            store.linkedSince = value("since")
            store.wantsTab = "board"
        default:
            return
        }
    }
}
