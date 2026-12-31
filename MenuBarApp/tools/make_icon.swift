// Draws the app icon at every size: swift tools/make_icon.swift Sources/Assets.xcassets/AppIcon.appiconset
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
var images: [[String: String]] = []

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let s = CGFloat(pixels) / 1024
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let plate = NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s),
                                 xRadius: 185 * s, yRadius: 185 * s)
        NSGradient(starting: NSColor(calibratedRed: 0.16, green: 0.42, blue: 0.86, alpha: 1),
                   ending: NSColor(calibratedRed: 0.08, green: 0.20, blue: 0.48, alpha: 1))!.draw(in: plate, angle: -90)
        let config = NSImage.SymbolConfiguration(pointSize: 420 * s, weight: .medium)
            .applying(.init(paletteColors: [.white]))
        let dog = NSImage(systemSymbolName: "dog.fill", accessibilityDescription: nil)!.withSymbolConfiguration(config)!
        let fit = 560 * s / max(dog.size.width, dog.size.height)
        let size = NSSize(width: dog.size.width * fit, height: dog.size.height * fit)
        dog.draw(in: NSRect(x: 512 * s - size.width / 2, y: 512 * s - size.height / 2, width: size.width, height: size.height))
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try! rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try! JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: folder.appendingPathComponent("Contents.json"))
