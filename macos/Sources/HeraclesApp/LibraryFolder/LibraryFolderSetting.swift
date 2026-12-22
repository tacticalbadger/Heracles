import Foundation

/// The folder chosen for the library, kept in the preferences it is given.
/// The choice belongs to this Mac, not to the library. It is kept as a
/// bookmark, which follows the folder if it is renamed or moved, with the
/// path beside it.
///
/// A round reads it off the main thread, since resolving a bookmark can
/// wait on a disk. The preferences may be used from any thread.
struct LibraryFolderSetting: @unchecked Sendable {
    static let bookmarkKey = "libraryFolderBookmark"
    static let pathKey = "libraryFolderPath"

    let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// The folder, or nil if none was chosen. A folder that cannot be found
    /// is still named, by its path: the round says it cannot be reached.
    var folder: URL? {
        get {
            if let bookmark = defaults.data(forKey: Self.bookmarkKey) {
                var stale = false
                // A folder moved to the Trash is not followed there: the
                // saved path is named, and the round says the folder cannot
                // be reached. A folder on a volume that is not mounted is not
                // mounted for it, and nothing is shown.
                if let found = try? URL(
                    resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], relativeTo: nil,
                    bookmarkDataIsStale: &stale),
                    !Self.isInATrash(found)
                {
                    // A bookmark to a folder that was renamed or moved
                    // still finds it, and says it is stale: it is made
                    // again, with the path, where the folder now is.
                    if stale { remember(found) }
                    return found
                }
            }
            return savedPath
        }
        nonmutating set {
            guard let newValue else {
                defaults.removeObject(forKey: Self.bookmarkKey)
                defaults.removeObject(forKey: Self.pathKey)
                return
            }
            remember(newValue)
        }
    }

    /// True if the place is inside a Trash: the person's own, or one on a
    /// volume of its own.
    private static func isInATrash(_ place: URL) -> Bool {
        place.pathComponents.contains { $0 == ".Trash" || $0 == ".Trashes" }
    }

    /// The path kept beside the bookmark, read without resolving anything:
    /// nothing waits on a disk. Nil if no folder was chosen.
    var savedPath: URL? {
        guard let path = defaults.string(forKey: Self.pathKey), !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// Keep the folder's bookmark and its path. A folder that cannot be
    /// bookmarked is kept by its path alone.
    private func remember(_ folder: URL) {
        // The app is not sandboxed, so the bookmark needs no options.
        if let bookmark = try? folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            defaults.set(bookmark, forKey: Self.bookmarkKey)
        } else {
            defaults.removeObject(forKey: Self.bookmarkKey)
        }
        defaults.set(folder.path, forKey: Self.pathKey)
    }
}
