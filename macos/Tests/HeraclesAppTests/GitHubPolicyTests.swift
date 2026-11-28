import Foundation
import Testing

@testable import HeraclesApp

/// Whether a run may talk to GitHub, and which keychain item it uses. A run
/// that should not and does would put a trial's or a test's requests on a
/// real account, or take the everyday app's sign-in.
struct GitHubPolicyTests {
    /// What a bundle made by build-app.sh carries.
    private let ready: [String: Any] = ["HeraclesGitHubClientID": "Iv23invented", "HeraclesGitHubAppSlug": "heracles-notes"]
    private let trial = ["HERACLES_DATA_DIR": "/tmp/x"]
    private let everyday = "com.heracles.notes.native"

    private func decide(
        _ arguments: [String] = ["Heracles"], _ environment: [String: String] = [:], info: [String: Any]? = nil,
        bundle: String? = "com.heracles.notes.native"
    ) -> GitHubPolicy {
        GitHubPolicy.decide(arguments: arguments, environment: environment, info: info ?? ready, bundleIdentifier: bundle)
    }

    @Test func theEverydayAppConnectsAsTheRegisteredAppWithItsOwnKeychainItem() {
        #expect(
            decide()
                == .on(
                    GitHubApp(clientID: "Iv23invented", slug: "heracles-notes"),
                    keychainService: "com.heracles.notes.native.github"))
    }

    @Test func aBuildWithoutTheSettingsDoesNotConnect() {
        #expect(!decide(info: [:]).isOn)
        #expect(!decide(info: ["HeraclesGitHubClientID": "Iv23invented"]).isOn)
        #expect(!decide(info: ["HeraclesGitHubAppSlug": "heracles-notes"]).isOn)
        #expect(!decide(info: ["HeraclesGitHubClientID": "", "HeraclesGitHubAppSlug": "heracles-notes"]).isOn)
        #expect(!decide(info: ["HeraclesGitHubClientID": "Iv23invented", "HeraclesGitHubAppSlug": " "]).isOn)
    }

    @Test func theSelfTestTheSnapshotAndTheWindowCheckDoNotConnect() {
        #expect(!decide(["Heracles", "--self-test"]).isOn)
        #expect(!decide(["Heracles", "--snapshot", "/tmp/out"]).isOn)
        #expect(!decide(["Heracles", "--window-check"], trial, bundle: "com.heracles.notes.native.window-check").isOn)
        // Not even when told to: they are tests, not trials.
        let told = ["HERACLES_DATA_DIR": "/tmp/x", "HERACLES_GITHUB": "trial"]
        #expect(!decide(["Heracles", "--self-test"], told).isOn)
        #expect(!decide(["Heracles", "--window-check"], told).isOn)
    }

    @Test func aTrialLibraryDoesNotConnectUnlessItIsToldTo() {
        #expect(!decide(["Heracles"], trial).isOn)
        #expect(!decide(["Heracles"], ["HERACLES_DATA_DIR": "/tmp/x", "HERACLES_GITHUB": "yes"]).isOn)
    }

    @Test func aTrialToldToConnectUsesAKeychainItemOfItsOwn() {
        let told = ["HERACLES_DATA_DIR": "/tmp/x", "HERACLES_GITHUB": "trial"]
        let app = GitHubApp(clientID: "Iv23invented", slug: "heracles-notes")
        #expect(decide(["Heracles"], told) == .on(app, keychainService: "com.heracles.notes.native.github.trial"))
        // Whatever the copy is called: never the everyday app's item.
        #expect(
            decide(["Heracles"], told, bundle: "com.heracles.notes.native.rehearsal")
                == .on(app, keychainService: "com.heracles.notes.native.github.trial"))
    }

    @Test func beingToldToConnectMeansNothingWithoutATrialLibrary() {
        // The everyday app stays the everyday app.
        #expect(
            decide(["Heracles"], ["HERACLES_GITHUB": "trial"])
                == .on(
                    GitHubApp(clientID: "Iv23invented", slug: "heracles-notes"),
                    keychainService: "com.heracles.notes.native.github"))
    }

    @Test func aCopyUnderAnotherIdentifierIsNotTheEverydayApp() {
        #expect(!decide(bundle: "com.heracles.notes.native.rehearsal").isOn)
        #expect(!decide(bundle: "com.example.other").isOn)
        #expect(!decide(bundle: nil).isOn)
    }

    @Test func whyARunDoesNotConnectIsSaid() {
        for policy in [decide(info: [:]), decide(["Heracles"], trial), decide(["Heracles", "--self-test"]), decide(bundle: nil)] {
            guard case .off(let why) = policy else {
                Issue.record("expected off, got \(policy)")
                continue
            }
            #expect(!why.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    @Test func thePageForChoosingRepositoriesIsTheRegisteredApps() {
        let app = GitHubApp(clientID: "Iv23invented", slug: "heracles-notes")
        #expect(app.installationsPage.absoluteString == "https://github.com/apps/heracles-notes/installations/new")
    }
}
