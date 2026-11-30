import AppKit
import CoreGraphics

private final class LevelBarView: NSView {
    var level: Float = 0 {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.height / 2
        NSColor.white.withAlphaComponent(0.25).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()

        let width = bounds.width * CGFloat(min(max(level, 0), 1))
        guard width > 0 else { return }
        NSColor.white.withAlphaComponent(0.95).setFill()
        let filled = NSRect(x: 0, y: 0, width: width, height: bounds.height)
        NSBezierPath(roundedRect: filled, xRadius: radius, yRadius: radius).fill()
    }
}

final class VolumeHUD {
    private var window: NSWindow?
    private var iconView: NSImageView?
    private var barView: LevelBarView?
    private var percentLabel: NSTextField?
    private var hideTimer: Timer?

    func show(text: String, level: Float) {
        if window == nil { buildWindow() }
        guard let window else { return }

        let muted = text.contains("静音")
        let symbol = muted ? "speaker.slash.fill" : (level <= 0 ? "speaker.fill" : "speaker.wave.2.fill")
        iconView?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        iconView?.contentTintColor = .labelColor
        barView?.level = muted ? 0 : level
        percentLabel?.stringValue = muted ? "静音" : "\(Int(level * 100))%"

        Self.place(window)
        window.alphaValue = 1
        window.orderFrontRegardless()
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 1.3, repeats: false) { [weak self] _ in
            self?.window?.alphaValue = 0
        }
    }

    private static func place(_ window: NSWindow) {
        let size = window.frame.size
        let screen = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
        let origin = NSPoint(x: screen.maxX - size.width - 20, y: screen.maxY - size.height - 50)
        window.setFrame(NSRect(origin: origin, size: size), display: false)
    }

    private func buildWindow() {
        let size = NSSize(width: 280, height: 56)
        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 14
        effect.layer?.masksToBounds = true

        let icon = NSImageView(frame: NSRect(x: 18, y: 16, width: 24, height: 24))
        icon.imageScaling = .scaleProportionallyUpOrDown
        effect.addSubview(icon)

        let bar = LevelBarView(frame: NSRect(x: 54, y: 26, width: 168, height: 5))
        effect.addSubview(bar)

        let label = NSTextField(frame: NSRect(x: 228, y: 17, width: 40, height: 22))
        label.isBezeled = false
        label.drawsBackground = false
        label.isEditable = false
        label.isSelectable = false
        label.alignment = .right
        label.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        label.textColor = .labelColor
        effect.addSubview(label)

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.contentView = effect
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.ignoresMouseEvents = true
        window.alphaValue = 0
        Self.place(window)

        self.window = window
        self.iconView = icon
        self.barView = bar
        self.percentLabel = label
    }
}
