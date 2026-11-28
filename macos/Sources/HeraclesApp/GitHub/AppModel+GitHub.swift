import AppKit
import Foundation
import HeraclesCore

extension AppModel {
    /// Let this run talk to GitHub, or say why it does not. Called once,
    /// at launch, with what `GitHubPolicy` decided.
    func startGitHub(_ policy: GitHubPolicy) {
        switch policy {
        case .off(let why):
            github.explain(why)
        case .on(let app, let keychainService):
            // GitHub's own pages open in the person's browser. Nothing of
            // them is shown inside the app.
            github.open = { NSWorkspace.shared.open($0) }
            github.copy = { text in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            github.start(
                app: app, transport: URLSessionGitHubTransport(), tokens: KeychainTokenStore(service: keychainService))
        }
    }

    /// The policy for this run, from how it was started and what its
    /// bundle carries.
    static var gitHubPolicy: GitHubPolicy {
        GitHubPolicy.decide(
            arguments: CommandLine.arguments, environment: ProcessInfo.processInfo.environment,
            info: Bundle.main.infoDictionary ?? [:], bundleIdentifier: Bundle.main.bundleIdentifier)
    }
}
