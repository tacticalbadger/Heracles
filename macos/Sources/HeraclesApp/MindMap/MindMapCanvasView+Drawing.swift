import AppKit

/// One drawing of a map, from its layout, into the current graphics
/// context, which is the canvas's and flipped.
///
/// In this order: boundaries, lines, braces, topics, relationships, and
/// then, unless the map is being written out, the fold dots and what shows
/// the selection. Only what meets the rectangle to be drawn is drawn.
///
/// The pane's drawing takes the controller's layout, boxes, selection and
/// view as they are. A drawing to write out is given a layout and boxes of
/// its own and none of the pane's state, so that the pane is not touched.
/// Every colour is one of the system's, so a map follows light and dark.
@MainActor
struct MapDrawing {
    let controller: MindMapController
    let dirty: CGRect
    let isExporting: Bool
    let document: MindMapDocument
    let layout: MapLayout
    let look: MapLook
    let zoom: CGFloat
    /// Each topic's box, when the layout is not the controller's own.
    private let boxes: [String: TopicBox]?
    /// What shows as selected, and the title the text view shows: nothing
    /// when the map is being written out.
    private let selection: Set<String>
    private let typing: String?

    /// What a selection outline, a fold dot and the ＋ reach beyond a
    /// topic's frame, so that a topic just outside what is drawn still
    /// draws what of them is inside.
    private static let reach = MindMapController.displayReach
    private static let labelTextFont = TopicMeasurer.labelFont
    private static let wordsFont = MindMapController.relationTitleFont
    private static let boundaryTitleFont = NSFont.systemFont(ofSize: 11, weight: .semibold)

    /// The map as the pane shows it.
    init(controller: MindMapController, dirty: CGRect) {
        self.controller = controller
        self.dirty = dirty
        isExporting = false
        document = controller.document
        layout = controller.layout
        look = MapLook.named(controller.document.look)
        zoom = controller.zoom
        boxes = nil
        selection = controller.selection
        typing = controller.typing
    }

    /// The map as `layout` lays it out, to be written out: at its true size,
    /// with nothing selected and every title drawn from the document.
    init(exporting controller: MindMapController, layout: MapLayout, boxes: [String: TopicBox], dirty: CGRect) {
        self.controller = controller
        self.dirty = dirty
        isExporting = true
        document = controller.document
        self.layout = layout
        look = MapLook.named(controller.document.look)
        zoom = 1
        self.boxes = boxes
        selection = []
        typing = nil
    }

    private func box(of id: String) -> TopicBox? {
        if let boxes { return boxes[id] }
        return controller.box(of: id)
    }

    func draw() {
        if !layout.isOutline { drawBoundaries() }
        drawRule()
        drawLines()
        drawBraces()
        for id in layout.order {
            guard let frame = layout.frames[id], frame.insetBy(dx: -Self.reach, dy: -Self.reach).intersects(dirty),
                let topic = document.topics[id], let box = box(of: id)
            else { continue }
            drawTopic(topic, frame: frame, box: box)
        }
        if !layout.isOutline { drawRelations() }
        guard !isExporting else { return }
        drawToggles()
        drawSelection()
        drawDrop()
        drawSelectionBox()
        drawRelationshipLine()
    }

    /// A topic's colour: its own or its branch's, grey with none, and the
    /// text's in Ink.
    private func colour(of id: String) -> NSColor {
        guard look.usesColor else { return .labelColor }
        return document.color(of: id)?.nsColor ?? .systemGray
    }

    private func level(of id: String) -> TopicLevel {
        controller.measurer.level(of: id, in: document, outline: layout.isOutline)
    }

    // MARK: Boundaries

    private func drawBoundaries() {
        for boundary in document.boundaries {
            guard let rect = layout.boundaries[boundary.id], rect.insetBy(dx: -4, dy: -4).intersects(dirty) else { continue }
            let colour = look.usesColor ? boundary.color.nsColor : NSColor.labelColor
            let selected = selection.contains(boundary.id)
            let frame = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
            colour.withAlphaComponent(0.08).setFill()
            frame.fill()
            (selected && !isExporting ? NSColor.controlAccentColor : colour.withAlphaComponent(0.5)).setStroke()
            frame.lineWidth = selected && !isExporting ? 2 : 1
            frame.stroke()
            let title = MindMapDocument.plainText(boundary.title)
            // A title being typed is the text view's to show.
            guard !title.isEmpty, typing != boundary.id else { continue }
            let words = NSAttributedString(string: title, attributes: [
                .font: Self.boundaryTitleFont, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: Self.truncating,
            ])
            let padding = MapMetrics.standard.boundaryPadding
            let height = ceil(words.size().height)
            words.draw(in: CGRect(x: rect.minX + padding, y: rect.minY + (MapMetrics.standard.boundaryTitleSpace + padding - height) / 2,
                                  width: max(rect.width - 2 * padding, 0), height: height))
        }
    }

    private static let truncating: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

    // MARK: The outline's rule

    /// A hairline above the outline's floating topics, across the outline.
    private func drawRule() {
        guard layout.isOutline, let y = layout.rule, let width = layout.outlineWidth else { return }
        let hairline = 1 / max(controller.canvas.window?.backingScaleFactor ?? 2, 1)
        let line = CGRect(x: 0, y: y - hairline / 2, width: max(width, 0), height: hairline)
        guard line.insetBy(dx: 0, dy: -1).intersects(dirty) else { return }
        NSColor.separatorColor.setFill()
        line.fill()
    }

    // MARK: Lines

    /// A line is drawn in the colour of the topic it reaches, and a line
    /// that reaches none in the colour of the topic it leaves. A line with
    /// square corners shares its first runs with its siblings' lines, so
    /// those are drawn in the colour of the topic it leaves and only its
    /// last run in the colour of the topic it reaches: an org chart's trunk
    /// and bus are one colour, and each drop its own.
    private func drawLines() {
        for line in layout.lines {
            guard line.points.count >= 2, Self.bounds(of: line.points).insetBy(dx: -look.lineWidth, dy: -look.lineWidth).intersects(dirty)
            else { continue }
            let leaving = colour(ofLeaving: line.from)
            let runs = paths(of: line)
            if let trunk = runs.trunk { stroke(trunk, leaving) }
            stroke(runs.reach, line.topic.map(colour(of:)) ?? leaving)
        }
    }

    private func stroke(_ path: NSBezierPath, _ colour: NSColor) {
        path.lineWidth = look.lineWidth
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        colour.setStroke()
        path.stroke()
    }

    /// The colour of the topic a line leaves: the centre's, which has none
    /// of its own, is grey.
    private func colour(ofLeaving id: String?) -> NSColor {
        guard let id else { return look.usesColor ? .systemGray : .labelColor }
        return colour(of: id)
    }

    private static func bounds(of points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .null }
        var low = first, high = first
        for point in points {
            low = CGPoint(x: min(low.x, point.x), y: min(low.y, point.y))
            high = CGPoint(x: max(high.x, point.x), y: max(high.y, point.y))
        }
        return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
    }

    /// A curve is a cubic from its start to its turn, its controls at the
    /// middle between them level with each, and then a straight run to its
    /// end; in a look with square lines, the same three points joined by
    /// square corners through the same middle. An elbow's points are its
    /// corners, a straight line's its ends.
    ///
    /// `trunk` is what a line with square corners shares with its
    /// siblings' lines, `nil` for one without; `reach` is the rest.
    func paths(of line: MapLine) -> (trunk: NSBezierPath?, reach: NSBezierPath) {
        let points = line.points
        let reach = NSBezierPath()
        guard let start = points.first, points.count >= 2 else { return (nil, reach) }
        func run(_ corners: [CGPoint]) -> NSBezierPath {
            let path = NSBezierPath()
            path.move(to: corners[0])
            for corner in corners.dropFirst() { path.line(to: corner) }
            return path
        }
        switch line.kind {
        case .straight:
            return (nil, run(points))
        case .elbow:
            return points.count > 2 ? (run(Array(points.dropLast())), run(Array(points.suffix(2)))) : (nil, run(points))
        case .curve:
            break
        }
        let turn = points[1]
        let end = points.count > 2 && points[2] != turn ? points[2] : nil
        let vertical = line.growth == .down || line.growth == .up
        let middle = vertical ? (start.y + turn.y) / 2 : (start.x + turn.x) / 2
        let one = vertical ? CGPoint(x: start.x, y: middle) : CGPoint(x: middle, y: start.y)
        let two = vertical ? CGPoint(x: turn.x, y: middle) : CGPoint(x: middle, y: turn.y)
        if look.lines == .elbow {
            return (run([start, one, two]), run([two, turn] + (end.map { [$0] } ?? [])))
        }
        reach.move(to: start)
        reach.curve(to: turn, controlPoint1: one, controlPoint2: two)
        if let end { reach.line(to: end) }
        return (nil, reach)
    }

    // MARK: Braces

    private func drawBraces() {
        let width = MapMetrics.standard.bracketWidth
        for (id, brace) in layout.braces {
            let way: CGPoint
            switch brace.growth {
            case .right: way = CGPoint(x: 1, y: 0)
            case .left: way = CGPoint(x: -1, y: 0)
            case .down: way = CGPoint(x: 0, y: 1)
            case .up: way = CGPoint(x: 0, y: -1)
            }
            func out(_ point: CGPoint, _ by: CGFloat) -> CGPoint {
                CGPoint(x: point.x + way.x * by, y: point.y + way.y * by)
            }
            let middle = CGPoint(x: (brace.from.x + brace.to.x) / 2, y: (brace.from.y + brace.to.y) / 2)
            guard Self.bounds(of: [brace.from, brace.to, out(middle, width)]).insetBy(dx: -2, dy: -2).intersects(dirty) else { continue }
            // Its back along the run, a half of its width out, and a point
            // at its middle the whole width out.
            let path = NSBezierPath()
            path.move(to: brace.from)
            path.line(to: out(brace.from, width / 2))
            path.line(to: out(middle, width / 2))
            path.line(to: out(middle, width))
            path.move(to: out(middle, width / 2))
            path.line(to: out(brace.to, width / 2))
            path.line(to: brace.to)
            path.lineWidth = 1.5
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            colour(of: id).setStroke()
            path.stroke()
        }
    }

    // MARK: Topics

    private func drawTopic(_ topic: MapTopic, frame: CGRect, box: TopicBox) {
        let id = topic.id
        let level = level(of: id)
        let style = look.style(for: level)
        let colour = colour(of: id)
        let shape = NSBezierPath(roundedRect: frame, xRadius: style.corner, yRadius: style.corner)
        // What is behind a topic hides what passes behind it, a timeline's
        // line for one, without boxing in a topic that has no box: text on
        // a line paints nothing, a box the paper, and a wash is made opaque,
        // the paper with the colour laid over it.
        var ink: NSColor?
        switch style.fill {
        case .none:
            if style.edge == .box {
                WhiteboardCanvasView.paper.setFill()
                shape.fill()
            }
        case .wash:
            Self.blend(WhiteboardCanvasView.paper, colour, 0.16).setFill()
            shape.fill()
        case .pale:
            Self.blend(WhiteboardCanvasView.paper, colour, 0.10).setFill()
            shape.fill()
        case .solid:
            let fill = level == .centre && look.usesColor ? NSColor.controlAccentColor : colour
            fill.setFill()
            shape.fill()
            ink = MindMapCanvasView.textColor(on: fill, in: NSAppearance.currentDrawing())
        }
        switch style.edge {
        case .none:
            break
        case .box:
            let edge = NSBezierPath(roundedRect: frame.insetBy(dx: 0.75, dy: 0.75), xRadius: max(style.corner - 0.75, 0),
                                    yRadius: max(style.corner - 0.75, 0))
            edge.lineWidth = 1.5
            colour.setStroke()
            edge.stroke()
        case .underline:
            let rule = NSBezierPath()
            let y = frame.maxY - look.lineWidth / 2
            rule.move(to: CGPoint(x: frame.minX, y: y))
            rule.line(to: CGPoint(x: frame.maxX, y: y))
            rule.lineWidth = look.lineWidth
            rule.lineCapStyle = .round
            colour.setStroke()
            rule.stroke()
        }

        func placed(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: frame.minX, dy: frame.minY) }
        let quiet = ink?.withAlphaComponent(0.85) ?? NSColor.secondaryLabelColor

        if let rect = box.picture.map(placed) { drawPicture(of: topic, in: rect) }
        if let rect = box.checkbox.map(placed) { drawCheckbox(done: topic.check == .done, in: rect, ink: ink) }
        for (marker, rect) in zip(topic.markers, box.markers.map(placed)) { drawMarker(marker, in: rect) }

        let text = placed(box.text)
        // Find's mark, behind the words, and stronger on the one gone to.
        if !isExporting, let wash = controller.findWash(of: id) {
            NSColor.systemYellow.withAlphaComponent(wash).setFill()
            NSBezierPath(roundedRect: text.insetBy(dx: -3, dy: -1), xRadius: 3, yRadius: 3).fill()
        }
        if let rect = box.summaryTag.map(placed) {
            let word = NSAttributedString(string: TopicMeasurer.summaryWord, attributes: [
                .font: style.font, .foregroundColor: NSColor.secondaryLabelColor,
            ])
            word.draw(at: CGPoint(x: rect.minX, y: rect.minY + (rect.height - word.size().height) / 2))
        }
        if typing == id {
            // The text view over it shows the title being typed.
        } else if !isExporting, MindMapCanvasView.drawsAsBar(fontSize: style.font.pointSize, zoom: zoom) {
            NSColor.tertiaryLabelColor.setFill()
            let height = text.height / 3
            CGRect(x: text.minX, y: text.midY - height / 2, width: text.width, height: height).fill()
        } else {
            var title = controller.measurer.title(of: topic, level: level, look: document.look, isRoot: id == document.rootID)
            if let ink { title = Self.recoloured(title, ink) }
            controller.measurer.text.draw(title, in: text)
        }
        if let rect = box.noteSign.map(placed) { drawSymbol("note.text", in: rect, colour: quiet) }
        if let rect = box.linkSign.map(placed) { drawSymbol("link", in: rect, colour: quiet) }
        for (label, rect) in zip(topic.labels, box.labels.map(placed)) { drawLabel(label, in: rect, ink: ink) }
    }

    /// One colour laid over another at an alpha, as one opaque colour,
    /// worked out in the appearance being drawn in so that both of two
    /// colours that follow light and dark are taken as they now are.
    static func blend(_ base: NSColor, _ top: NSColor, _ alpha: CGFloat) -> NSColor {
        guard let under = base.usingColorSpace(.sRGB), let over = top.usingColorSpace(.sRGB) else {
            return top.withAlphaComponent(alpha)
        }
        func mix(_ low: CGFloat, _ high: CGFloat) -> CGFloat { low * (1 - alpha) + high * alpha }
        return NSColor(srgbRed: mix(under.redComponent, over.redComponent), green: mix(under.greenComponent, over.greenComponent),
                       blue: mix(under.blueComponent, over.blueComponent), alpha: 1)
    }

    /// A title the measurer made white for a solid fill, in the colour
    /// that reads on this one; its grey placeholder as faint in that colour.
    static func recoloured(_ title: NSAttributedString, _ ink: NSColor) -> NSAttributedString {
        let changed = NSMutableAttributedString(attributedString: title)
        let whole = NSRange(location: 0, length: changed.length)
        title.enumerateAttribute(.foregroundColor, in: whole) { value, range, _ in
            guard let colour = value as? NSColor, colour.usingColorSpace(.sRGB).map({ $0.redComponent > 0.99 && $0.greenComponent > 0.99 && $0.blueComponent > 0.99 }) == true
            else { return }
            changed.addAttribute(.foregroundColor, value: ink.withAlphaComponent(colour.alphaComponent), range: range)
        }
        return changed
    }

    private func drawPicture(of topic: MapTopic, in rect: CGRect) {
        guard let image = controller.picture(of: topic) else {
            // A grey stand-in until it comes.
            NSColor.systemGray.withAlphaComponent(0.25).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
            return
        }
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// `ink` is the text's colour on a solid fill, which the edge follows.
    /// In a look with no colour (Ink) a ticked box is the text's colour,
    /// with the tick in the paper's.
    private func drawCheckbox(done: Bool, in rect: CGRect, ink: NSColor?) {
        let square = NSBezierPath(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), xRadius: 3.5, yRadius: 3.5)
        square.lineWidth = 1.2
        if done {
            (look.usesColor ? NSColor.controlAccentColor : NSColor.labelColor).setFill()
            square.fill()
            if let ink {
                ink.setStroke()
                square.stroke()
            }
            let tick = NSBezierPath()
            tick.move(to: CGPoint(x: rect.minX + rect.width * 0.26, y: rect.minY + rect.height * 0.52))
            tick.line(to: CGPoint(x: rect.minX + rect.width * 0.43, y: rect.minY + rect.height * 0.70))
            tick.line(to: CGPoint(x: rect.minX + rect.width * 0.75, y: rect.minY + rect.height * 0.32))
            tick.lineWidth = 1.8
            tick.lineCapStyle = .round
            tick.lineJoinStyle = .round
            (look.usesColor ? NSColor.white : NSColor.textBackgroundColor).setStroke()
            tick.stroke()
        } else {
            (ink?.withAlphaComponent(0.85) ?? NSColor.secondaryLabelColor).setStroke()
            square.stroke()
        }
    }

    private func drawMarker(_ marker: String, in rect: CGRect) {
        let emoji = NSAttributedString(string: marker, attributes: [.font: NSFont.systemFont(ofSize: rect.height * 0.78)])
        let size = emoji.size()
        emoji.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
    }

    /// A symbol of the system's, in a colour, as large as fits the rect.
    /// Its image is made once and kept: a map with a note on every topic
    /// would otherwise make one for each at every draw.
    private func drawSymbol(_ name: String, in rect: CGRect, colour: NSColor) {
        let key = MapSignImages.Key(symbol: name, width: rect.width, height: rect.height, colour: colour, isExporting: isExporting,
                                    appearance: NSAppearance.currentDrawing().name)
        let made = controller.signImages.image(for: key) {
            Self.sign(name, fitting: rect.size, colour: colour, exporting: isExporting)
        }
        guard let sign = made else { return }
        let place = CGRect(x: rect.midX - sign.size.width / 2, y: rect.midY - sign.size.height / 2, width: sign.size.width,
                           height: sign.size.height)
        sign.draw(in: place, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// The image of a symbol of the system's, in a colour, as large as fits
    /// `size`. Made in the appearance being drawn in.
    private static func sign(_ name: String, fitting size: CGSize, colour: NSColor, exporting: Bool) -> NSImage? {
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return nil }
        let configured = image.withSymbolConfiguration(.init(pointSize: size.height, weight: .regular)) ?? image
        let own = configured.size
        let scale = min(size.width / max(own.width, 1), size.height / max(own.height, 1), 1)
        let fitted = CGSize(width: own.width * scale, height: own.height * scale)
        let tinted = NSImage(size: fitted, flipped: false) { bounds in
            configured.draw(in: bounds)
            colour.set()
            bounds.fill(using: .sourceAtop)
            return true
        }
        guard exporting else { return tinted }
        // A PDF cannot paint only where something was drawn, and would show
        // a square: written out, the symbol is made a picture first, at four
        // times its size so that it stays sharp when printed.
        var proposed = CGRect(origin: .zero, size: fitted)
        let hints: [NSImageRep.HintKey: Any] = [.ctm: NSAffineTransform(transform: AffineTransform(scale: 4))]
        guard let picture = tinted.cgImage(forProposedRect: &proposed, context: nil, hints: hints) else { return nil }
        return NSImage(cgImage: picture, size: fitted)
    }

    private func drawLabel(_ label: String, in rect: CGRect, ink: NSColor?) {
        let tag = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        NSColor.quaternaryLabelColor.setFill()
        tag.fill()
        let padding = TopicMeasurer.labelPadding
        let words = NSAttributedString(string: label, attributes: [
            .font: Self.labelTextFont, .foregroundColor: ink ?? NSColor.labelColor,
            .paragraphStyle: Self.truncating,
        ])
        words.draw(in: rect.insetBy(dx: padding.width, dy: padding.height))
    }

    // MARK: Relationships

    private func drawRelations() {
        for relation in document.relations {
            // The way the layout chose, which the hit test and the words use too.
            guard let curve = layout.curve(of: relation) else { continue }
            let title = MindMapDocument.plainText(relation.title)
            guard Self.bounds(of: [curve.start, curve.control1, curve.control2, curve.end])
                .insetBy(dx: -Self.reach - (title.isEmpty ? 0 : 200), dy: -Self.reach).intersects(dirty)
            else { continue }
            let colour = selection.contains(relation.id) && !isExporting ? NSColor.controlAccentColor : .secondaryLabelColor
            let path = NSBezierPath()
            path.move(to: curve.start)
            path.curve(to: curve.end, controlPoint1: curve.control1, controlPoint2: curve.control2)
            path.lineWidth = 1.5
            path.setLineDash([6, 4], count: 2, phase: 0)
            colour.setStroke()
            path.stroke()
            colour.setFill()
            BoardArrowView.head(at: curve.end, from: curve.control2 == curve.end ? curve.start : curve.control2).fill()
            if typing == relation.id, let rect = controller.titleRect(of: relation.id) {
                // The words being typed are the text view's, on paper that
                // hides the line under them.
                WhiteboardCanvasView.paper.setFill()
                NSBezierPath(roundedRect: rect.insetBy(dx: -4, dy: -1), xRadius: 4, yRadius: 4).fill()
                continue
            }
            // Where they cover no topic, if there is such a place: worked out
            // with the layout.
            guard !title.isEmpty, let box = layout.words[relation.id]?.box else { continue }
            let words = NSAttributedString(string: title, attributes: [.font: Self.wordsFont, .foregroundColor: NSColor.secondaryLabelColor])
            let patch = box.insetBy(dx: -4, dy: -1)
            WhiteboardCanvasView.paper.setFill()
            NSBezierPath(roundedRect: patch, xRadius: 4, yRadius: 4).fill()
            words.draw(at: CGPoint(x: patch.minX + 4, y: patch.minY + 1))
        }
    }

    // MARK: The screen's own

    /// A folded topic's dot holds the count of what it hides; an unfolded
    /// one's is a small ring, shown only while the pointer is over its
    /// topic or the topic is selected.
    private func drawToggles() {
        let radius = MapMetrics.standard.foldDotRadius
        for (id, point) in layout.toggles {
            guard CGRect(x: point.x - 20, y: point.y - 20, width: 40, height: 40).intersects(dirty),
                let topic = document.topics[id]
            else { continue }
            let colour = colour(of: id)
            if topic.folded {
                let count = document.descendants(of: id).count
                let words = NSAttributedString(string: count > 99 ? "99+" : "\(count)", attributes: [
                    .font: NSFont.systemFont(ofSize: 9, weight: .semibold), .foregroundColor: MindMapCanvasView.textColor(on: colour, in: NSAppearance.currentDrawing()),
                ])
                let size = words.size()
                let width = max(2 * radius, ceil(size.width) + 6)
                let dot = CGRect(x: point.x - width / 2, y: point.y - radius, width: width, height: 2 * radius)
                colour.setFill()
                NSBezierPath(roundedRect: dot, xRadius: radius, yRadius: radius).fill()
                words.draw(at: CGPoint(x: point.x - size.width / 2, y: point.y - size.height / 2))
            } else if controller.hovered == id || controller.selection.contains(id) {
                let ring = NSBezierPath(ovalIn: CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8))
                WhiteboardCanvasView.paper.setFill()
                ring.fill()
                ring.lineWidth = 1.5
                colour.setStroke()
                ring.stroke()
            }
        }
    }

    /// An accent outline round each selected topic, and for the one topic
    /// selected alone, when the map can be changed, the ＋ that adds a
    /// child, beyond its fold dot on the side its children grow.
    private func drawSelection() {
        let accent = NSColor.controlAccentColor
        let selection = controller.selection
        for id in selection {
            guard let frame = layout.frames[id], frame.insetBy(dx: -Self.reach, dy: -Self.reach).intersects(dirty) else { continue }
            let corner = look.style(for: level(of: id)).corner + 3
            let outline = NSBezierPath(roundedRect: frame.insetBy(dx: -3, dy: -3), xRadius: corner, yRadius: corner)
            outline.lineWidth = 2
            accent.setStroke()
            outline.stroke()
        }
        guard let middle = controller.plusPoint else { return }
        let radius = MapMetrics.standard.plusRadius
        accent.setFill()
        NSBezierPath(ovalIn: CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius)).fill()
        let cross = NSBezierPath()
        cross.move(to: CGPoint(x: middle.x - 4, y: middle.y))
        cross.line(to: CGPoint(x: middle.x + 4, y: middle.y))
        cross.move(to: CGPoint(x: middle.x, y: middle.y - 4))
        cross.line(to: CGPoint(x: middle.x, y: middle.y + 4))
        cross.lineWidth = 1.5
        cross.lineCapStyle = .round
        NSColor.white.setStroke()
        cross.stroke()
    }

    // MARK: What the mouse is doing

    /// A measure on the screen, as so much of the map: what the mouse
    /// shows reads the same however near the map is.
    private func onScreen(_ points: CGFloat) -> CGFloat {
        points / max(zoom, 0.01)
    }

    /// Where a branch being dragged will land: an outline round the topic
    /// it would go under, a line at the gap it would go into, or a ghost of
    /// it floating.
    private func drawDrop() {
        guard let mark = controller.drop?.mark else { return }
        let accent = NSColor.controlAccentColor
        switch mark {
        case .onto(let id):
            guard let frame = layout.frames[id] else { return }
            let corner = look.style(for: level(of: id)).corner + 5
            let outline = NSBezierPath(roundedRect: frame.insetBy(dx: -5, dy: -5), xRadius: corner, yRadius: corner)
            accent.withAlphaComponent(0.12).setFill()
            outline.fill()
            outline.lineWidth = onScreen(2.5)
            accent.setStroke()
            outline.stroke()
        case .gap(let one, let two):
            let line = NSBezierPath()
            line.move(to: one)
            line.line(to: two)
            line.lineWidth = onScreen(3)
            line.lineCapStyle = .round
            accent.setStroke()
            line.stroke()
            // A dot where the branch would meet its line.
            let radius = onScreen(4)
            NSBezierPath(ovalIn: CGRect(x: one.x - radius, y: one.y - radius, width: 2 * radius, height: 2 * radius)).fill()
        case .float(let rect):
            let ghost = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
            accent.withAlphaComponent(0.10).setFill()
            ghost.fill()
            ghost.lineWidth = onScreen(1.5)
            ghost.setLineDash([onScreen(5), onScreen(3)], count: 2, phase: 0)
            accent.setStroke()
            ghost.stroke()
        }
    }

    /// The box of a drag on empty canvas, as the whiteboard draws it.
    private func drawSelectionBox() {
        guard let box = controller.selectionBox else { return }
        let accent = NSColor.controlAccentColor
        accent.withAlphaComponent(0.12).setFill()
        box.fill()
        accent.withAlphaComponent(0.7).setStroke()
        let edge = NSBezierPath(rect: box)
        edge.lineWidth = onScreen(1)
        edge.stroke()
    }

    /// A relationship being drawn: a dashed line from the edge of the topic
    /// it began at to the pointer, and an outline round the topic under the
    /// pointer that it would join.
    private func drawRelationshipLine() {
        guard let end = controller.relationshipEnd, let startID = controller.relationshipStart,
            let start = layout.frames[startID]
        else { return }
        let accent = NSColor.controlAccentColor
        var reach = end
        if let target = layout.topic(at: end), target != startID, let frame = layout.frames[target] {
            let corner = look.style(for: level(of: target)).corner + 4
            let outline = NSBezierPath(roundedRect: frame.insetBy(dx: -4, dy: -4), xRadius: corner, yRadius: corner)
            outline.lineWidth = onScreen(2)
            accent.setStroke()
            outline.stroke()
            // Over the topic it would join, it meets that topic's edge, as
            // the relationship made will.
            reach = Self.edgePoint(of: frame, toward: CGPoint(x: start.midX, y: start.midY))
        }
        guard !start.contains(end) else { return }
        let from = Self.edgePoint(of: start, toward: reach)
        let line = NSBezierPath()
        line.move(to: from)
        line.line(to: reach)
        line.lineWidth = onScreen(1.5)
        line.setLineDash([onScreen(6), onScreen(4)], count: 2, phase: 0)
        accent.setStroke()
        line.stroke()
    }

    /// Where a line from the middle of a frame to a point outside it
    /// crosses the frame's edge.
    static func edgePoint(of frame: CGRect, toward point: CGPoint) -> CGPoint {
        let dx = point.x - frame.midX, dy = point.y - frame.midY
        guard dx != 0 || dy != 0 else { return point }
        let scaleX = dx == 0 ? CGFloat.infinity : (frame.width / 2) / abs(dx)
        let scaleY = dy == 0 ? CGFloat.infinity : (frame.height / 2) / abs(dy)
        let scale = min(scaleX, scaleY, 1)
        return CGPoint(x: frame.midX + dx * scale, y: frame.midY + dy * scale)
    }
}

/// The images of the signs a topic shows for its note and its link, kept
/// once made: by the symbol, the size it is to fit, its colour, whether it
/// is for writing out, and the appearance it was made in, since one made in
/// the light for a PDF is not one for a dark pane. Few are ever kept, a
/// sign's size going by its topic's level; the canvas empties them when its
/// appearance changes, and they are emptied if they ever grow past `most`.
@MainActor
final class MapSignImages {
    struct Key: Hashable {
        var symbol: String
        var width: CGFloat
        var height: CGFloat
        var colour: NSColor
        var isExporting: Bool
        var appearance: NSAppearance.Name
    }

    static let most = 64

    private var kept: [Key: NSImage] = [:]
    /// How many have been made, since the map was: what a test counts.
    private(set) var made = 0

    var count: Int { kept.count }

    /// The image kept for a key, or the one `make` gives, kept from now on.
    func image(for key: Key, make: () -> NSImage?) -> NSImage? {
        if let image = kept[key] { return image }
        guard let image = make() else { return nil }
        made += 1
        if kept.count >= Self.most { kept.removeAll() }
        kept[key] = image
        return image
    }

    func removeAll() {
        kept.removeAll()
    }
}
