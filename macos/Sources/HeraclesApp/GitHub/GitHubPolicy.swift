import Foundation

/// The app Heracles is registered as on GitHub. Both values are public:
/// they are in the repository and in every copy of the app.
struct GitHubApp: Equatable, Sendable {
    /// What a sign-in is asked for with. Not a secret.
    var clientID: String
    /// The app's name in GitHub's addresses, as in
    /// `https://github.com/apps/<slug>`.
    var slug: String

    /// Where a person chooses which repositories Heracles may see.
    var installationsPage: URL {
        URL(string: "https://github.com/apps/\(slug)/installations/new") ?? GitHubSignIn.devicePage
    }
}

/// Whether this run may talk to GitHub at all, and where it keeps its
/// sign-in. Decided once, in one place, the way updates and reminders are.
enum GitHubPolicy: Equatable {
    /// It may not. The words say why, for the person.
    case off(String)
    case on(GitHubApp, keychainService: String)

    /// The Info.plist keys `macos/build-app.sh` writes from
    /// `macos/github-config.sh`.
    static let clientIDKey = "HeraclesGitHubClientID"
    static let slugKey = "HeraclesGitHubAppSlug"

    /// The everyday app's bundle identifier, and the keychain item only it
    /// uses.
    static let everydayIdentifier = "com.heracles.notes.native"
    static let everydayService = "com.heracles.notes.native.github"
    /// The item a trial run uses when it has been told to connect.
    static let trialService = "com.heracles.notes.native.github.trial"

    static func decide(
        arguments: [String], environment: [String: String], info: [String: Any], bundleIdentifier: String?
    ) -> GitHubPolicy {
        // The self-test, the snapshot and the window check are tests. They
        // use a throwaway library and end by themselves.
        if arguments.contains("--self-test") || arguments.contains("--snapshot")
            || arguments.contains(WindowCheck.argument)
        {
            return .off("This is a test run, and a test run does not connect to GitHub.")
        }
        // A bundle made without the settings has nothing to sign in as:
        // `swift run` starts a bare executable, for one.
        let setting = { (key: String) in (info[key] as? String)?.trimmingCharacters(in: .whitespaces) ?? "" }
        let app = GitHubApp(clientID: setting(clientIDKey), slug: setting(slugKey))
        guard !app.clientID.isEmpty, !app.slug.isEmpty else {
            return .off(
                "This copy of Heracles was built without the settings for connecting to GitHub. BUILDING.md says how they are set."
            )
        }
        // A run against a library named in the environment is a trial. It
        // connects only when it is told to, and then with a keychain item
        // of its own, never the everyday app's.
        if let trial = environment["HERACLES_DATA_DIR"], !trial.isEmpty {
            guard environment["HERACLES_GITHUB"] == "trial" else {
                return .off(
                    "A run on a library named in HERACLES_DATA_DIR does not connect to GitHub unless HERACLES_GITHUB=trial is set as well."
                )
            }
            return .on(app, keychainService: trialService)
        }
        // The everyday item belongs to the everyday app alone.
        guard bundleIdentifier == everydayIdentifier else {
            return .off("Only Heracles itself connects to GitHub, not a copy of it under another name.")
        }
        return .on(app, keychainService: everydayService)
    }

    var isOn: Bool {
        if case .on = self { true } else { false }
    }
}
