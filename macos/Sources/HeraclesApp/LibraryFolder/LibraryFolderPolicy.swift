import Foundation

/// Whether this run keeps its library in a folder, and which. Decided in
/// one place, the way updates, reminders and GitHub are.
enum LibraryFolderPolicy {
    /// The folder this run uses, or nil. With HERACLES_DATA_DIR set, only what HERACLES_LIBRARY_FOLDER names.
    static func folder(environment: [String: String], chosen: URL?) -> URL? {
        // A run against a library named in the environment is a trial or a
        // test. The folder in the preferences belongs to the real library,
        // so such a run uses only the folder it is given.
        if let trial = environment["HERACLES_DATA_DIR"], !trial.isEmpty {
            guard let named = environment["HERACLES_LIBRARY_FOLDER"], !named.isEmpty else { return nil }
            return URL(fileURLWithPath: named, isDirectory: true)
        }
        return chosen
    }
}
