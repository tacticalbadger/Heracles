import AppKit

/// A topic's parts, each a rectangle from the topic's own top left.
struct TopicBox: Equatable {
    var size: CGSize
    /// The word "Summary" before a summary's title, in the outline.
    var summaryTag: CGRect?
    var picture: CGRect?
    var checkbox: CGRect?
    var markers: [CGRect] = []
    var text: CGRect
    var noteSign: CGRect?
    var linkSign: CGRect?
    var labels: [CGRect] = []
}

/// Measures topics: what each one's title says, and where its parts go.
///
/// A box is worked out from everything that shows in it and remembered by
/// all of that, so that changing one topic measures that topic alone, and
/// laying a map out again after a change costs one measurement and not one
/// for every topic. The text is measured by the engine that draws it, so a
/// title wraps the same when measured and when drawn.
@MainActor
final class TopicMeasurer {
    /// What a topic that stands for a note shows: the note's name and icon. `nil` for a note that is gone.
    var noteNamed: (String) -> (title: String, icon: String?)? = { _ in nil }
    /// Lays out and draws every title. The canvas draws with this one too.
    let text = CellTextLayout()
    /// Boxes worked out and not remembered.
    private(set) var measured = 0

    static let titleWidth: CGFloat = 300
    static let centreTitleWidth: CGFloat = 360
    static let largestPicture = CGSize(width: 240, height: 180)
    /// What a picture takes before it has come, so that the map does not
    /// jump far when it does.
    static let pendingPicture = CGSize(width: 120, height: 90)
    static let checkboxSide: CGFloat = 14
    static let signSide: CGFloat = 12
    static let gap: CGFloat = 4
    static let labelFont = NSFont.systemFont(ofSize: 11)
    /// Round a label's words, inside its tag.
    static let labelPadding = NSSize(width: 6, height: 2)

    /// Everything a box depends on. Fields of a topic that do not show,
    /// such as whether it is folded or where it floats, are left out.
    private struct Key: Hashable {
        var title: [JSONValue]
        var labels: [String]
        var markers: [String]
        var check: MapCheck?
        var hasNote: Bool
        var hasLink: Bool
        var picture: String?
        var pictureWidth: CGFloat?
        var pictureHeight: CGFloat?
        var level: TopicLevel
        var look: MapLookName
        var isRoot: Bool
        var widest: CGFloat?
        var isSummaryRow: Bool
        /// The name of the note it stands for, and whether that note is gone.
        var noteTitle: String?
        var noteIcon: String?
        var noteIsMissing: Bool
    }

    private var boxes: [Key: TopicBox] = [:]
    /// The boxes asked for since the map was last laid out. Only these are
    /// kept after the next layout, so that every title typed on the way to
    /// the one kept does not stay remembered.
    private var used: [Key: TopicBox] = [:]

    /// How many boxes are remembered.
    var remembered: Int { boxes.count }

    /// The map was laid out: forget every box it did not ask for.
    func keepOnlyBoxesUsedSinceLastTime() {
        boxes = used
        used.removeAll(keepingCapacity: true)
    }
    /// The size of each picture that has come, by its source.
    private var pictureSizes: [String: CGSize] = [:]

    /// Forget every box: a note was renamed, or the look of the system changed.
    func forget() {
        boxes.removeAll()
        used.removeAll()
    }

    /// A picture came, this big. The boxes that showed it are forgotten.
    func setPictureSize(_ size: CGSize, for source: String) {
        guard pictureSizes[source] != size else { return }
        pictureSizes[source] = size
        boxes = boxes.filter { $0.key.picture != source }
        used = used.filter { $0.key.picture != source }
    }

    // MARK: What a topic is

    func level(of id: String, in document: MindMapDocument, outline: Bool) -> TopicLevel {
        if outline { return .row }
        if id == document.rootID { return .centre }
        guard let topic = document.topics[id], topic.parent == document.rootID, topic.summary == nil else { return .other }
        return .main
    }

    /// The note a topic stands for: one with no title whose link is to a note.
    static func noteID(of topic: MapTopic) -> String? {
        guard topic.title.isEmpty, let href = topic.href, let url = URL(string: href) else { return nil }
        return AppLink(url)?.noteID
    }

    /// What the map shows for a topic that only stands for a note: the
    /// note's name with its icon, "Untitled", or "Missing note" for a note
    /// that is gone. `nil` for any other topic. The canvas draws it, and a
    /// copy is given it, where nothing can look the note up.
    func shownName(of topic: MapTopic) -> (name: String, isMissing: Bool)? {
        guard let noteID = Self.noteID(of: topic) else { return nil }
        guard let note = noteNamed(noteID) else { return ("Missing note", true) }
        let name = note.title.isEmpty ? "Untitled" : note.title
        return (note.icon.map { $0.isEmpty ? name : "\($0) \(name)" } ?? name, false)
    }

    /// Where a topic's picture comes from.
    static func pictureSource(of topic: MapTopic) -> String? {
        topic.image?["attrs"]?["src"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// A topic's title as it is drawn: in white on a solid fill, and with
    /// "Topic", "Central topic" or the note's name, in grey, when it has none.
    func title(of topic: MapTopic, level: TopicLevel, look: MapLookName, isRoot: Bool) -> NSAttributedString {
        let style = MapLook.named(look).style(for: level)
        let solid = style.fill == .solid
        let ink = solid ? NSColor.white : .labelColor
        let faint = solid ? NSColor.white.withAlphaComponent(0.6) : .tertiaryLabelColor
        let paragraph = NSParagraphStyle.default
        if !topic.title.isEmpty {
            return EditorTheme.attributedString(RichText(inline: topic.title), font: style.font, color: ink, paragraph: paragraph)
        }
        func plain(_ string: String, _ color: NSColor) -> NSAttributedString {
            NSAttributedString(string: string, attributes: [.font: style.font, .foregroundColor: color, .paragraphStyle: paragraph])
        }
        if let shown = shownName(of: topic) {
            return plain(shown.name, shown.isMissing ? faint : ink)
        }
        return plain(isRoot || level == .centre ? "Central topic" : "Topic", faint)
    }

    // MARK: Measuring

    func box(of topic: MapTopic, level: TopicLevel, look: MapLookName, isRoot: Bool = false, widest: CGFloat? = nil) -> TopicBox {
        let picture = Self.pictureSource(of: topic)
        let loaded = picture.flatMap { pictureSizes[$0] }
        let note = Self.noteID(of: topic).map { noteNamed($0) }
        let key = Key(
            title: topic.title, labels: topic.labels, markers: topic.markers, check: topic.check,
            hasNote: !topic.note.isEmpty, hasLink: !(topic.href ?? "").isEmpty, picture: picture,
            pictureWidth: loaded?.width, pictureHeight: loaded?.height, level: level, look: look, isRoot: isRoot,
            widest: widest, isSummaryRow: Self.isSummaryRow(topic, level), noteTitle: note??.title, noteIcon: note??.icon, noteIsMissing: note.map { $0 == nil } ?? false)
        if let known = boxes[key] {
            used[key] = known
            return known
        }
        measured += 1
        let box = measure(topic, level: level, look: look, isRoot: isRoot, widest: widest,
                          picture: picture == nil ? nil : (loaded ?? Self.pendingPicture))
        boxes[key] = box
        used[key] = box
        return box
    }

    /// The word an outline's row puts before a summary's title, in its type.
    static let summaryWord = "Summary"

    /// A summary's topic, as a row of the outline: it says what it is,
    /// because the outline draws no bracket.
    static func isSummaryRow(_ topic: MapTopic, _ level: TopicLevel) -> Bool {
        level == .row && topic.summary != nil
    }

    /// A picture's size on the map: as it is, or made smaller to fit the
    /// largest, keeping its proportions.
    static func fitted(_ size: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else { return pendingPicture }
        let scale = min(1, largestPicture.width / size.width, largestPicture.height / size.height)
        return CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    }

    /// The tag a label is drawn in, before it is put anywhere.
    static func labelSize(_ label: String, within widest: CGFloat) -> CGSize {
        let words = NSAttributedString(string: label, attributes: [.font: labelFont]).size()
        let height = EditorTheme.lineHeight(of: labelFont) + 2 * labelPadding.height
        return CGSize(width: min(ceil(words.width) + 2 * labelPadding.width, widest), height: ceil(height))
    }

    /// The parts laid out in the design's order: the picture above; then
    /// one line of checkbox, markers, title, note sign and link sign; then
    /// the labels beneath, wrapping; all inside the padding. The line and
    /// the rows of labels start at the leading edge, so that a title reads
    /// from where its labels do; only the centre's are centred, as it is
    /// the middle of the map. A picture is centred over the topic.
    private func measure(_ topic: MapTopic, level: TopicLevel, look: MapLookName, isRoot: Bool, widest: CGFloat?,
                         picture: CGSize?) -> TopicBox {
        let style = MapLook.named(look).style(for: level)
        let padding = style.padding
        let limit = max(widest ?? (level == .centre ? Self.centreTitleWidth : Self.titleWidth), 1)
        let gap = Self.gap
        let line = EditorTheme.lineHeight(of: style.font)
        let hasNote = !topic.note.isEmpty, hasLink = !(topic.href ?? "").isEmpty
        let tag = Self.isSummaryRow(topic, level)
            ? ceil(NSAttributedString(string: Self.summaryWord, attributes: [.font: style.font]).size().width) : nil

        // A row of the outline is given the room left in its pane, and its
        // title wraps in what the other parts of its line leave of that.
        var textLimit = limit
        if level == .row, widest != nil {
            let parts = (tag.map { $0 + gap } ?? 0) + (topic.check != nil ? Self.checkboxSide + gap : 0)
                + CGFloat(topic.markers.count) * (line + gap) + CGFloat((hasNote ? 1 : 0) + (hasLink ? 1 : 0)) * (Self.signSide + gap)
            textLimit = max(limit - parts, 40)
        }
        let title = title(of: topic, level: level, look: look, isRoot: isRoot)
        let textWidth = min(max(text.naturalWidth(of: title), 1), textLimit)
        let textHeight = text.height(of: title, width: textWidth)

        // The one line, as widths from its left; each part is centred on
        // the title's first line.
        var widths: [CGFloat] = []
        var heights: [CGFloat] = []
        if let tag {
            widths.append(tag)
            heights.append(line)
        }
        if topic.check != nil {
            widths.append(Self.checkboxSide)
            heights.append(Self.checkboxSide)
        }
        for _ in topic.markers {
            widths.append(line)
            heights.append(line)
        }
        let textIndex = widths.count
        widths.append(textWidth)
        heights.append(textHeight)
        for _ in 0..<((hasNote ? 1 : 0) + (hasLink ? 1 : 0)) {
            widths.append(Self.signSide)
            heights.append(Self.signSide)
        }
        let lineWidth = widths.reduce(0, +) + gap * CGFloat(widths.count - 1)

        let pictureSize = picture.map(Self.fitted)
        let labelSizes = topic.labels.map { Self.labelSize($0, within: limit) }
        var content = max(lineWidth, pictureSize?.width ?? 0, labelSizes.map(\.width).max() ?? 0)
        // A row of the outline has its pane's room, and its labels share
        // lines across it rather than standing one under another.
        let labelRoom = level == .row && widest != nil ? max(content, limit) : content

        var box = TopicBox(size: .zero, text: .zero)
        var y = padding.height
        if let pictureSize {
            box.picture = CGRect(x: padding.width + (content - pictureSize.width) / 2, y: y, width: pictureSize.width,
                                 height: pictureSize.height)
            y += pictureSize.height + gap
        }
        // The first line's middle: room for the tallest small part.
        let small = heights.enumerated().filter { $0.offset != textIndex }.map(\.element).max() ?? 0
        let middle = y + max(line, small) / 2
        let centres = level == .centre
        var x = padding.width + (centres ? (content - lineWidth) / 2 : 0)
        var parts: [CGRect] = []
        for (index, width) in widths.enumerated() {
            let top = index == textIndex ? middle - line / 2 : middle - heights[index] / 2
            parts.append(CGRect(x: x, y: top, width: width, height: heights[index]))
            x += width + gap
        }
        var at = 0
        if tag != nil {
            box.summaryTag = parts[at]
            at += 1
        }
        if topic.check != nil {
            box.checkbox = parts[at]
            at += 1
        }
        box.markers = Array(parts[at..<(at + topic.markers.count)])
        at += topic.markers.count
        box.text = parts[at]
        at += 1
        if hasNote {
            box.noteSign = parts[at]
            at += 1
        }
        if hasLink { box.linkSign = parts[at] }
        y = parts.map(\.maxY).max() ?? y

        // The labels in rows as wide as the topic.
        if !labelSizes.isEmpty {
            var rows: [[CGSize]] = [[]]
            var rowWidth: CGFloat = 0
            for size in labelSizes {
                if !rows[rows.count - 1].isEmpty, rowWidth + gap + size.width > labelRoom {
                    rows.append([])
                    rowWidth = 0
                }
                rowWidth += (rows[rows.count - 1].isEmpty ? 0 : gap) + size.width
                rows[rows.count - 1].append(size)
            }
            content = max(content, rows.map { $0.map(\.width).reduce(0, +) + gap * CGFloat($0.count - 1) }.max() ?? 0)
            for row in rows {
                y += gap
                let width = row.map(\.width).reduce(0, +) + gap * CGFloat(row.count - 1)
                var x = padding.width + (centres ? (content - width) / 2 : 0)
                for size in row {
                    box.labels.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
                    x += size.width + gap
                }
                y += row.map(\.height).max() ?? 0
            }
        }

        // Never smaller than one line of its type, and its padding.
        box.size = CGSize(width: max(content, line) + 2 * padding.width, height: max(y - padding.height, line) + 2 * padding.height)
        return box
    }
}
