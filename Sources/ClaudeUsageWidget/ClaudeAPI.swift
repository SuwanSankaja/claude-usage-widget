import Foundation

enum ClaudeAPIError: LocalizedError {
    case sessionExpired
    case blocked
    case noChatOrganization
    case badResponse(Int)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .sessionExpired: "Your Claude session expired. Please sign in again."
        case .blocked: "claude.ai refused the request. Try again in a bit."
        case .noChatOrganization: "No Claude chat account found for this login."
        case .badResponse(let code): "Unexpected response from claude.ai (\(code))."
        case .network(let message): message
        }
    }
}

/// Talks to the same endpoints the claude.ai "Usage" settings page uses.
struct ClaudeAPI {
    static let base = URL(string: "https://claude.ai")!
    static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 20
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    let cookieHeader: String

    func fetchOrganizations() async throws -> [[String: Any]] {
        guard let orgs = try await getJSON("api/organizations") as? [[String: Any]] else {
            throw ClaudeAPIError.badResponse(200)
        }
        return orgs
    }

    func fetchUsage(orgID: String) async throws -> [String: Any] {
        guard let usage = try await getJSON("api/organizations/\(orgID)/usage") as? [String: Any] else {
            throw ClaudeAPIError.badResponse(200)
        }
        return usage
    }

    /// The signed-in person's email (or name), for telling accounts apart.
    func fetchAccountLabel() async -> String? {
        guard let account = try? await getJSON("api/account") as? [String: Any] else { return nil }
        for key in ["email_address", "email", "full_name", "display_name"] {
            if let value = account[key] as? String, !value.isEmpty { return value }
        }
        return nil
    }

    /// Prefers the org the user last used on claude.ai, then paid chat orgs.
    func pickOrganization(from orgs: [[String: Any]]) -> [String: Any]? {
        let chatOrgs = orgs.filter { ($0["capabilities"] as? [String] ?? []).contains("chat") }
        let candidates = chatOrgs.isEmpty ? orgs : chatOrgs
        if let lastActive = cookieValue("lastActiveOrg"),
           let org = candidates.first(where: { $0["uuid"] as? String == lastActive }) {
            return org
        }
        func rank(_ org: [String: Any]) -> Int {
            let caps = org["capabilities"] as? [String] ?? []
            if caps.contains("claude_max") { return 0 }
            if caps.contains("claude_pro") { return 1 }
            if caps.contains("raven") { return 2 }
            return 3
        }
        return candidates.min { rank($0) < rank($1) }
    }

    private func cookieValue(_ name: String) -> String? {
        cookieHeader.split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix("\(name)=") }
            .map { String($0.dropFirst(name.count + 1)) }
    }

    private func getJSON(_ path: String) async throws -> Any {
        var request = URLRequest(url: Self.base.appendingPathComponent(path))
        request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("https://claude.ai/settings/usage", forHTTPHeaderField: "Referer")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await Self.session.data(for: request)
        } catch {
            throw ClaudeAPIError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw ClaudeAPIError.badResponse(0) }

        let isJSON = (http.value(forHTTPHeaderField: "Content-Type") ?? "").contains("json")
        switch http.statusCode {
        case 200..<300:
            guard let object = try? JSONSerialization.jsonObject(with: data) else {
                throw ClaudeAPIError.badResponse(http.statusCode)
            }
            return object
        case 401:
            throw ClaudeAPIError.sessionExpired
        case 403:
            // A JSON 403 is an auth error; an HTML one is a bot/challenge page.
            throw isJSON ? ClaudeAPIError.sessionExpired : ClaudeAPIError.blocked
        default:
            throw ClaudeAPIError.badResponse(http.statusCode)
        }
    }
}
