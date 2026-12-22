import AppKit
import Foundation

/// What starts a round by itself, as the design's "When things happen"
/// sets it out: the folder changing, every minute besides, a while after
/// the last change made here, the app left or brought forward, the Mac
/// going to sleep or waking; and the last round, before quitting.
extension LibraryFolderSync {
    /// How long after the last change made on this Mac a round starts.
    nonisolated static let afterAChange: Duration = .seconds(5)
    /// How often a round starts whatever happens.
    nonisolated static let every: Duration = .seconds(60)

    /// Begin watching and timing. Called once, at launch, when there is a folder; again when one is chosen.
    func start() {
        stopWatching()
        watching = true
        changes.tell { [weak self] in
            Task { @MainActor in self?.aChangeWasMade() }
        }
        let app = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        for (centre, name) in [
            (app, NSApplication.didResignActiveNotification),
            (app, NSApplication.didBecomeActiveNotification),
            (workspace, NSWorkspace.willSleepNotification),
            (workspace, NSWorkspace.didWakeNotification),
        ] {
            let wakes = name == NSWorkspace.didWakeNotification
            let observer = centre.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                Task { @MainActor in
                    if wakes { self?.woke() }
                    self?.ask()
                }
            }
            observers.append((centre, observer))
        }
        let every = every
        tick = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: every)
                guard !Task.isCancelled, let self else { return }
                // The round watches the folder afresh when it is over: one
                // that was gone and is back is found here.
                await self.round()
            }
        }
        if watchesFolder { watcher.watch(folder) }
        // Launch does not wait for it.
        ask()
    }

    func stopWatching() {
        watching = false
        changes.tell(nil)
        for (centre, observer) in observers { centre.removeObserver(observer) }
        observers = []
        tick?.cancel()
        tick = nil
        afterChange?.cancel()
        afterChange = nil
        watcher.stop()
    }

    /// For quitting: one round, given up on after `limit`. Returns whether it finished.
    func lastRound(limit: Duration = .seconds(10)) async -> Bool {
        stopWatching()
        let answer = LastRoundAnswer()
        return await withCheckedContinuation { continuation in
            answer.continuation = continuation
            let timer = Task { [weak self] in
                try? await Task.sleep(for: limit)
                guard answer.continuation != nil else { return }
                // The app goes on to quit. What is left of the round, still
                // waiting on the folder, touches nothing more when it wakes,
                // and what it left on the round's queue stops at its next check.
                self?.givenUp = true
                self?.turn.next()
                answer.give(false)
            }
            Task {
                await self.round()
                timer.cancel()
                answer.give(true)
            }
        }
    }

    /// The Mac woke. A file found unreadable before it slept is given its
    /// ten minutes again from the next look: the service has had no time
    /// to finish bringing it down.
    func woke() {
        unreadableSince = nil
    }

    /// A round now, unless the watching has stopped by the time it would begin.
    private func ask() {
        Task { [weak self] in
            guard let self, self.watching else { return }
            await self.round()
        }
    }

    /// A change the person made, or a round that found a file in the
    /// folder it did not know: a round once there have been none for a while.
    func aChangeWasMade() {
        guard watching else { return }
        afterChange?.cancel()
        let delay = afterAChange
        afterChange = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, self.watching else { return }
            await self.round()
        }
    }

    /// After a round that joined: is anything of this Mac's own still
    /// unstamped? A change made on another thread, as a PDF's import is,
    /// just after a join's write can have its word arrive while the round
    /// is not counting the join's changes, and then nothing would start a
    /// round for it until the tick. The stamp is exact, and what the join
    /// itself took in is already stamped, so a join alone finds nothing
    /// here and starts no round.
    func checkAfterAJoin() async {
        let turn = turn.now
        let store = model.store
        let device = await thisMac()
        let stamped = (try? await queue.run { try store.folderStamp(device: device) }) ?? false
        guard stamped, !givenUp, turn == self.turn.now else { return }
        owesTheFolder = true
        aChangeWasMade()
    }

    /// The watcher saw the folder change. Unless it stands as this Mac's
    /// own last round left it, a round.
    func folderMayHaveChanged() async {
        guard watching else { return }
        // While the folder cannot be reached, retries are left to the tick
        // and the four notifications: a round that fails there can stir the
        // folder itself, and must not start the next one.
        if case .unreachable = state { return }
        if let folder, let standing {
            // On the round's queue, after whatever of a round is under way.
            let now = await queue.run { FolderStanding(folder) }
            guard now != standing else { return }
        }
        guard watching else { return }
        await round()
    }
}

/// The one answer of `lastRound`: whichever comes first, the round or the limit.
@MainActor
private final class LastRoundAnswer {
    var continuation: CheckedContinuation<Bool, Never>?

    func give(_ finished: Bool) {
        continuation?.resume(returning: finished)
        continuation = nil
    }
}

/// How the folder stands: each thing in it, and in its `images` and
/// `files`, by name, file number, date and size. It changes whenever
/// something there is added, removed or replaced.
struct FolderStanding: Equatable, Sendable {
    private var entries: [String] = []

    init(_ folder: URL) {
        let files = FileManager.default
        for place in [folder, folder.appendingPathComponent("images"), folder.appendingPathComponent("files")] {
            guard let names = try? files.contentsOfDirectory(atPath: place.path) else { continue }
            for name in names.sorted() {
                let attributes = (try? files.attributesOfItem(atPath: place.appendingPathComponent(name).path)) ?? [:]
                let number = (attributes[.systemFileNumber] as? Int) ?? 0
                let modified = (attributes[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
                let size = (attributes[.size] as? Int) ?? 0
                entries.append("\(place.lastPathComponent)/\(name) \(number) \(modified) \(size)")
            }
        }
    }
}

/// The folder watched: a source on the folder, and on `images` and `files`
/// in it when they exist. Several events within one second are one asking.
///
/// It holds nothing that keeps the round alive: what it asks is given to
/// it. A source on a folder that went away is let go, and `watch` sets up
/// afresh whatever is not watched.
final class FolderWatcher: @unchecked Sendable {
    /// Events this close together are one asking.
    static let together: DispatchTimeInterval = .seconds(1)

    private let queue = DispatchQueue(label: "Heracles.LibraryFolder.watcher", qos: .utility)
    private let asks: @Sendable () -> Void
    // Touched only on `queue`.
    private var folder: URL?
    private var sources: [String: any DispatchSourceFileSystemObject] = [:]
    private var gathering = false

    /// How long events are gathered into one asking.
    private let together: DispatchTimeInterval

    init(together: DispatchTimeInterval = FolderWatcher.together, asks: @escaping @Sendable () -> Void) {
        self.together = together
        self.asks = asks
    }

    deinit {
        for source in sources.values { source.cancel() }
    }

    /// Watch this folder, and what of `images` and `files` is there. Anything
    /// already watched is left as it is.
    func watch(_ folder: URL?) {
        queue.async { self.arm(folder) }
    }

    /// Watch nothing. The file descriptors are closed.
    func stop() {
        queue.async { self.arm(nil) }
    }

    private func arm(_ folder: URL?) {
        if folder?.standardizedFileURL != self.folder {
            for source in sources.values { source.cancel() }
            sources = [:]
            gathering = false
        }
        self.folder = folder?.standardizedFileURL
        guard let folder = self.folder else { return }
        for place in [folder, folder.appendingPathComponent("images"), folder.appendingPathComponent("files")] {
            let path = place.path
            guard sources[path] == nil else { continue }
            let descriptor = open(path, O_EVTONLY)
            guard descriptor >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: descriptor, eventMask: [.write, .delete, .rename, .revoke, .link, .extend], queue: queue)
            source.setEventHandler { [weak self, weak source] in
                guard let self, let source else { return }
                self.happened(at: path, source.data)
            }
            source.setCancelHandler { close(descriptor) }
            sources[path] = source
            source.resume()
        }
    }

    private func happened(at path: String, _ events: DispatchSource.FileSystemEvent) {
        // A watched folder that was removed or moved is watched no more:
        // the source would hear nothing from what is there now.
        if !events.isDisjoint(with: [.delete, .rename, .revoke]) {
            sources.removeValue(forKey: path)?.cancel()
        }
        guard let folder else { return }
        // An `images` or `files` just made is watched too.
        arm(folder)
        guard !gathering else { return }
        gathering = true
        queue.asyncAfter(deadline: .now() + together) { [weak self] in
            guard let self, self.gathering else { return }
            self.gathering = false
            self.asks()
        }
    }
}
