import AppKit
import UniformTypeIdentifiers

// The panels the menu's items show beside a topic: the emoji panel for a
// marker, the fields for labels and a link, and the open panel for a
// picture; and what each hands over, which is one step.
extension MindMapController {
    /// Give every topic of `ids` the emoji chosen, beside `rect` of the canvas.
    func showMarkerPicker(adding ids: Set<String>, beside rect: CGRect) {
        let picker = EmojiPickerController(purpose: .text, catalog: emojiCatalog, memory: emojiMemory) { [weak self] emoji in
            guard let self else { return }
            closePanel()
            guard let emoji else { return }
            change { $0.update(ids) { if !$0.markers.contains(emoji) { $0.markers.append(emoji) } } }
        }
        showPanel(picker, rect, canvas)
    }

    /// A click on a topic's marker: the picker, showing that marker, puts
    /// another in its place or takes it away.
    func showMarkerPicker(replacing index: Int, of id: String, beside rect: CGRect) {
        guard let markers = document.topics[id]?.markers, markers.indices.contains(index) else { return }
        let old = markers[index]
        let picker = EmojiPickerController(
            purpose: .text, current: old, canRemove: true, catalog: emojiCatalog, memory: emojiMemory
        ) { [weak self] emoji in
            guard let self else { return }
            closePanel()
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
        showPanel(picker, rect, canvas)
    }

    /// The labels of the first topic selected, with the map's labels
    /// offered beneath.
    func showLabelField() {
        guard let first = selectedTopicsInOrder.first, let frame = layout.frames[first] else { return }
        let used = Set(document.topics.values.flatMap(\.labels))
        let offered = used.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let field = MapLabelField(labels: document.topics[first]?.labels ?? [], offered: offered) { [weak self] text in
            self?.closePanel()
            self?.setLabels(text)
        }
        showPanel(field, frame, canvas)
    }

    /// What the label field hands over: split at commas, trimmed, with no
    /// empties and no repeats, given to every topic selected, as one step.
    func setLabels(_ text: String) {
        let topics = Set(selection.filter { document.topics[$0] != nil })
        guard !topics.isEmpty else { return }
        var labels: [String] = []
        for part in text.split(separator: ",") {
            let label = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if !label.isEmpty, !labels.contains(label) { labels.append(label) }
        }
        change { $0.update(topics) { $0.labels = labels } }
    }

    /// The link of the one topic selected, to change.
    func showLinkField() {
        guard let id = selectedTopic, let frame = layout.frames[id] else { return }
        let field = MapLinkField(address: document.topics[id]?.href ?? "") { [weak self] text in
            guard let self, setLink(text) else { return false }
            closePanel()
            return true
        }
        showPanel(field, frame, canvas)
    }

    /// What the link field hands over, for the one topic selected: a web
    /// or mail address, or a link to a note, as one step; nothing takes the
    /// link away. False for anything else, which sets nothing.
    @discardableResult
    func setLink(_ text: String) -> Bool {
        guard isEditable, let id = selectedTopic else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            change { $0.update([id]) { $0.href = nil } }
            return true
        }
        guard let link = Self.topicLink(trimmed) else { return false }
        change { $0.update([id]) { $0.href = link } }
        return true
    }

    /// A link a topic can carry: an `http`, `https` or `mailto` address; a
    /// domain or a path with a dot in it and no scheme, which is taken to
    /// be `https`; or a link to a note, as Copy Link makes. `nil` for every
    /// other scheme: a script, a file, data, or one nobody knows.
    static func topicLink(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let clean = BlockEditorController.cleanAddress(trimmed), let url = URL(string: clean) else { return nil }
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

    /// Ask for a picture file for the one topic selected.
    func choosePicture() {
        guard let id = selectedTopic else { return }
        choosePictureFile { [weak self] url in
            guard let self, let url, let mime = BlockEditorController.imageType(of: url),
                let data = try? Data(contentsOf: url), data.count <= 64 * 1024 * 1024, document.topics[id] != nil
            else { return }
            select([id])
            setPicture(data, mime: mime)
        }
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
        guard isEditable, let id = selectedTopic,
            let source = host?.editorHost?.editor(askingEditor, storeImage: data, mime: mime)
        else { return }
        let image = JSONValue.object([
            "type": .string("image"), "attrs": .object(["src": .string(source), "alt": .null, "title": .null]),
        ])
        change { $0.update([id]) { $0.image = image } }
    }

    // MARK: Panels

    /// Take away the panel that `showPanel` put up.
    func closePanel() {
        popover?.close()
        popover = nil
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
