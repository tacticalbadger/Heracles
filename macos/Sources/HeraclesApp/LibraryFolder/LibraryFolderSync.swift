import Foundation
import HeraclesCore
import Observation
import os

/// The library folder's lines in the system log, under the category
/// `library-folder`: what failed, and where, so that a fault can be found.
/// A note's title or text is never written there.
let folderLog = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Heracles", category: "library-folder")

/// The library kept in a folder: the state of it, and the rounds that keep
/// this Mac's working copy and the folder's library file in step.
///
/// A round is look, take in, write, carry, in that order. Everything that
/// touches the folder runs off the main thread, one call at a time, on the
/// round's own queue. Only the join runs on the main thread, after the
/// editors have handed over, so that nothing typed can come between.
@MainActor @Observable
final class LibraryFolderSync {
    enum State: Equatable {
        case off
        case upToDate(Date)
        case saving, takingIn
        case unreachable(since: Date)
        case newer
        case different(LibraryFile)
        case unreadable  // set aside, and this Mac's library written in its place
        case notJoined(String)
    }

    private(set) var state: State
    private(set) var folder: URL?
    /// Goes up each time a round brings pictures or PDFs here. Views that show one read it.
    private(set) var arrivals = 0

    // What the sheet shows of a choice: see LibraryFolderSync+Asking.swift.

    /// Where "Use That Library" set this Mac's notes aside, for the sheet to show. Nil until it has.
    private(set) var setAside: URL?
    /// The folder the last choice made inside the one chosen, for the sheet to say so.
    private(set) var madeInside: URL?
    /// A folder chosen that holds another library, waiting for the answer
    /// to the sheet's question. Nothing is kept or written meanwhile.
    var pending: Pending?
    /// True while a choice or an answer is being carried out.
    var isBusy = false
    /// True while a choice or an answer looks at the folder.
    var isLooking = false
    /// True when the sheet was put away while a choice or an answer was
    /// being made: a question that comes of it is not left waiting unseen.
    @ObservationIgnored var sheetClosedWhileBusy = false

    struct Pending: Equatable {
        var folder: URL
        var madeInside: URL?
    }

    let model: AppModel
    /// Makes this Mac's Device. Called once, when a folder is first used or chosen.
    private let makeDevice: @Sendable () -> Device
    /// This Mac's Device, once it has been made: see `thisMac()`.
    @ObservationIgnored private var device: Device?
    let setting: LibraryFolderSetting?
    let outside: FolderOutside
    let core: FolderCore
    /// True in a run with HERACLES_DATA_DIR set: it uses only the folder
    /// HERACLES_LIBRARY_FOLDER names, which it was made with. Choosing and
    /// answering work for that folder alone, and stopping does nothing.
    let trial: Bool
    /// The one folder a trial run may use, or nil.
    let trialFolder: URL?
    /// Which use of a folder a round belongs to. It goes up each time the
    /// folder changes, and a round begun under another goes no further.
    let turn = FolderTurn()
    /// How long after the last change a round starts, and how often one
    /// starts besides.
    let afterAChange: Duration
    let every: Duration
    /// Whether the folder is watched once the rounds have started. A test
    /// turns it off to leave the rounds to the tick.
    @ObservationIgnored var watchesFolder = true
    /// How many rounds have begun. Tests read it.
    @ObservationIgnored private(set) var roundsRun = 0

    /// The round's own place off the main thread.
    let queue = FolderQueue()
    /// Whether the library has changed since the last write.
    let changes = RoundChanges()
    private let store: Store
    private let subscription: UInt64

    // What the rounds remember from one to the next.

    /// The mark of the folder's file as last taken in or written. The file
    /// is read again when its mark is not this one.
    @ObservationIgnored var seen: FileMark?
    /// When the folder's file was last read, whether or not it looked changed.
    @ObservationIgnored var lastRead: Date?
    /// The id of the library file this Mac last wrote, and of the one it last joined.
    @ObservationIgnored var lastWritten: String?
    @ObservationIgnored var lastJoined: String?
    /// True while this Mac holds something the folder's file lacks that no
    /// change of the person's has said: what a join found it ahead with.
    @ObservationIgnored var owesTheFolder = false
    /// When the folder's file was first found unreadable, while it still is.
    @ObservationIgnored var unreadableSince: Date?
    /// When the folder was first found out of reach, while it still is.
    @ObservationIgnored var unreachableSince: Date?

    // What starts a round by itself: see FolderWatcher.swift.

    /// True between `start()` and `stopWatching()`.
    @ObservationIgnored var watching = false
    /// True once quitting gave up on a round: what is left of it touches nothing more.
    @ObservationIgnored var givenUp = false
    /// How long the watcher gathers events into one asking. A test shortens it before `start()`.
    @ObservationIgnored var watcherGathers = FolderWatcher.together
    @ObservationIgnored lazy var watcher = FolderWatcher(together: watcherGathers) { [weak self] in
        Task { @MainActor in await self?.folderMayHaveChanged() }
    }
    /// How the folder stood when this Mac's last round had finished with
    /// it. The watcher's asking is let go when it stands so still.
    @ObservationIgnored var standing: FolderStanding?
    @ObservationIgnored var tick: Task<Void, Never>?
    @ObservationIgnored var afterChange: Task<Void, Never>?
    @ObservationIgnored var observers: [(NotificationCenter, any NSObjectProtocol)] = []

    // One round at a time.
    @ObservationIgnored private var running = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var waiting: [CheckedContinuation<Void, Never>] = []
    /// Those waiting for no round to be running.
    @ObservationIgnored private var idle: [CheckedContinuation<Void, Never>] = []
    /// True once the round under way has begun to join.
    @ObservationIgnored var joinedThisRound = false

    /// `device` is made when it is first needed, on the round's queue, so
    /// that a run with no folder never reads the Mac's name or hardware.
    init(
        model: AppModel, device: @escaping @Sendable () -> Device, folder: URL?, setting: LibraryFolderSetting? = nil,
        outside: FolderOutside = .real, core: FolderCore? = nil,
        afterAChange: Duration = LibraryFolderSync.afterAChange, every: Duration = LibraryFolderSync.every,
        trial: Bool = false
    ) {
        self.model = model
        makeDevice = device
        self.folder = folder
        self.setting = setting
        self.outside = outside
        self.core = core ?? .real(model.store)
        self.trial = trial
        trialFolder = trial ? folder : nil
        self.afterAChange = afterAChange
        self.every = every
        state = .off
        store = model.store
        subscription = model.store.subscribe(observer: changes)
    }

    /// With a Device already made, as a test gives it.
    convenience init(
        model: AppModel, device: Device, folder: URL?, setting: LibraryFolderSetting? = nil,
        outside: FolderOutside = .real, core: FolderCore? = nil,
        afterAChange: Duration = LibraryFolderSync.afterAChange, every: Duration = LibraryFolderSync.every,
        trial: Bool = false
    ) {
        self.init(
            model: model, device: { device }, folder: folder, setting: setting, outside: outside, core: core,
            afterAChange: afterAChange, every: every, trial: trial)
    }

    deinit {
        store.unsubscribe(subscription: subscription)
    }

    /// This Mac as the core is told it. Made the first time a folder is
    /// used or chosen, off the main thread, and kept.
    func thisMac() async -> Device {
        if let device { return device }
        let make = makeDevice
        let made = await queue.run { make() }
        if device == nil { device = made }
        return device ?? made
    }

    /// One round: look, take in, write, carry. Returns when it is over. A round asked for while one runs is run once after it.
    func round() async {
        guard !running else {
            again = true
            await withCheckedContinuation { waiting.append($0) }
            return
        }
        running = true
        await oneRound()
        while again {
            again = false
            // Those who asked during the last round are answered by this one.
            let answered = waiting
            waiting = []
            await oneRound()
            for continuation in answered { continuation.resume() }
        }
        running = false
        // A round that was under way when the folder stopped being used
        // says nothing of it.
        if folder == nil { show(.off) }
        let finished = idle
        idle = []
        for continuation in finished { continuation.resume() }
        // A folder that was gone and is back, or one that was chosen, is
        // watched afresh.
        if watching && watchesFolder { watcher.watch(folder) }
    }

    /// One round, and after one that joined, the check that nothing made
    /// meanwhile was missed: see `checkAfterAJoin`.
    private func oneRound() async {
        roundsRun += 1
        joinedThisRound = false
        await runOneRound()
        if joinedThisRound { await checkAfterAJoin() }
    }

    /// Returns once no round is running.
    func untilNoRoundRuns() async {
        guard running else { return }
        await withCheckedContinuation { idle.append($0) }
    }

    /// Use this folder, or none. Everything the rounds remembered about the
    /// last one is forgotten: it belonged to that folder alone.
    func use(_ folder: URL?, madeInside: URL? = nil, setAside: URL? = nil) {
        // A round under way belonged to the folder before.
        turn.next()
        self.folder = folder
        self.madeInside = madeInside
        self.setAside = setAside
        seen = nil
        lastRead = nil
        lastWritten = nil
        lastJoined = nil
        owesTheFolder = false
        unreadableSince = nil
        unreachableSince = nil
        standing = nil
    }

    // MARK: What the round may change

    func show(_ state: State) {
        guard !givenUp else { return }
        self.state = state
    }

    func countArrival() {
        arrivals += 1
    }

    /// Read the folder from the setting again, off the main thread: its
    /// bookmark follows a folder that was renamed or moved.
    /// A folder that is still the same place keeps what was remembered of it.
    func followTheSetting() async {
        guard let setting else { return }
        let current = folder
        let turn = turn.now
        let (found, same) = await queue.run { () -> (URL?, Bool) in
            let found = setting.folder
            return (found, Self.samePlace(found, current))
        }
        // A choice, an answer or a stop made meanwhile has the last word.
        guard !same, turn == self.turn.now else { return }
        use(found, madeInside: madeInside, setAside: setAside)
    }

    /// True if both name the same folder, or neither names one. It can
    /// wait on a disk: called on the round's queue.
    nonisolated static func samePlace(_ one: URL?, _ other: URL?) -> Bool {
        guard let one, let other else { return one == nil && other == nil }
        return one.standardizedFileURL.resolvingSymlinksInPath().path
            == other.standardizedFileURL.resolvingSymlinksInPath().path
    }

    // MARK: What is said

    /// The line for the foot of the sidebar, or nil when there is nothing to say there.
    var attention: String? {
        // A question left waiting, as a trial run's launch may leave one.
        if pending != nil && !isBusy { return line }
        return switch state {
        case .off, .upToDate, .saving, .takingIn: nil
        default: line
        }
    }

    /// The line for the sheet.
    var line: String {
        // While an answer is carried out, the round's own words.
        if pending != nil && !isBusy { return "This folder already holds a Heracles library." }
        return switch state {
        case .off:
            // A folder in use, of which no round has spoken yet.
            folder == nil ? "The library is kept on this Mac only." : LibraryLocationView.looking
        case .upToDate(let date):
            "Up to date. Last saved to the folder at \(date.formatted(date: .omitted, time: .shortened))."
        case .saving:
            "Saving to the folder…"
        case .takingIn:
            "Taking in changes…"
        case .unreachable:
            "The folder can't be reached. Your notes are safe on this Mac and will be saved to the folder when it is back."
        case .newer:
            "The folder's library was written by a newer version of Heracles. Update Heracles on this Mac to carry on sharing it."
        case .different:
            "This folder already holds a Heracles library."
        case .unreadable:
            "The library file in the folder couldn't be read. It has been set aside, and this Mac's library saved in its place."
        case .notJoined:
            "The folder's library couldn't be taken in. Nothing was changed on this Mac or in the folder."
        }
    }
}

/// A serial queue of the round's own, for the calls that touch the folder:
/// they can wait on a disk or a service, and the main thread never does.
final class FolderQueue: Sendable {
    private let queue = DispatchQueue(label: "Heracles.LibraryFolder", qos: .utility)

    func run<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result { try work() }) }
        }
    }

    func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }
}

/// Which use of a folder it is: a count that goes up each time the folder
/// changes. Read from any thread, so that work already on the round's queue
/// sees a stop made on the main thread.
final class FolderTurn: @unchecked Sendable {
    /// Thrown when the folder changed since a round began.
    struct MovedOn: Error {}

    private let lock = NSLock()
    private var count = 0

    var now: Int { lock.withLock { count } }

    func next() { lock.withLock { count += 1 } }

    /// Go on only if the folder is still the one of `turn`.
    func check(_ turn: Int) throws {
        if now != turn { throw MovedOn() }
    }
}

/// Whether the library has changed since the last write, as the store's
/// change feed says. The round's own joins are not changes of this kind.
final class RoundChanges: ChangeObserver, @unchecked Sendable {
    private let lock = NSLock()
    private var changed = false
    private var ignoring = false
    private var told: (@Sendable () -> Void)?

    func onChanges(changes: [Change]) {
        let tell = lock.withLock { () -> (@Sendable () -> Void)? in
            guard !ignoring else { return nil }
            changed = true
            return told
        }
        tell?()
    }

    /// Called, on the thread that made it, after each change of this kind.
    func tell(_ told: (@Sendable () -> Void)?) {
        lock.withLock { self.told = told }
    }

    var any: Bool { lock.withLock { changed } }

    func forget() { lock.withLock { changed = false } }

    /// Changes made while `work` runs are not counted.
    func ignoring<T>(_ work: () throws -> T) rethrows -> T {
        lock.withLock { ignoring = true }
        defer { lock.withLock { ignoring = false } }
        return try work()
    }
}
