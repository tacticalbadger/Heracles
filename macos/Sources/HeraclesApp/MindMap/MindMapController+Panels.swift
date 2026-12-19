import AppKit
import UniformTypeIdentifiers

// The panels the menu's items show beside a topic: the emoji panel for a
// marker, the fields for labels and a link, and the open panel for a
// picture; and what each hands over, which is one step.
//
// A panel acts on the topics it was opened for, fixed then, and on nothing
// else: it is closed with nothing done when one of them goes, when another
// map is shown and when the pane goes. A topic just made and still empty
// when its panel opens lives while the panel is open, with its step kept
// open, so that what the panel gives it is the same step; when the panel
// closes having given it nothing, it goes, as it would at Escape.
extension MindMapController {
    /// The biggest picture file read.
    static let largestPictureFile = 64 * 1024 * 1024
    /// The longest link a topic takes.
    static let longestLink = 2_000

    // MARK: Showing and closing

    /// Show a panel for these topics beside a rectangle of the canvas.
    private func showPanel(_ controller: NSViewController, for targets: Set<String>, beside rect: CGRect) {
        panelTargets = targets
        showPanel(controller, rect, canvas)
    }

    /// Take away the panel that is open, with nothing more done, and settle
    /// a topic just made that waited for it.
    func closePanel() {
        let shown = popover
        popover = nil
        panelTargets = nil
        shown?.close()
        releasePanelTopic()
    }

    /// Whatever is about to change the map or begin a step settles a panel
    /// that is open first: it closes, and a topic held for it that has
    /// nothing goes with its step, so that what comes next is a step of its
    /// own on a history that is as it was. Called from the few places every
    /// route passes through. The popover's own late word that it closed
    /// then finds nothing to do.
    func settlePanel() {
        guard !isApplyingPanel, panelTargets != nil || panelTopic != nil || popover != nil else { return }
        closePanel()
    }

    /// The default popover closed by itself: Escape, or a click elsewhere.
    func popoverDidClose(_ notification: Notification) {
        guard let closed = notification.object as? NSPopover, closed === popover else { return }
        closePanel()
    }

    /// A map changed or read in again: a panel for a topic that has gone
    /// is closed, and does nothing.
    func closePanelIfItsTopicsAreGone() {
        if let held = panelTopic, document.topics[held] == nil {
            panelTopic = nil
            endStep()
        }
        guard let targets = panelTargets, !targets.allSatisfy({ document.topics[$0] != nil }) else { return }
        closePanel()
    }

    /// A panel's topics, while it is still the panel open and every one of
    /// them is still on the map. A panel closed already does nothing.
    private func livePanelTargets(_ targets: Set<String>) -> Set<String>? {
        guard isEditable, !targets.isEmpty, panelTargets == targets, targets.allSatisfy({ document.topics[$0] != nil })
        else { return nil }
        return targets
    }

    /// The caret is in a topic just made, in the step made for it, and it
    /// has nothing yet: the typing ends and the topic is kept, selected,
    /// with its step open until its panel closes. False otherwise, and
    /// nothing is done.
    func holdNewTopicForPanel() -> Bool {
        guard let id = holdNewTopic() else { return false }
        panelTopic = id
        return true
    }

    /// The caret is in a topic just made, in the step made for it, and it
    /// has nothing yet: the typing ends and the topic is kept, selected,
    /// with its step open, for a panel or a note. `nil` otherwise, and
    /// nothing is done.
    func holdNewTopic() -> String? {
        guard let id = typing, typingIsNew, typingOwnsStep, isStepBegun, document.topics[id]?.hasNothing == true
        else { return nil }
        stopTyping()
        select([id])
        return id
    }

    /// The panel closed: the topic that waited for it stays if it was
    /// given something, and goes with its step if not.
    private func releasePanelTopic() {
        guard let id = panelTopic else { return }
        panelTopic = nil
        settleHeldTopic(id)
    }

    /// What a panel or a note held a topic just made for is over: the topic
    /// stays if it was given something, and goes with its step if not. True
    /// when it was taken away.
    @discardableResult
    func settleHeldTopic(_ id: String) -> Bool {
        guard let topic = document.topics[id], topic.hasNothing, isEditable else {
            endStep()
            return false
        }
        var previous: String?
        if let at = layout.order.firstIndex(of: id) {
            previous = at > 0 ? layout.order[at - 1] : topic.parent
        }
        // What was before it is selected only if nothing else has been
        // selected meanwhile.
        let wasAlone = selection == [id]
        if !revertStep() { changeWithinStep { $0.remove([id]) } }
        if wasAlone { select(previous.map { [$0] } ?? []) }
        return true
    }

    /// Change the map for a panel: inside the step of the topic that waited
    /// for it, or as a step of its own.
    private func changeForPanel(_ work: (inout MindMapDocument) -> Void) {
        isApplyingPanel = true
        defer { isApplyingPanel = false }
        if let held = panelTopic, document.topics[held] != nil, isStepBegun {
            changeWithinStep(work)
        } else {
            change(work)
        }
    }

    // MARK: Markers

    /// Give every topic of `ids` the emoji chosen, beside `rect` of the canvas.
    func showMarkerPicker(adding ids: Set<String>, beside rect: CGRect) {
        let picker = EmojiPickerController(purpose: .text, catalog: emojiCatalog, memory: emojiMemory) { [weak self] emoji in
            guard let self else { return }
            if let emoji, let ids = livePanelTargets(ids) {
                changeForPanel { $0.update(ids) { if !$0.markers.contains(emoji) { $0.markers.append(emoji) } } }
            }
            closePanel()
        }
        showPanel(picker, for: ids, beside: rect)
    }

    /// A click on a topic's marker: the picker, showing that marker, puts
    /// another in its place or takes it away.
    func showMarkerPicker(replacing index: Int, of id: String, beside rect: CGRect) {
        guard let markers = document.topics[id]?.markers, markers.indices.contains(index) else { return }
        closePanel()
        let old = markers[index]
        let picker = EmojiPickerController(
            purpose: .text, current: old, canRemove: true, catalog: emojiCatalog, memory: emojiMemory
        ) { [weak self] emoji in
            guard let self else { return }
            if livePanelTargets([id]) != nil {
                change { document in
                    document.update([id]) { topic in
                        // The marker it was shown for, if it is still there.
                        guard topic.markers.indices.contains(index), topic.markers[index] == old else { return }
                        if let emoji, emoji == old || !topic.markers.contains(emoji) {
                            topic.markers[index] = emoji
                        } else {
                            // Removed, or changed to one the topic has already.
                            topic.markers.remove(at: index)
                        }
                    }
                }
            }
            closePanel()
        }
        showPanel(picker, for: [id], beside: rect)
    }

    // MARK: Labels

    /// One topic selected: its labels, which what is handed over replaces.
    /// Several: an empty field, whose labels are added to each topic's own.
    /// The map's labels are offered beneath.
    func showLabelField() {
        let topics = selectedTopicsInOrder
        guard let first = topics.first, let frame = layout.frames[first] else { return }
        let targets = Set(topics)
        let used = Set(document.topics.values.flatMap(\.labels))
        let offered = used.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let shown = targets.count == 1 ? document.topics[first]?.labels ?? [] : []
        let field = MapLabelField(labels: shown, offered: offered) { [weak self] text in
            guard let self else { return }
            if let targets = livePanelTargets(targets) { applyLabels(text, to: targets) }
            closePanel()
        }
        showPanel(field, for: targets, beside: frame)
    }

    /// What the label field hands over, for the topics selected.
    func setLabels(_ text: String) {
        applyLabels(text, to: Set(selection.filter { document.topics[$0] != nil }))
    }

    /// Split at commas, trimmed, with no empties and no repeats, as one
    /// step: for one topic, its labels; for several, added to each one's own.
    private func applyLabels(_ text: String, to topics: Set<String>) {
        guard !topics.isEmpty else { return }
        var labels: [String] = []
        for part in text.split(separator: ",") {
            let label = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if !label.isEmpty, !labels.contains(label) { labels.append(label) }
        }
        let adding = topics.count > 1
        changeForPanel { document in
            document.update(topics) { topic in
                topic.labels = adding ? topic.labels + labels.filter { !topic.labels.contains($0) } : labels
            }
        }
    }

    // MARK: A link

    /// The link of the one topic selected, to change.
    func showLinkField() {
        guard let id = selectedTopic, let frame = layout.frames[id] else { return }
        let field = MapLinkField(address: document.topics[id]?.href ?? "") { [weak self] text in
            guard let self else { return false }
            guard livePanelTargets([id]) != nil else {
                closePanel()
                return true
            }
            guard applyLink(text, to: id) else { return false }
            closePanel()
            return true
        }
        showPanel(field, for: [id], beside: frame)
    }

    /// What the link field hands over, for the one topic selected. False
    /// for what is no link, which sets nothing.
    @discardableResult
    func setLink(_ text: String) -> Bool {
        guard isEditable, let id = selectedTopic else { return false }
        return applyLink(text, to: id)
    }

    /// A web or mail address, or a link to a note, as one step; nothing
    /// takes the link away. False for anything else, which sets nothing.
    private func applyLink(_ text: String, to id: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            changeForPanel { $0.update([id]) { $0.href = nil } }
            return true
        }
        guard let link = Self.topicLink(trimmed) else { return false }
        changeForPanel { $0.update([id]) { $0.href = link } }
        return true
    }

    /// A link a topic can carry: an `http`, `https` or `mailto` address; a
    /// domain or a path with a dot in it and no scheme, which is taken to
    /// be `https`; or a link to a note, as Copy Link makes. `nil` for every
    /// other scheme, a script, a file, data or one nobody knows, and for a
    /// link longer than any address a person types.
    static func topicLink(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= longestLink, let clean = BlockEditorController.cleanAddress(trimmed), clean.count <= longestLink,
            let url = URL(string: clean)
        else { return nil }
        // `https://` was put before it: only for what looks like a domain.
        if clean != trimmed { return trimmed.contains(".") && url.host?.isEmpty == false ? clean : nil }
        switch url.scheme?.lowercased() {
        case "http", "https":
            return url.host?.isEmpty == false ? clean : nil
        case "mailto":
            return clean.count > "mailto:".count ? clean : nil
        case AppLink.scheme:
            return AppLink(url) != nil ? clean : nil
        default:
            return nil
        }
    }

    // MARK: A picture

    /// Ask for a picture file for the one topic selected. The open panel is
    /// this topic's panel while it is up.
    func choosePicture() {
        guard let id = selectedTopic else { return }
        panelTargets = [id]
        choosePictureFile { [weak self] url in
            guard let self else { return }
            if let url, livePanelTargets([id]) != nil, let (data, mime) = Self.pictureFile(at: url) {
                applyPicture(data, mime: mime, to: id)
            }
            closePanel()
        }
    }

    /// A picture file's bytes and kind, when it is a picture no bigger
    /// than the largest read. Its size is asked before it is read.
    static func pictureFile(at url: URL) -> (Data, String)? {
        guard let mime = BlockEditorController.imageType(of: url),
            let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= largestPictureFile,
            let data = try? Data(contentsOf: url), data.count <= largestPictureFile
        else { return nil }
        return (data, mime)
    }

    func runPictureOpenPanel(_ done: @escaping @MainActor (URL?) -> Void) {
        let panel = NSOpenPanel()
        panel.title = "Choose a Picture"
        panel.prompt = "Choose"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = ["png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "tif", "bmp"]
            .compactMap { UTType(filenameExtension: $0) }
        guard let window = canvas.window else {
            done(panel.runModal() == .OK ? panel.url : nil)
            return
        }
        panel.beginSheetModal(for: window) { response in
            MainActor.assumeIsolated { done(response == .OK ? panel.url : nil) }
        }
    }

    /// Store a picture through the app, as a page's picture is stored, and
    /// make it the one topic selected's, as one step. It is loaded for
    /// drawing as every picture is, and the map laid out again when it comes.
    func setPicture(_ data: Data, mime: String) {
        guard isEditable, let id = selectedTopic else { return }
        applyPicture(data, mime: mime, to: id)
    }

    private func applyPicture(_ data: Data, mime: String, to id: String) {
        guard let source = host?.editorHost?.editor(askingEditor, storeImage: data, mime: mime) else { return }
        let image = JSONValue.object([
            "type": .string("image"), "attrs": .object(["src": .string(source), "alt": .null, "title": .null]),
        ])
        changeForPanel { $0.update([id]) { $0.image = image } }
    }
}

/// The field Label… shows: the topic's labels with commas between them,
/// and the map's labels offered beneath as buttons that add to it.
final class MapLabelField: NSViewController {
    let field = NSTextField()
    /// The labels used anywhere on the map, sorted, once each.
    let offered: [String]
    private let done: (String) -> Void

    init(labels: [String], offered: [String], done: @escaping (String) -> Void) {
        self.offered = offered
        self.done = done
        super.init(nibName: nil, bundle: nil)
        field.stringValue = labels.joined(separator: ", ")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        let width: CGFloat = 300
        field.placeholderString = "Labels, with commas between them"
        field.target = self
        field.action = #selector(returnPressed)
        // The buttons are laid in rows, as many to a row as fit.
        var buttons: [NSButton] = []
        var x: CGFloat = 10
        var row = 0
        for label in offered {
            let button = NSButton(title: label, target: self, action: #selector(offerButton(_:)))
            button.bezelStyle = .inline
            button.controlSize = .small
            button.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            button.sizeToFit()
            let size = NSSize(width: min(button.frame.width, width - 20), height: 20)
            if x + size.width > width - 10, x > 10 {
                x = 10
                row += 1
            }
            button.frame = NSRect(origin: NSPoint(x: x, y: CGFloat(row) * 26), size: size)
            buttons.append(button)
            x += size.width + 6
        }
        let rowsHeight = offered.isEmpty ? 0 : CGFloat(row + 1) * 26
        let height = 10 + 22 + (offered.isEmpty ? 10 : 10 + rowsHeight)
        let box = FlippedView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        field.frame = NSRect(x: 10, y: 10, width: width - 20, height: 22)
        box.addSubview(field)
        for button in buttons {
            button.frame.origin.y += 42
            box.addSubview(button)
        }
        view = box
        preferredContentSize = box.frame.size
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(field)
    }

    /// Hand the text over, as Return does.
    func commit() { done(field.stringValue) }

    /// Add one of the map's labels to what the field holds, once.
    func offer(_ label: String) {
        var labels = field.stringValue.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !labels.contains(label) { labels.append(label) }
        field.stringValue = labels.joined(separator: ", ")
    }

    @objc private func returnPressed() { commit() }
    @objc private func offerButton(_ sender: NSButton) { offer(sender.title) }
}

/// The field Link… shows: the topic's link, to change or take away.
final class MapLinkField: NSViewController {
    let field = NSTextField()
    private let address: String
    /// Given the text; false when it is no link, and the field stays.
    private let done: (String) -> Bool

    init(address: String, done: @escaping (String) -> Bool) {
        self.address = address
        self.done = done
        super.init(nibName: nil, bundle: nil)
        field.stringValue = address
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        field.placeholderString = "A web address, or a link copied with Copy Link"
        field.target = self
        field.action = #selector(returnPressed)
        field.frame = NSRect(x: 10, y: 10, width: 260, height: 22)
        let remove = NSButton(title: "Remove", target: self, action: #selector(removeLink))
        remove.controlSize = .small
        remove.isEnabled = !address.isEmpty
        remove.frame = NSRect(x: 276, y: 9, width: 70, height: 24)
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 356, height: 42))
        box.addSubview(field)
        box.addSubview(remove)
        view = box
        preferredContentSize = box.frame.size
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(field)
    }

    /// Hand the text over, as Return does. A text that is no link sets
    /// nothing, and is selected for another try.
    @discardableResult
    func commit() -> Bool {
        guard done(field.stringValue) else {
            if let editor = field.currentEditor() {
                editor.selectAll(nil)
            } else {
                field.selectText(nil)
            }
            return false
        }
        return true
    }

    @objc private func returnPressed() { commit() }
    @objc private func removeLink() { _ = done("") }
}

/// A view that counts from its top, for a panel laid out from there.
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
