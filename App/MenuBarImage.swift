import AppKit

/// The menu bar values in one narrow column: names on the left, percentages on the right.
@MainActor
enum MenuBarImage {
    /// Fixed, so the other menu bar items stay in place when a value changes.
    static let width = ceil(text("CPU \(percent(1))", size: maxFontSize).size().width)
    private static let maxFontSize = 9.0

    static func make(rows: [(name: String, value: String)], height: Double) -> NSImage {
        // Smaller text on displays with a lower menu bar, so all rows fit.
        let rowHeight = min(10, height / Double(rows.count))
        let fontSize = min(maxFontSize, rowHeight * 0.9)
        let lines = rows.map { (name: text($0.name, size: fontSize), value: text($0.value, size: fontSize)) }
        let capHeight = font(size: fontSize).capHeight
        let bottom = (height - rowHeight * Double(rows.count - 1) - capHeight) / 2

        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            for (index, line) in lines.enumerated() {
                let baseline = bottom + rowHeight * Double(lines.count - 1 - index)
                // Without line options, the point is the start of the baseline.
                line.name.draw(with: NSRect(x: 0, y: baseline, width: 0, height: 0))
                line.value.draw(with: NSRect(x: width - line.value.size().width, y: baseline, width: 0, height: 0))
            }
            return true
        }
        image.isTemplate = true // macOS picks the color for a light or dark menu bar.
        return image
    }

    private static func font(size: Double) -> NSFont { .monospacedDigitSystemFont(ofSize: size, weight: .medium) }

    private static func text(_ string: String, size: Double) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [.font: font(size: size)])
    }
}
