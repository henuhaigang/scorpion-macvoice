import Foundation
import AppKit

enum AutoStartManager {
    static let label = "com.scorpion.macvoice"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents")
            .appendingPathComponent("\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enabled: Bool) {
        guard enabled else {
            runLaunchctl(["unload", plistURL.path])
            try? FileManager.default.removeItem(at: plistURL)
            return
        }

        guard let executable = Bundle.main.executableURL?.path else { return }
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [executable, "--daemon"],
            "RunAtLoad": true,
            "KeepAlive": ["SuccessfulExit": false],
            "ProcessType": "Interactive"
        ]
        guard let data = try? PropertyListSerialization.data(
            fromPropertyList: plist, format: .xml, options: 0
        ) else { return }

        try? FileManager.default.createDirectory(
            at: plistURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: plistURL)
        runLaunchctl(["unload", plistURL.path])
        runLaunchctl(["load", plistURL.path])
    }

    private static func runLaunchctl(_ arguments: [String]) {
        let process = Process()
        process.launchPath = "/bin/launchctl"
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }
}

final class MenuBarController {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let autoStartItem = NSMenuItem(
        title: "开机自启", action: #selector(toggleAutoStart), keyEquivalent: ""
    )

    private static func whiteIcon() -> NSImage? {
        guard let symbol = NSImage(systemSymbolName: "speaker.wave.2.fill", accessibilityDescription: nil) else {
            return nil
        }
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        symbol.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .destinationIn, fraction: 1)
        image.unlockFocus()
        image.isTemplate = false
        return image
    }

    init() {
        item.button?.image = Self.whiteIcon()
        item.button?.contentTintColor = .white

        autoStartItem.target = self
        let quitItem = NSMenuItem(title: "退出 MacVoice", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self

        let menu = NSMenu()
        menu.addItem(autoStartItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(quitItem)
        item.menu = menu
        refresh()
    }

    private func refresh() {
        autoStartItem.state = AutoStartManager.isEnabled ? .on : .off
    }

    @objc private func toggleAutoStart() {
        AutoStartManager.setEnabled(!AutoStartManager.isEnabled)
        refresh()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
