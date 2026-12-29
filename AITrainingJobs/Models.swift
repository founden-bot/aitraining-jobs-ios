import Foundation

/// One open role, as AITraining.jobs gives it to the app.
struct Role: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let platform: String
    let platformSlug: String?
    let kind: String?
    let kindSlug: String?
    let pay: String?
    let location: String?
    let remote: Bool?
    let listed: String?
    let firstSeenAt: String?
    let url: String
    /// Whether it fits what the person said they do; nil outside that list.
    var fits: Bool? = nil

    enum CodingKeys: String, CodingKey {
        case id, title, platform, kind, pay, location, remote, listed, url, fits
        case platformSlug = "platform_slug"
        case kindSlug = "kind_slug"
        case firstSeenAt = "first_seen_at"
    }

    /// Where a row says it is, as the site's own rows do: a remote role is "Remote", the rest name their place.
    var shortPlace: String? { remote == true ? "Remote" : location }

    /// The pay in one amount. A role that states none carries its platform's own ("$35-250/hr (typical on ...)"), which
    /// is said to be typical; words with no amount in them are no pay.
    var payHeadline: String? {
        guard let pay else { return nil }
        let words = pay.range(of: " (").map { String(pay[..<$0.lowerBound]) } ?? pay
        let amount = words.components(separatedBy: ";")[0]
        guard amount.contains(where: \.isNumber) else { return nil }
        return payNote?.hasPrefix("typical") == true ? "\(amount) typical" : amount
    }

    /// The note in brackets after the pay, when there is one.
    var payNote: String? {
        guard let pay, let open = pay.range(of: " ("), pay.hasSuffix(")") else { return nil }
        return String(pay[open.upperBound..<pay.index(before: pay.endIndex)])
    }

    /// When AITraining.jobs first saw the role, parsed from the API's ISO timestamp.
    var firstSeen: Date? { firstSeenAt.flatMap(Role.moment) }

    static func moment(_ iso: String) -> Date? { isoFractional.date(from: iso) ?? self.iso.date(from: iso) }

    /// First listed in the last day.
    var isNew: Bool { (firstSeen ?? .distantPast) > Date(timeIntervalSinceNow: -24 * 60 * 60) }

    /// The role's page on AITraining.jobs, where the person applies, tagged so the site counts what the app and its
    /// notifications bring.
    func pageURL(fromAlert: Bool = false) -> URL? {
        guard var parts = URLComponents(string: url) else { return nil }
        var items = (parts.queryItems ?? []).filter { $0.name != "src" }
        items.append(URLQueryItem(name: "src", value: JobsAPI.source))
        if fromAlert, !items.contains(where: { $0.name == "utm_source" }) {
            items += [URLQueryItem(name: "utm_source", value: "push"), URLQueryItem(name: "utm_medium", value: "push"), URLQueryItem(name: "utm_campaign", value: "phone-roles")]
        }
        parts.queryItems = items
        return parts.url
    }

    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let iso = ISO8601DateFormatter()
}

struct RolesPage: Decodable {
    /// How many open roles fit; `total` is the whole list, which goes on to the closest of the others.
    let matches: Int
    let total: Int
    let roles: [Role]
    /// The reading of the person's words, and the country the roles are open to (nil: every country).
    let watch: Watch?
    let country: String?
}

/// What this phone looks for: the person's own words and AITraining.jobs' one reading of them, kept as it came and sent
/// back as it is.
struct Watch: Codable, Equatable {
    struct Fit: Codable, Equatable {
        let label: String
        let titles: [String]
    }
    let said: String
    let label: String
    let fits: [Fit]
    let keywords: [String]
    let workType: String?
    let platforms: [String]
    let remoteOnly: Bool
    let minHourly: Double?
}

/// The kinds of AI training work the board sorts roles into (the API's `kind` slugs).
enum WorkKind: String, CaseIterable, Identifiable, Codable {
    case rlhfEval = "rlhf-eval"
    case coding = "coding"
    case stemMath = "stem-math"
    case domainExpert = "domain-expert"
    case agenticEval = "agentic-eval"
    case dataLabeling = "data-labeling"
    case roboticsData = "robotics-data"
    case multilingual = "multilingual"
    case audioSpeech = "audio-speech"
    case writing = "writing"
    case redTeaming = "red-teaming"
    case researchStudies = "research-studies"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .rlhfEval: return "AI evaluation & rating"
        case .coding: return "Coding"
        case .stemMath: return "Math & STEM"
        case .domainExpert: return "Law, medicine & finance"
        case .agenticEval: return "Agentic tasks"
        case .dataLabeling: return "Data annotation"
        case .roboticsData: return "Robotics data"
        case .multilingual: return "Languages"
        case .audioSpeech: return "Audio & speech"
        case .writing: return "Writing"
        case .redTeaming: return "Red-teaming & safety"
        case .researchStudies: return "Research studies"
        }
    }

    var symbol: String {
        switch self {
        case .rlhfEval: return "hand.thumbsup"
        case .coding: return "chevron.left.forwardslash.chevron.right"
        case .stemMath: return "function"
        case .domainExpert: return "briefcase"
        case .agenticEval: return "gearshape.2"
        case .dataLabeling: return "tag"
        case .roboticsData: return "figure.wave"
        case .multilingual: return "globe"
        case .audioSpeech: return "waveform"
        case .writing: return "pencil"
        case .redTeaming: return "shield"
        case .researchStudies: return "list.clipboard"
        }
    }
}

enum SortOrder: String, CaseIterable, Identifiable, Codable {
    // "balanced" is the site's one order (the roles people apply to most for the attention they get, 26 Oct 2026),
    // the default; newest and highest pay are the reader's own picks.
    case balanced, recent, pay
    var id: String { rawValue }
    var label: String { self == .balanced ? "Balanced" : self == .recent ? "Newest" : "Highest pay" }
}

/// Every country a role can be open to, by its name in the phone's language, the phone's own first.
let filterCountries: [(code: String, name: String)] = {
    let own = Locale.current.region?.identifier ?? ""
    let all = Locale.Region.isoRegions
        .filter { $0.identifier.count == 2 && $0.subRegions.isEmpty }
        .compactMap { r in Locale.current.localizedString(forRegionCode: r.identifier).map { (code: r.identifier, name: $0) } }
        .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    return [("", "Any country")] + all.filter { $0.code == own } + all.filter { $0.code != own }
}()

func countryLabel(_ code: String) -> String { filterCountries.first { $0.code == code }?.name ?? "Any country" }

/// What a person filters the whole board by.
struct RoleFilter: Codable, Equatable {
    var query: String = ""
    var kinds: Set<WorkKind> = []
    var minHourly: Int = 0
    var country: String = ""
    var sort: SortOrder = .balanced
    /// Only roles first listed since this day ("2027-01-01", counted in UTC as the site does); nil for any.
    var since: String? = nil

    var isNarrowed: Bool { !kinds.isEmpty || minHourly > 0 || !country.isEmpty || since != nil }

    static let day = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()

    static func date(_ day: String) -> Date? { day.count == 10 ? try? Date(day, strategy: Self.day) : nil }

    /// The day so many days before today.
    static func daysAgo(_ days: Int) -> String { Date(timeIntervalSinceNow: Double(-days) * 86_400).formatted(day) }

    /// "January 1", as the phone writes a day.
    static func said(_ day: String) -> String {
        var style = Date.FormatStyle.dateTime.day().month(.wide)
        style.timeZone = .gmt
        return date(day)?.formatted(style) ?? day
    }
}
