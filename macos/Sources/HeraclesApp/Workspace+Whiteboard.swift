import AppKit
import HeraclesCore

/// What the menu bar shows of the whiteboard in the pane with the
/// keyboard: the tool in hand, which commands can be chosen, and the zoom.
struct WhiteboardState: Equatable, Sendable {
    var tool: BoardTool
    /// The names of the commands that can be performed now.
    var can: Set<String>
    var zoom: CGFloat
}

/// A board held without keeping it alive: its pane's view owns it.
struct WeakBoard {
    weak var board: WhiteboardController?
}

extension BoardCommand {
    /// A name for each command, for the menus to ask about by.
    var name: String {
        switch self {
        case .delete: "delete"
        case .selectAll: "selectAll"
        case .duplicate: "duplicate"
        case .copy: "copy"
        case .cut: "cut"
        case .paste: "paste"
        case .group: "group"
        case .ungroup: "ungroup"
        case .bringToFront: "bringToFront"
        case .sendToBack: "sendToBack"
        case .color(let color): "color.\(color?.rawValue ?? "none")"
        case .heads(let heads): "heads.\(heads.rawValue)"
        case .tool(let tool): "tool.\(tool.name)"
        case .undo: "undo"
        case .redo: "redo"
        case .zoomIn: "zoomIn"
        case .zoomOut: "zoomOut"
        case .actualSize: "actualSize"
        case .zoomToFit: "zoomToFit"
        case .exportPDF: "exportPDF"
        case .exportPNG: "exportPNG"
        }
    }

    /// Every command there is.
    static let all: [BoardCommand] =
        [
            .delete, .selectAll, .duplicate, .copy, .cut, .paste, .group, .ungroup, .bringToFront, .sendToBack, .undo, .redo,
            .zoomIn, .zoomOut, .actualSize, .zoomToFit, .exportPDF, .exportPNG,
        ] + BoardTool.all.map(BoardCommand.tool) + BoardColor.allCases.map { .color($0) } + [.color(nil)]
        + [.heads(.end), .heads(.both), .heads(.none)]
}

extension BoardTool {
    static let all: [BoardTool] = [.select, .card, .sticky, .shape(.rectangle), .shape(.ellipse), .shape(.diamond), .arrow, .pen]

    var name: String {
        switch self {
        case .select: "select"
        case .card: "card"
        case .sticky: "sticky"
        case .shape(let shape): "shape.\(shape.rawValue)"
        case .arrow: "arrow"
        case .pen: "pen"
        }
    }

    /// What the menu and the bar call it.
    var title: String {
        switch self {
        case .select: "Select"
        case .card: "Card"
        case .sticky: "Sticky Note"
        case .shape(.rectangle): "Rectangle"
        case .shape(.ellipse): "Ellipse"
        case .shape(.diamond): "Diamond"
        case .arrow: "Arrow"
        case .pen: "Pen"
        }
    }

    /// The key that chooses it, while no text is being typed.
    var key: String {
        switch self {
        case .select: "V"
        case .card: "C"
        case .sticky: "S"
        case .shape(.rectangle): "R"
        case .shape(.ellipse): "O"
        case .shape(.diamond): "D"
        case .arrow: "A"
        case .pen: "P"
        }
    }

    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .card: "note.text"
        case .sticky: "note"
        case .shape(.rectangle): "rectangle"
        case .shape(.ellipse): "oval"
        case .shape(.diamond): "diamond"
        case .arrow: "arrow.up.right"
        case .pen: "pencil.tip"
        }
    }
}

extension BoardColor {
    var title: String {
        switch self {
        case .gray: "Grey"
        case .red: "Red"
        case .orange: "Orange"
        case .yellow: "Yellow"
        case .green: "Green"
        case .teal: "Teal"
        case .blue: "Blue"
        case .purple: "Purple"
        case .pink: "Pink"
        }
    }
}

// Whiteboards in a window: the menu bar's way to the one with the keyboard.
extension Workspace {
    /// A pane says which board it shows, or with `nil` that it shows none
    /// any longer.
    func register(_ board: WhiteboardController?, in leafID: String) {
        if boards[leafID]?.board === board, board != nil { return }
        boards[leafID] = board.map { WeakBoard(board: $0) }
    }

    /// The whiteboard in the pane with the keyboard, when that pane is
    /// showing one.
    var focusedBoard: WhiteboardController? {
        guard activeNote?.kind == .whiteboard else { return nil }
        return boards[tree.focusedLeafID]?.board
    }

    /// What the menu bar shows of that board. `nil` when the pane with the
    /// keyboard shows no whiteboard.
    var whiteboardState: WhiteboardState? {
        guard let board = focusedBoard else { return nil }
        let can = Set(BoardCommand.all.filter(board.canPerform).map(\.name))
        return WhiteboardState(tool: board.tool, can: can, zoom: board.zoom)
    }

    /// Pass a command on to the board with the keyboard. With none, nothing
    /// happens.
    func send(_ command: BoardCommand) {
        switch command {
        // Where to is the window's to ask.
        case .exportPDF: chooseWhiteboardExportDestination(.pdf)
        case .exportPNG: chooseWhiteboardExportDestination(.png)
        default: focusedBoard?.perform(command)
        }
    }
}
