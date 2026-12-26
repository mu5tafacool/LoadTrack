// Draws the app icon: swift scripts/make-icon.swift
import AppKit

let folder = "App/Assets.xcassets/AppIcon.appiconset"
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func draw(pixels: Int) throws {
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0)!.retagging(with: .sRGB)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    let scale = NSAffineTransform()
    scale.scale(by: CGFloat(pixels) / 1024)
    scale.concat()

    // Apple's icon grid: an 824 point tile in a 1024 point image.
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: color(0x1B1B1E), ending: color(0x37373C))!.draw(in: tile, angle: 90)

    // CPU, GPU and RAM, in the colors of the panel.
    for (index, bar) in [(0x0A84FF, 0.5), (0xFF9F0A, 1.0), (0x30D158, 0.72)].enumerated() {
        let x = 282 + CGFloat(index) * 170
        for (height, fill) in [(1.0, color(0x505056)), (bar.1, color(bar.0))] {
            fill.setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: 282, width: 120, height: 460 * height), xRadius: 60, yRadius: 60).fill()
        }
    }
    NSGraphicsContext.current?.flushGraphics()
    try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(pixels).png"))
}

for pixels in [16, 32, 64, 128, 256, 512, 1024] { try draw(pixels: pixels) }
let images = [16, 32, 128, 256, 512].flatMap { size in
    [1, 2].map { ["idiom": "mac", "size": "\(size)x\(size)", "scale": "\($0)x", "filename": "\(size * $0).png"] }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: URL(fileURLWithPath: "\(folder)/Contents.json"))
