import AppKit
import SwiftUI

/// Shows the top apps below the menu bar text and reports a click on any point of them.
final class TopAppsHostView: NSHostingView<TopAppsView> {
    var onClick: () -> Void = {}

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    /// The first click counts, although the app is not active.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {} // Needed to get `mouseUp`.

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick() }
    }
}
