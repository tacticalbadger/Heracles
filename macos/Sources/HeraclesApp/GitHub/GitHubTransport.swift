import Foundation
import Security

/// The network, for real: the system's own, set up so that nothing GitHub
/// sends is kept on disk and the sign-in goes to GitHub and nowhere else.
final class URLSessionGitHubTransport: NSObject, GitHubTransport, URLSessionTaskDelegate, @unchecked Sendable {
    /// The only two hosts Heracles talks to for GitHub.
    private static let hosts: Set<String> = ["api.github.com", "github.com"]

    private var session: URLSession!

    override init() {
        super.init()
        // No cache and no cookies: an issue's text is kept in the library
        // and nowhere else.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 90
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url, url.scheme == "https", let host = url.host, Self.hosts.contains(host) else {
            throw GitHubError.notGitHub
        }
        let (data, response) = try await session.data(for: request)
        guard let answer = response as? HTTPURLResponse else {
            throw GitHubError.unreachable("GitHub's answer was not one.")
        }
        return (data, answer)
    }

    /// A redirect is followed only for a question, and only to the same
    /// host. A change that is redirected would arrive as a question, with
    /// nothing changed, so its redirect is handed back as the answer. And
    /// the sign-in is never carried to another host.
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        guard let asked = task.originalRequest, (asked.httpMethod ?? "GET") == "GET", let to = request.url,
            to.scheme == "https", to.host == asked.url?.host
        else { return nil }
        return request
    }
}

/// The sign-in in the Mac's keychain: one item, found by its service name.
/// The everyday app's item and a trial run's have different names.
struct KeychainTokenStore: GitHubTokenStore {
    let service: String

    private struct Failure: LocalizedError {
        let status: OSStatus
        var errorDescription: String? {
            let words = SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"
            return "The keychain would not keep the GitHub sign-in: \(words)"
        }
    }

    private var item: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "sign-in",
        ]
    }

    func load() throws -> GitHubTokens? {
        var query = item
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = found as? Data else { throw Failure(status: status) }
        // One that cannot be read is as good as none: the person signs in again.
        return try? JSONDecoder().decode(GitHubTokens.self, from: data)
    }

    func save(_ tokens: GitHubTokens) throws {
        let data = try JSONEncoder().encode(tokens)
        var status = SecItemUpdate(item as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var new = item
            new[kSecValueData as String] = data
            new[kSecAttrLabel as String] = "Heracles: GitHub sign-in"
            status = SecItemAdd(new as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    func clear() throws {
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}
