import Foundation
import os

/// AITraining.jobs, as the app reads it: the roles that fit what a person says they do, the whole board, and this phone's
/// alert. Every request says it comes from the app (`src`). There is no account.
enum JobsAPI {
    static let site = URL(string: "https://aitraining.jobs")!
    static let privacy = URL(string: "https://aitraining.jobs/legal/privacy#apps")!
    /// Where a visit came from, in the site's counts: the iPhone's and the iPad's App Store are two ways in. Set once, as
    /// the app starts (App.swift).
    static var source = "ios-app"
    /// The App Store's own page for writing a review of this app.
    static let review = URL(string: "https://apps.apple.com/app/id6824031762?action=write-review")!
    static let pageSize = 30

    enum Failure: LocalizedError {
        case said(String)
        case badStatus(Int)
        var errorDescription: String? {
            switch self {
            case .said(let words): return words
            case .badStatus(let code): return "The roles could not be loaded (error \(code)). Pull down to try again."
            }
        }
    }

    /// Reads what the person typed, once, and answers with the reading (the watch) and the first page of roles.
    /// `country` nil: the one their words name, else where the phone is.
    static func read(said: String, country: String?) async throws -> RolesPage {
        var body: [String: Any] = ["said": said, "limit": pageSize]
        if let country { body["country"] = country }
        return try await roles(body)
    }

    /// The roles for a reading the phone already holds: no words are read again.
    static func roles(for watch: Watch, country: String, offset: Int = 0) async throws -> RolesPage {
        try await roles(["watch": try object(watch), "country": country.isEmpty ? "ALL" : country, "offset": offset, "limit": pageSize])
    }

    /// The roles that fit and were first listed since a moment, in the site's own order: what an alert about several is about.
    static func newRoles(for watch: Watch, country: String, since: Date) async throws -> [Role] {
        let day = since.formatted(.iso8601.year().month().day()) // the site counts days in UTC, as this format does
        let page = try await roles(["watch": try object(watch), "country": country.isEmpty ? "ALL" : country, "added": day, "limit": 50])
        return page.roles.filter { $0.fits != false && ($0.firstSeen ?? .distantPast) >= since }
    }

    /// The whole board, narrowed by the person's own filters.
    static func board(_ filter: RoleFilter, offset: Int = 0, limit: Int = pageSize) async throws -> RolesPage {
        var f: [String: Any] = ["sort": filter.sort.rawValue]
        let q = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty { f["q"] = q }
        if !filter.kinds.isEmpty { f["kind"] = filter.kinds.map(\.rawValue).sorted().joined(separator: ",") }
        if filter.minHourly > 0 { f["min_hourly_usd"] = filter.minHourly }
        if !filter.country.isEmpty { f["country"] = filter.country }
        if let since = filter.since { f["since"] = since }
        return try await roles(["filter": f, "offset": offset, "limit": limit])
    }

    /// Tells our server what this phone looks for; true when it will notify the phone itself.
    static func watch(_ watch: Watch, country: String, token: String) async throws -> Bool {
        struct Answer: Decodable { let push: Bool? }
        let data = try await send("alerts", "POST", [
            "token": token, "environment": Phone.environment, "watch": try object(watch),
            "country": country.isEmpty ? "ALL" : country, "timezone": TimeZone.current.identifier,
        ])
        return (try? JSONDecoder().decode(Answer.self, from: data))?.push ?? false
    }

    static func forget(token: String) async throws {
        _ = try await send("alerts", "DELETE", ["token": token, "environment": Phone.environment])
    }

    private static func roles(_ body: [String: Any]) async throws -> RolesPage {
        try JSONDecoder().decode(RolesPage.self, from: try await send("roles", "POST", body))
    }

    private static func object<T: Encodable>(_ value: T) throws -> Any {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(value))
    }

    /// A phone's first request after a start can hang on a connection that never opens, so one that brings nothing in 12
    /// seconds, or whose connection breaks, is asked once more. Every request here may be sent twice without harm.
    private static func answer(to first: URLRequest) async throws -> (Data, URLResponse) {
        var request = first
        request.timeoutInterval = 12
        do {
            return try await URLSession.shared.data(for: request)
        } catch let error as URLError where [.timedOut, .networkConnectionLost, .cannotConnectToHost, .secureConnectionFailed].contains(error.code) {
            Logger(subsystem: "jobs.aitraining.app", category: "network").error("asked again: \(error.localizedDescription, privacy: .public)")
            request.timeoutInterval = 30
            return try await URLSession.shared.data(for: request)
        }
    }

    private static func send(_ path: String, _ method: String, _ body: [String: Any]) async throws -> Data {
        var request = URLRequest(url: site.appending(path: "api/v1/app/\(path)"))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONSerialization.data(withJSONObject: body.merging(["src": source]) { a, _ in a })
        let (data, response) = try await answer(to: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            struct Refusal: Decodable { let error: String? }
            if let words = (try? JSONDecoder().decode(Refusal.self, from: data))?.error { throw Failure.said(words) }
            throw Failure.badStatus(http.statusCode)
        }
        return data
    }
}
