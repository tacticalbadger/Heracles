import AppKit
import Foundation
import HeraclesCore

/// Two real copies of the app on one library folder, run by
/// `macos/folder-check.sh`. Each copy is started with
/// `--folder-check <role> <turns>`: its role, `a` or `b`, and the throwaway
/// folder the two take turns through. The data folders and the library
/// folder are inside it too.
///
/// Each copy works the app's own model, as the views do, and waits for
/// what the other did to arrive by the app's own rounds. A step that does
/// not come about within a minute is said, with what was seen, and the
/// copy ends with 1. A third start, with the role `check`, opens B's
/// library once B has quit, with no folder, and checks what B left.
@MainActor
public enum FolderCheck {
    // Read off the main actor too, where a run decides what it may do.
    public nonisolated static let argument = "--folder-check"

    /// How long one step may take to come about.
    static let limit: Duration = .seconds(60)
    /// How long a copy waits for the other's turn. The other has its own
    /// limit for each step, and says when it fails: this is only a backstop.
    static let turnLimit: Duration = .seconds(240)

    /// The role and the folder of turns the arguments give, or nil.
    public nonisolated static func given(_ arguments: [String]) -> (role: String, turns: URL)? {
        guard let flag = arguments.firstIndex(of: argument), arguments.count > flag + 2 else { return nil }
        return (arguments[flag + 1], URL(fileURLWithPath: arguments[flag + 2], isDirectory: true).standardizedFileURL)
    }

    /// Why this run must not be a folder check, or `nil` if it may be one.
    /// The check makes and deletes notes and quits the app: run as the
    /// everyday app it would do that to the person's library and folder.
    public nonisolated static func refusal(
        arguments: [String], environment: [String: String], bundleIdentifier: String?
    ) -> String? {
        guard let (role, turns) = given(arguments), ["a", "b", "check"].contains(role) else {
            return "the folder check is started as --folder-check a|b|check <folder of turns>: use macos/folder-check.sh"
        }
        let dataDir = environment["HERACLES_DATA_DIR"] ?? ""
        if dataDir.isEmpty {
            return "the folder check needs a library of its own: set HERACLES_DATA_DIR to a throwaway folder"
        }
        guard let bundleIdentifier, bundleIdentifier.hasPrefix(GitHubPolicy.everydayIdentifier + "."),
            bundleIdentifier.count > GitHubPolicy.everydayIdentifier.count + 1
        else {
            return "the folder check runs in a copy of the app with an identifier of its own: use macos/folder-check.sh"
        }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: turns.path, isDirectory: &isFolder), isFolder.boolValue else {
            return "the folder of turns \(turns.path) is not there"
        }
        // Everything the check touches is inside its own throwaway folder.
        // Both sides are compared with their symbolic links resolved, so a
        // link inside the folder cannot lead the check to a folder outside it.
        let turnsPath = turns.resolvingSymlinksInPath().path
        let inside = { (path: String) in
            URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
                .hasPrefix(turnsPath + "/")
        }
        guard inside(dataDir) else { return "HERACLES_DATA_DIR is not inside the folder of turns" }
        let folder = environment["HERACLES_LIBRARY_FOLDER"] ?? ""
        if role == "check" {
            guard folder.isEmpty else { return "the check of a library after quitting uses no folder" }
        } else {
            guard !folder.isEmpty, inside(folder) else {
                return "HERACLES_LIBRARY_FOLDER must name a folder inside the folder of turns"
            }
        }
        return nil
    }

    /// Run this copy's part, and end. A and the check end with 0 when they
    /// pass; B, once it has passed, quits by the app's own path. Whichever
    /// fails ends with 1.
    static func run(_ model: AppModel) async {
        guard let (role, turns) = given(CommandLine.arguments) else { exit(1) }
        let check = Check(role: role, turns: turns, model: model)
        do {
            switch role {
            case "a": try await check.asA()
            case "b":
                try await check.asB()
                return
            default: try await check.afterQuitting()
            }
            exit(0)
        } catch let failure as StepFailed {
            let waited = failure.waited.isEmpty ? "" : "waited \(failure.waited) for "
            check.say("FAIL: step \(failure.step) (copy \(role)): \(waited)\(failure.what); saw \(failure.saw)")
            check.say("the folder's state here: \(model.libraryFolder?.line ?? "no folder")")
        } catch {
            check.say("FAIL: copy \(role): \(error)")
        }
        try? Data().write(to: turns.appendingPathComponent("\(role).failed"))
        exit(1)
    }
}

/// A step that did not come about.
private struct StepFailed: Error {
    var step: String
    var what: String
    var waited: String
    var saw: String
}

/// One copy's part, and what it needs to take turns.
@MainActor
private struct Check {
    let role: String
    let turns: URL
    let model: AppModel
    let began = ContinuousClock.now

    var other: String { role == "a" ? "b" : "a" }
    var store: Store { model.store }

    // MARK: Saying and taking turns

    /// A line of this copy's log, with the seconds since it started.
    func say(_ line: String) {
        let seconds = (ContinuousClock.now - began).components.seconds
        let text = String(format: "[%@ %4llds] %@\n", role, seconds, line)
        FileHandle.standardOutput.write(Data(text.utf8))
    }

    private func file(_ name: String) -> URL { turns.appendingPathComponent(name) }

    /// Say that this copy is at `name`, for the other to see.
    func mark(_ name: String) throws {
        try Data().write(to: file("\(role).\(name)"))
    }

    /// Wait for the other copy to be at `name`. If it says it failed, this
    /// one stops at once.
    func waitForOther(_ name: String, step: String) async throws {
        let wanted = file("\(other).\(name)")
        try await until(step, "copy \(other) to reach \(other).\(name)", limit: FolderCheck.turnLimit, seen: {
            FileManager.default.fileExists(atPath: file("\(other).failed").path) ? "copy \(other) failed" : "not yet"
        }) {
            FileManager.default.fileExists(atPath: wanted.path)
                || FileManager.default.fileExists(atPath: file("\(other).failed").path)
        }
        if FileManager.default.fileExists(atPath: file("\(other).failed").path) {
            throw StepFailed(step: step, what: "copy \(other) to reach \(other).\(name)", waited: "", saw: "copy \(other) failed")
        }
    }

    /// The signal of a step: B says it is ready, A then makes `go.<step>`,
    /// and both act as soon as they see it.
    func signal(_ step: String) async throws {
        if role == "b" {
            try mark("\(step).ready")
        } else {
            try await waitForOther("\(step).ready", step: step)
            try Data().write(to: file("go.\(step)"))
        }
        try await until(step, "go.\(step)", limit: FolderCheck.turnLimit, seen: { "no signal" }) {
            FileManager.default.fileExists(atPath: file("go.\(step)").path)
        }
    }

    /// Wait until `condition` holds, for at most `limit`. Throws what was
    /// seen if it does not.
    func until(
        _ step: String, _ what: String, limit: Duration = FolderCheck.limit, seen: () -> String,
        _ condition: () -> Bool
    ) async throws {
        let start = ContinuousClock.now
        let deadline = start + limit
        while !condition() {
            guard ContinuousClock.now < deadline else {
                throw StepFailed(step: step, what: what, waited: "\(limit)", saw: seen())
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// Run one step: say it, do it, say how long it took.
    func step(_ name: String, _ words: String, _ work: () async throws -> Void) async throws {
        let start = ContinuousClock.now
        say("step \(name): \(words)")
        try await work()
        let took = ContinuousClock.now - start
        let seconds = Double(took.components.seconds) + Double(took.components.attoseconds) / 1e18
        say(String(format: "step %@ passed in %.1f s", name, seconds))
    }

    // MARK: What a copy reads of its library

    /// The notes of the library, trashed or not.
    func notes() -> [Note] { (try? store.listNotes()) ?? [] }

    func notes(titled title: String) -> [Note] { notes().filter { $0.title == title && !$0.trashed } }

    func text(of id: String) -> String { model.document(for: id)?.content ?? "" }

    /// The one notebook both copies share.
    func notebook() throws -> Note {
        guard let notebook = model.library.notebooks.first?.note else {
            throw StepFailed(step: "0", what: "a notebook", waited: "", saw: "none")
        }
        return notebook
    }

    /// Save a page's text as its editor does: from the revision it holds.
    func write(_ text: String, to id: String, step: String) throws {
        let revision = model.document(for: id)?.revision ?? 0
        guard model.saveDocument(id, content: paragraph(text), origin: "folder-check", basedOn: revision) != nil else {
            throw StepFailed(step: step, what: "a save of \(id)", waited: "", saw: model.lastError ?? "it failed")
        }
    }

    func titles() -> String {
        notes().filter { $0.kind != .githubBoard }.map { $0.trashed ? "\($0.title) (in the trash)" : $0.title }
            .sorted().joined(separator: ", ")
    }

    /// Up to date with the folder, as the sheet says it.
    func upToDate() -> Bool {
        guard let sync = model.libraryFolder, sync.pending == nil else { return false }
        if case .upToDate = sync.state { return true }
        return false
    }

    // MARK: The steps

    func launched() async throws {
        try await step("0", "the copy has its folder") {
            try await until("0", "the folder to be in use and up to date", seen: { model.libraryFolder?.line ?? "no folder" }) {
                upToDate()
            }
        }
        try mark("0.done")
    }

    func asA() async throws {
        try await launched()
        let notebook = try notebook()
        try await waitForOther("0.done", step: "1")

        // 1. A page made here arrives there by itself.
        let page = try require(model.createNote(.page, in: notebook.id, title: "Garden plan"), "1")
        try await step("1", "A makes a page \"Garden plan\" with text") {
            try write("Beans by the fence", to: page.id, step: "1")
        }
        try mark("1.done")

        // 2. B's edit arrives here.
        try await waitForOther("2.done", step: "2")
        try await step("2", "A waits for B's text") {
            try await until("2", "B's text in \"Garden plan\"", seen: { text(of: page.id) }) {
                text(of: page.id).contains("peas")
            }
        }
        try mark("2.done")

        // 3. Both edit it at once.
        try await signal("3")
        try await step("3", "A edits \"Garden plan\" as B does") {
            try write("Beans and peas by the fence, and onions", to: page.id, step: "3")
            try await bothEdited()
        }
        try mark("3.done")

        // 4. A list made here; one task ticked on each Mac.
        try await waitForOther("3.done", step: "4")
        let list = try require(model.createNote(.todoList, in: notebook.id, title: "Seeds to buy"), "4")
        let column = try require(model.columns(of: list.id).first, "4")
        model.addCard(to: list.id, column: column.id, titled: "Broad beans")
        model.addCard(to: list.id, column: column.id, titled: "Sweet peas")
        try mark("4.made")
        try await signal("4")
        try await step("4", "A ticks \"Sweet peas\" while B ticks \"Broad beans\"") {
            let peas = try require(model.tasks(of: list.id).first { $0.title == "Sweet peas" }, "4")
            model.setCompleted(peas.id, true)
            try await bothTicked()
        }
        try mark("4.done")

        // 5. A section deleted here while its page is edited there.
        try await waitForOther("4.done", step: "5")
        let section = try require(model.createNote(.section, in: notebook.id, title: "Spring"), "5")
        let sowing = try require(model.createNote(.page, in: section.id, title: "Sowing"), "5")
        try write("Sow under glass", to: sowing.id, step: "5")
        try mark("5.made")
        try await signal("5")
        try await step("5", "A deletes the section \"Spring\" for good while B edits a page in it") {
            // As the sidebar does it: to the trash, then deleted for good.
            model.trash(section.id)
            model.delete(section.id)
            try await sectionBack(section.id, sowing.id)
        }
        try mark("5.done")

        // 6. A picture stored here arrives there.
        try await waitForOther("5.done", step: "6")
        try await step("6", "A stores a picture in a page") {
            let picture = try require(model.attempt { try store.storeImage(bytes: picturePNG(), mime: "image/png") }, "6")
            let photo = try require(model.createNote(.page, in: notebook.id, title: "Garden photo"), "6")
            let revision = model.document(for: photo.id)?.revision ?? 0
            let content =
                #"{"type":"doc","content":[{"type":"image","attrs":{"blockId":"i1","src":"\#(picture.url)","alt":"The beds","title":null}}]}"#
            guard model.saveDocument(photo.id, content: content, origin: "folder-check", basedOn: revision) != nil else {
                throw StepFailed(step: "6", what: "the picture's page to be saved", waited: "", saw: model.lastError ?? "")
            }
        }
        try mark("6.done")

        // 7. B quits with a page just made; it arrives here.
        try await waitForOther("7.quitting", step: "7")
        try await step("7", "A waits for the page B made as it quit") {
            try await until("7", "the page \"Made as B quit\"", seen: titles) {
                !notes(titled: "Made as B quit").isEmpty
            }
        }
        try checkDatabase()
        try mark("7.done")
        say("COPY A PASSED")
    }

    func asB() async throws {
        try await launched()
        let notebook = try notebook()

        // 1. A's page arrives by itself.
        try await waitForOther("1.done", step: "1")
        var pageID = ""
        try await step("1", "B waits for A's page") {
            try await until("1", "\"Garden plan\" holding A's text", seen: titles) {
                guard let page = notes(titled: "Garden plan").first, text(of: page.id).contains("Beans") else { return false }
                pageID = page.id
                return true
            }
        }
        try mark("1.done")

        // 2. B edits it.
        try await step("2", "B edits \"Garden plan\"") {
            try write("Beans and peas by the fence", to: pageID, step: "2")
        }
        try mark("2.done")

        // 3. Both edit it at once.
        try await waitForOther("2.done", step: "3")
        try await signal("3")
        try await step("3", "B edits \"Garden plan\" as A does") {
            try write("Beans and peas by the fence, and leeks", to: pageID, step: "3")
            try await bothEdited()
        }
        try mark("3.done")

        // 4. A's list arrives; one task ticked on each Mac.
        try await waitForOther("4.made", step: "4")
        var listID = ""
        try await until("4", "the list \"Seeds to buy\" with its two tasks", seen: titles) {
            guard let list = notes(titled: "Seeds to buy").first else { return false }
            listID = list.id
            return model.tasks(of: list.id).count == 2
        }
        try await signal("4")
        try await step("4", "B ticks \"Broad beans\" while A ticks \"Sweet peas\"") {
            let beans = try require(model.tasks(of: listID).first { $0.title == "Broad beans" }, "4")
            model.setCompleted(beans.id, true)
            try await bothTicked()
        }
        try mark("4.done")

        // 5. A section deleted there while its page is edited here.
        try await waitForOther("5.made", step: "5")
        var sectionID = ""
        var sowingID = ""
        try await until("5", "the section \"Spring\" holding \"Sowing\"", seen: titles) {
            guard let section = notes(titled: "Spring").first,
                let sowing = notes(titled: "Sowing").first(where: { $0.parentId == section.id }),
                text(of: sowing.id).contains("glass")
            else { return false }
            (sectionID, sowingID) = (section.id, sowing.id)
            return true
        }
        try await signal("5")
        try await step("5", "B edits \"Sowing\" while A deletes its section for good") {
            try write("Sow under glass in March", to: sowingID, step: "5")
            // B's own edit holds the page at once: what counts is that it
            // stays so once A's delete has come in. A says when it has the
            // section back with nothing more to write.
            try await waitForOther("5.done", step: "5")
            try await sectionBack(sectionID, sowingID)
        }
        try mark("5.done")

        // 6. A's picture arrives.
        try await waitForOther("6.done", step: "6")
        try await step("6", "B waits until the picture's file is here") {
            try await until("6", "imagePath to give a file for the picture in \"Garden photo\"", seen: pictureSeen) {
                pictureFile() != nil
            }
        }
        try mark("6.done")

        // 7. B quits by the app's own path, with a page made in the same
        // turn of the run loop. Not from inside this task: AppKit waits for
        // the quit in a run loop of its own, and the task's queue would not
        // be served while this task held it.
        say("COPY B PASSED")
        try mark("7.quitting")
        say("step 7: B makes a page and quits in the same turn of the run loop")
        RunLoop.main.perform {
            MainActor.assumeIsolated {
                _ = model.createNote(.page, in: notebook.id, title: "Made as B quit")
                NSApp.terminate(nil)
            }
        }
    }

    /// Started on B's library once B has quit, with no folder: the page B
    /// made as it quit is there, and the database is whole.
    func afterQuitting() async throws {
        try await step("7", "B's library, opened again after B quit, holds the page made as it quit") {
            guard !notes(titled: "Made as B quit").isEmpty else {
                throw StepFailed(step: "7", what: "the page \"Made as B quit\" in B's library", waited: "", saw: titles())
            }
        }
        try checkDatabase()
        say("COPY B AFTER QUITTING PASSED")
    }

    // MARK: What both wait for

    /// Two notes: "Garden plan" and "Garden plan (from …)", holding both
    /// texts between them.
    func bothEdited() async throws {
        let plans = { notes().filter { !$0.trashed && $0.title.hasPrefix("Garden plan") } }
        try await until("3", "\"Garden plan\" and \"Garden plan (from …)\" holding onions and leeks", seen: {
            plans().map { "\($0.title): \(text(of: $0.id).count) bytes" }.joined(separator: "; ")
        }) {
            let found = plans()
            guard found.count == 2, found.contains(where: { $0.title == "Garden plan" }),
                found.contains(where: { $0.title.hasPrefix("Garden plan (from ") })
            else { return false }
            let texts = found.map { text(of: $0.id) }.joined()
            return texts.contains("onions") && texts.contains("leeks")
        }
    }

    /// One list, and both of its tasks ticked.
    func bothTicked() async throws {
        let lists = { notes().filter { $0.kind == .todoList && !$0.trashed } }
        try await until("4", "one list with both tasks ticked", seen: {
            lists().map { list in
                "\(list.title): " + model.tasks(of: list.id).map { "\($0.title) \($0.completed ? "ticked" : "not ticked")" }
                    .joined(separator: ", ")
            }.joined(separator: "; ")
        }) {
            let found = lists()
            guard found.count == 1 else { return false }
            let tasks = model.tasks(of: found[0].id)
            return tasks.count == 2 && tasks.allSatisfy(\.completed)
        }
    }

    /// The section back, out of the trash, holding the page with B's text,
    /// and this copy in step with the folder.
    func sectionBack(_ sectionID: String, _ pageID: String) async throws {
        try await until("5", "the section \"Spring\" back, holding \"Sowing\" with B's text, in step with the folder", seen: {
            let section = model.library.note(sectionID)
            let page = model.library.note(pageID)
            return "section \(section.map { $0.trashed ? "in the trash" : "there" } ?? "gone"), page "
                + (page.map { "\($0.parentId == sectionID ? "in it" : "elsewhere"): \(text(of: $0.id))" } ?? "gone")
                + (settled() ? ", in step" : ", not in step with the folder")
        }) {
            guard let section = model.library.note(sectionID), !section.trashed,
                let page = model.library.note(pageID), page.parentId == sectionID, !page.trashed,
                text(of: pageID).contains("March")
            else { return false }
            return settled()
        }
    }

    /// True when this copy is up to date with nothing left to write, and
    /// the folder's file is the one it last wrote or last took in.
    func settled() -> Bool {
        guard let sync = model.libraryFolder, case .upToDate = sync.state, !sync.owesTheFolder, !sync.changes.any,
            let id = folderFileID()
        else { return false }
        return id == sync.lastWritten || id == sync.lastJoined
    }

    /// The id of the folder's library file, read from a copy of it in the
    /// folder of turns: nothing opens the folder's own.
    func folderFileID() -> String? {
        guard let folder = model.libraryFolder?.folder else { return nil }
        let copy = turns.appendingPathComponent("\(role)-reading.heracles")
        try? FileManager.default.removeItem(at: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        guard (try? FileManager.default.copyItem(at: folder.appendingPathComponent("library.heracles"), to: copy)) != nil
        else { return nil }
        return folderInspect(path: copy.path).fileId
    }

    /// The file of the picture in "Garden photo", once it is here.
    func pictureFile() -> String? {
        guard let page = notes(titled: "Garden photo").first, let source = pictureSource(page.id),
            let path = try? store.imagePath(hashOrUrl: source), FileManager.default.fileExists(atPath: path)
        else { return nil }
        return path
    }

    func pictureSeen() -> String {
        guard let page = notes(titled: "Garden photo").first else { return "no page \"Garden photo\"" }
        guard let source = pictureSource(page.id) else { return "the page, without a picture in it" }
        return "the page and its picture \(source), but no file for it"
    }

    /// What the picture in a page's text names.
    func pictureSource(_ id: String) -> String? {
        let content = text(of: id)
        guard let range = content.range(of: #""src":"[^"]+""#, options: .regularExpression) else { return nil }
        return String(content[range].dropFirst(7).dropLast())
    }

    /// The core's own look at the database: whole, and nothing in it
    /// naming what is not there.
    func checkDatabase() throws {
        let found = try store.folderCheckDatabase()
        guard found.isEmpty else {
            throw StepFailed(
                step: "end", what: "integrity_check and foreign_key_check to find nothing", waited: "",
                saw: found.joined(separator: "; "))
        }
        say("the database is whole: integrity_check and foreign_key_check find nothing")
    }

    func require<T>(_ value: T?, _ step: String) throws -> T {
        guard let value else {
            throw StepFailed(step: step, what: "an action to succeed", waited: "", saw: model.lastError ?? "nothing")
        }
        return value
    }
}

/// A document of one paragraph.
private func paragraph(_ text: String) -> String {
    let encoded = (try? JSONEncoder().encode(text)).map { String(decoding: $0, as: UTF8.self) } ?? #""""#
    return #"{"type":"doc","content":[{"type":"paragraph","attrs":{"blockId":"p1"},"content":[{"type":"text","text":"#
        + encoded + "}]}]}"
}

/// A small picture, drawn for the check.
@MainActor
private func picturePNG() -> Data {
    let image = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { rect in
        NSColor.systemGreen.setFill()
        rect.fill()
        return true
    }
    guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
        let png = bitmap.representation(using: .png, properties: [:])
    else { return Data() }
    return png
}
