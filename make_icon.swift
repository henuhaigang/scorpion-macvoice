import AppKit
import Foundation

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1])

func render(_ size: Int) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    let background = NSBezierPath(roundedRect: rect, xRadius: CGFloat(size) * 0.22, yRadius: CGFloat(size) * 0.22)
    NSColor.systemBlue.setFill()
    background.fill()

    if let symbol = NSImage(systemSymbolName: "speaker.wave.2.fill", accessibilityDescription: nil) {
        let tinted = NSImage(size: symbol.size)
        tinted.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: symbol.size).fill()
        symbol.draw(in: NSRect(origin: .zero, size: symbol.size), from: .zero, operation: .destinationIn, fraction: 1)
        tinted.unlockFocus()

        let side = CGFloat(size) * 0.52
        let target = NSRect(
            x: (CGFloat(size) - side) / 2,
            y: (CGFloat(size) - side) / 2,
            width: side,
            height: side
        )
        tinted.draw(in: target)
    }
    image.unlockFocus()
    return image
}

func writePNG(_ size: Int, name: String) {
    let image = render(size)
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else { return }
    try? png.write(to: outputDir.appendingPathComponent(name))
}

try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
writePNG(16, name: "icon_16x16.png")
writePNG(32, name: "icon_16x16@2x.png")
writePNG(32, name: "icon_32x32.png")
writePNG(64, name: "icon_32x32@2x.png")
writePNG(128, name: "icon_128x128.png")
writePNG(256, name: "icon_128x128@2x.png")
writePNG(256, name: "icon_256x256.png")
writePNG(512, name: "icon_256x256@2x.png")
writePNG(512, name: "icon_512x512.png")
writePNG(1024, name: "icon_512x512@2x.png")
