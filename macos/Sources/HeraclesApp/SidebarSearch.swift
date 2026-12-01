import AppKit
import SwiftUI

/// The search field over the sidebar: the system's own, with what is typed
/// handed on as it is typed.
///
/// SwiftUI puts a search field above a list in a sidebar by itself. The
/// sidebar's list is the system's outline view, which SwiftUI does not
/// count as one, so the field is placed here.
@MainActor
final class SidebarSearchController: NSObject, NSSearchFieldDelegate {
    let field = SidebarSearchFieldView()
    var changed: @MainActor (String) -> Void

    init(placeholder: String, changed: @escaping @MainActor (String) -> Void) {
        self.changed = changed
        super.init()
        field.placeholderString = placeholder
        field.delegate = self
        // The button that empties the field sends the action and types nothing.
        field.target = self
        field.action = #selector(searched)
    }

    /// Show text that was set from outside the field.
    func show(_ text: String) {
        if field.stringValue != text { field.stringValue = text }
    }

    func controlTextDidChange(_ notification: Notification) {
        changed(field.stringValue)
    }

    @objc private func searched() {
        changed(field.stringValue)
    }
}

/// A search field that takes the keyboard when the person asks it to, and
/// not by being the first field in a window that opens.
final class SidebarSearchFieldView: NSSearchField {
    /// The event being handled now. A test supplies its own.
    var currentEvent: () -> NSEvent? = { NSApp.currentEvent }

    /// A click in the field or a key that moves to it is asking. A window
    /// handing the keyboard to its first field, as one does when it opens,
    /// is not: nothing is being handled then, or nothing of the person's.
    override func becomeFirstResponder() -> Bool {
        switch currentEvent()?.type {
        case .leftMouseDown, .keyDown: super.becomeFirstResponder()
        default: false
        }
    }
}

/// The search field, as SwiftUI places it.
struct SidebarSearchField: NSViewRepresentable {
    @Binding var text: String
    var placeholder = "Search notes"

    func makeCoordinator() -> SidebarSearchController {
        SidebarSearchController(placeholder: placeholder) { _ in }
    }

    func makeNSView(context: Context) -> NSSearchField {
        context.coordinator.field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        let text = $text
        context.coordinator.changed = { typed in
            if text.wrappedValue != typed { text.wrappedValue = typed }
        }
        context.coordinator.show(self.text)
    }
}
