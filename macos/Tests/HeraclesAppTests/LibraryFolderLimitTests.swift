import AppKit
import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// How much of the main thread a round with nothing to do takes, with a
/// library of some size: 2,000 pages of about 2 KB in 20 sections, and 10
/// lists of 20 tasks, as the core's own measurement (core/tests/folder_size.rs)
/// makes it. The design's limit is 20 ms.
///
/// It is measured as the longest stretch the main actor is held during the
/// round: a timer on the main run loop fires every millisecond and records
/// the gaps between its firings, and the longest gap is the number. Each
/// round's number is taken, and the best of five is the one judged, so that
/// other work on the machine counts as little as it can.
///
/// It runs only when asked for, with HERACLES_MEASURE=1, because in the
/// ordinary suite other suites hold the main thread at the same time and
/// the number would say more about them than about the round. Run it built
/// for release to see what the app does:
/// `HERACLES_MEASURE=1 swift test -c release -Xswiftc -enable-testing --package-path macos --filter LibraryFolderLimitTests`.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["HERACLES_MEASURE"] == "1"))
struct LibraryFolderLimitTests {
    private static let sections = 20
    private static let pagesPerSection = 100
    private static let lists = 10
    private static let tasksPerList = 20
    private static let runs = 5
    private static let limit = 20.0

    /// Words a page is made of, so that no two pages say the same.
    private static let words = [
        "harbour", "lantern", "orchard", "granite", "meadow", "copper", "willow", "ember", "quarry", "thistle", "saffron",
        "beacon", "hollow", "juniper", "cobalt", "marsh",
    ]

    /// A paragraph of about 2 KB, different for each page.
    private func aboutTwoKilobytes(_ page: Int) -> String {
        var text = "Page \(page)."
        var word = page * 7
        while text.utf8.count < 2000 {
            text += " " + Self.words[word % Self.words.count]
            word = (word * 5 + 1) % 1_000_003
        }
        return text
    }

    /// The library, made in the Mac's own store.
    private func fill(_ mac: TestMac) throws {
        let store = mac.store
        var number = 0
        for section in 0..<Self.sections {
            let made = try store.createNote(new: NewNote(kind: .section, title: "Section \(section + 1)"))
            for _ in 0..<Self.pagesPerSection {
                number += 1
                _ = try store.createNote(
                    new: NewNote(
                        kind: .page, parentId: made.id, title: "Page \(number)",
                        content: paragraphDocument(aboutTwoKilobytes(number))))
            }
        }
        for list in 0..<Self.lists {
            let made = try store.createNote(new: NewNote(kind: .todoList, title: "List \(list + 1)"))
            let column = try store.listColumns(todoListId: made.id)[0]
            for task in 0..<Self.tasksPerList {
                _ = try store.createTask(new: NewTask(todoListId: made.id, columnId: column.id, title: "Task \(task + 1)"))
            }
        }
    }

    /// The longest gap, in milliseconds, between firings of a timer on the
    /// main run loop while `work` runs.
    private func longestHold(during work: () async -> Void) async -> (milliseconds: Double, firings: Int) {
        let gaps = Gaps()
        let timer = Timer(timeInterval: 0.001, repeats: true) { _ in
            MainActor.assumeIsolated { gaps.fired() }
        }
        RunLoop.main.add(timer, forMode: .common)
        defer { timer.invalidate() }
        gaps.fired()
        await work()
        gaps.fired()
        return (gaps.longest * 1_000, gaps.firings - 2)
    }

    @Test func aRoundWithNothingToDoHoldsTheMainThreadUnderTwentyMilliseconds() async throws {
        let place = TestPlace()
        let folder = try place.folder("Library")
        let a = try place.mac(Device(hardware: "mac-a", name: "Study MacBook"), folder: folder)
        let clock = ContinuousClock()
        let made = clock.now
        try fill(a)
        let filling = clock.now - made

        // The first round writes the library to the folder, and the next
        // two let whatever that stirred settle. None of them is measured.
        let first = clock.now
        await a.sync.round()
        let writing = clock.now - first
        await a.sync.round()
        await a.sync.round()
        let file = folder.appendingPathComponent("library.heracles")
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
        #expect(size > 0)

        var holds: [Double] = []
        var firings: [Int] = []
        var walls: [Duration] = []
        let roundsBefore = a.sync.roundsRun
        for _ in 0..<Self.runs {
            let start = clock.now
            let hold = await longestHold { await a.sync.round() }
            walls.append(clock.now - start)
            holds.append(hold.milliseconds)
            firings.append(hold.firings)
        }
        let best = holds.min() ?? .infinity
        let upToDate: Bool = if case .upToDate = a.sync.state { true } else { false }

        print(
            """
            LibraryFolderLimitTests: a round with nothing to do, \(Self.sections * Self.pagesPerSection) pages in \
            \(Self.sections) sections, \(Self.lists) lists of \(Self.tasksPerList) tasks
              making the library: \(filling); the first round, writing \(size / 1024) KB: \(writing)
              longest hold of the main thread, each of \(Self.runs) rounds: \
            \(holds.map { String(format: "%.1f ms", $0) }.joined(separator: ", "))
              each round from start to end: \(walls.map { "\($0)" }.joined(separator: ", "))
              the timer's firings in each: \(firings.map(String.init).joined(separator: ", "))
              best of \(Self.runs): \(String(format: "%.1f ms", best)) (limit \(Self.limit) ms)
            """)

        #expect(a.sync.roundsRun == roundsBefore + Self.runs, "each round measured was one round")
        #expect(upToDate)
        // A timer that never fired would make the whole round one gap.
        #expect(firings.allSatisfy { $0 > 0 }, "the timer fired during every round")
        #expect(best < Self.limit, "the main thread was held \(best) ms, best of \(Self.runs)")
    }
}

/// The gaps between a timer's firings, on the main actor.
@MainActor
private final class Gaps {
    private var last: TimeInterval?
    private(set) var longest: TimeInterval = 0
    private(set) var firings = 0

    func fired() {
        firings += 1
        let now = ProcessInfo.processInfo.systemUptime
        if let last { longest = max(longest, now - last) }
        last = now
    }
}
