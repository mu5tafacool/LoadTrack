import AppKit
import SwiftUI

/// Shows the panel's content and lets the user drag the panel from any point of it.
final class PanelHostView: NSHostingView<PanelView> {
    /// All clicks go to this view, so no text or graph inside can block a drag.
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    /// Dragging works at once, without a first click to activate the panel.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override var mouseDownCanMoveWindow: Bool { false } // `mouseDown` does it.

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            rightMouseDown(with: event) // Control-click is a right click on the Mac.
        } else {
            window?.performDrag(with: event)
        }
    }

    /// The same menu as in the menu bar, wherever the panel is right-clicked.
    override func rightMouseDown(with event: NSEvent) {
        if let menu { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }
}
