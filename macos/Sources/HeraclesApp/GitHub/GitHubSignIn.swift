import Foundation

/// The network, as the GitHub code sees it: a request goes out and an
/// answer comes back. The app's is `URLSessionGitHubTransport`. Tests use
/// one that is not the network.
protocol GitHubTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

enum GitHubError: Error, Equatable {
    /// Nobody is signed in.
    case notSignedIn
    /// GitHub no longer honours the sign-in, and will not renew it.
    case signInExpired
    /// GitHub has asked for no more requests until then.
    case wait(until: Date)
    /// GitHub could not be reached, or did not answer. Whether the request
    /// arrived is not known.
    case unreachable(String)
    /// The request would have gone somewhere other than GitHub.
    case notGitHub
}

/// A sign-in: what GitHub issued, and for whom.
struct GitHubTokens: Codable, Equatable, Sendable {
    var accessToken: String
    /// When the token stops working. `nil` for one that does not expire.
    var accessExpires: Date?
    var refreshToken: String?
    var refreshExpires: Date?
    /// Who it is for, as GitHub names them, and GitHub's id for them.
    var login: String = ""
    var accountID: Int64 = 0
}

/// Where the sign-in is kept. The app's is the Mac's keychain.
protocol GitHubTokenStore: Sendable {
    func load() throws -> GitHubTokens?
    func save(_ tokens: GitHubTokens) throws
    func clear() throws
}

/// A code to type at GitHub, and what GitHub said about waiting for it.
struct DeviceCode: Equatable, Sendable {
    /// Heracles' own half: what it asks GitHub with while it waits.
    var deviceCode: String
    /// The person's half: what they type.
    var userCode: String
    /// GitHub's page for typing it.
    var verificationURL: URL
    var expires: Date
    /// The fewest seconds GitHub allows between two askings.
    var interval: TimeInterval
}

/// How waiting for a code to be typed ended.
enum SignInEnd: Equatable, Sendable {
    case signedIn(GitHubTokens)
    /// The person said no on GitHub.
    case denied
    /// The code ran out before it was used.
    case expired
    case failed(String)
}

/// Signing in with a code typed at github.com (GitHub calls it the device
/// flow). It needs the app's Client ID and no secret.
struct GitHubSignIn: Sendable {
    static let devicePage = URL(string: "https://github.com/login/device")!

    let clientID: String
    let transport: any GitHubTransport
    let now: @Sendable () -> Date
    let sleep: @Sendable (TimeInterval) async throws -> Void

    private static let codeAddress = "https://github.com/login/device/code"
    private static let tokenAddress = "https://github.com/login/oauth/access_token"
    private static let deviceGrant = "urn:ietf:params:oauth:grant-type:device_code"

    /// Ask GitHub for a code.
    func requestCode() async throws -> DeviceCode {
        let (data, _) = try await reach { try await post(Self.codeAddress, [("client_id", clientID)]) }
        guard let answer = try? JSONDecoder().decode(CodeAnswer.self, from: data) else {
            throw GitHubError.unreachable("GitHub's answer could not be read.")
        }
        guard let device = answer.device_code, let user = answer.user_code else {
            throw GitHubError.unreachable(answer.error_description ?? answer.error ?? "GitHub gave no code.")
        }
        // The page is opened in the person's browser, so it is taken from
        // GitHub's answer only if it is GitHub's.
        let page = answer.verification_uri.flatMap(URL.init(string:)).flatMap { url in
            url.scheme == "https" && url.host == "github.com" ? url : nil
        }
        return DeviceCode(
            deviceCode: device, userCode: user, verificationURL: page ?? Self.devicePage,
            expires: now() + TimeInterval(answer.expires_in ?? 900), interval: TimeInterval(answer.interval ?? 5))
    }

    /// Ask GitHub, no faster than it allows, whether the code has been
    /// typed, until it has, the person says no, or the code runs out.
    /// Throws only when the waiting is cancelled.
    func waitForApproval(_ code: DeviceCode) async throws -> SignInEnd {
        var interval = code.interval
        while true {
            try await sleep(interval)
            try Task.checkCancellation()
            guard now() < code.expires else { return .expired }
            let fields = [("client_id", clientID), ("device_code", code.deviceCode), ("grant_type", Self.deviceGrant)]
            // An asking that gets no answer, or one that cannot be read, is
            // a blip. The next asking may fare better.
            guard let (data, _) = try? await post(Self.tokenAddress, fields),
                let answer = try? JSONDecoder().decode(TokenAnswer.self, from: data)
            else {
                try Task.checkCancellation()
                continue
            }
            if let tokens = tokens(from: answer) { return .signedIn(tokens) }
            switch answer.error {
            case "authorization_pending": continue
            // GitHub says how long to leave it now, or else five seconds more.
            case "slow_down": interval = answer.interval.map(TimeInterval.init) ?? interval + 5
            case "expired_token": return .expired
            case "access_denied": return .denied
            default: return .failed(answer.error_description ?? answer.error ?? "GitHub did not say why.")
            }
        }
    }

    /// Ask GitHub whose sign-in this is.
    func identify(_ tokens: GitHubTokens) async throws -> GitHubTokens {
        var request = URLRequest(url: URL(string: GitHubClient.api + "/user")!)
        request.setValue("Bearer \(tokens.accessToken)", forHTTPHeaderField: "Authorization")
        GitHubClient.dress(&request)
        let (data, response) = try await reach { try await transport.send(request) }
        guard response.statusCode == 200, let person = try? JSONDecoder().decode(Person.self, from: data) else {
            throw GitHubError.unreachable("GitHub did not say whose sign-in this is.")
        }
        var known = tokens
        known.login = person.login
        known.accountID = person.id
        return known
    }

    /// Trade a sign-in that is running out for a new one. Throws
    /// `signInExpired` if GitHub will not.
    ///
    /// A sign-in made with a typed code is renewed without the app's
    /// secret, which is why Heracles needs none.
    func refresh(_ tokens: GitHubTokens) async throws -> GitHubTokens {
        guard let refreshToken = tokens.refreshToken else { throw GitHubError.signInExpired }
        let fields = [("client_id", clientID), ("grant_type", "refresh_token"), ("refresh_token", refreshToken)]
        let (data, _) = try await reach { try await post(Self.tokenAddress, fields) }
        guard let answer = try? JSONDecoder().decode(TokenAnswer.self, from: data) else {
            throw GitHubError.unreachable("GitHub's answer could not be read.")
        }
        guard var renewed = self.tokens(from: answer) else {
            // GitHub answered, and the answer is no: `bad_refresh_token`,
            // or anything else it objects to.
            throw GitHubError.signInExpired
        }
        renewed.login = tokens.login
        renewed.accountID = tokens.accountID
        return renewed
    }

    // MARK: The pieces

    private struct CodeAnswer: Decodable {
        var device_code: String?
        var user_code: String?
        var verification_uri: String?
        var expires_in: Int?
        var interval: Int?
        var error: String?
        var error_description: String?
    }

    private struct TokenAnswer: Decodable {
        var access_token: String?
        var expires_in: Int?
        var refresh_token: String?
        var refresh_token_expires_in: Int?
        var error: String?
        var error_description: String?
        var interval: Int?
    }

    private struct Person: Decodable {
        var login: String
        var id: Int64
    }

    private func tokens(from answer: TokenAnswer) -> GitHubTokens? {
        guard let access = answer.access_token, !access.isEmpty else { return nil }
        let at = now()
        return GitHubTokens(
            accessToken: access, accessExpires: answer.expires_in.map { at + TimeInterval($0) },
            refreshToken: answer.refresh_token,
            refreshExpires: answer.refresh_token_expires_in.map { at + TimeInterval($0) })
    }

    /// A form, the way GitHub's sign-in pages take one.
    private func post(_ address: String, _ fields: [(String, String)]) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: URL(string: address)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue(GitHubClient.userAgent, forHTTPHeaderField: "User-Agent")
        // Everything but letters, digits and four marks is escaped.
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let escaped = { (text: String) in text.addingPercentEncoding(withAllowedCharacters: plain) ?? "" }
        request.httpBody = Data(fields.map { "\(escaped($0.0))=\(escaped($0.1))" }.joined(separator: "&").utf8)
        return try await transport.send(request)
    }

    /// Run something that talks to GitHub. A failure to get through is told
    /// apart from everything else. Being cancelled stays being cancelled.
    private func reach<T>(_ work: () async throws -> T) async throws -> T {
        do {
            return try await work()
        } catch let error as GitHubError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw GitHubError.unreachable(error.localizedDescription)
        }
    }
}
