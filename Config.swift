import Foundation

struct HotKeyBinding: Codable {
    var keyCode: UInt32
    var modifiers: [String]
}

struct AppConfig: Codable {
    var deviceNameKeywords: [String]
    var volumeStep: Double
    var autoSwitchToMonitor: Bool
    var showHUD: Bool
    var interceptSystemVolumeKeys: Bool?
    var volumeUp: HotKeyBinding
    var volumeDown: HotKeyBinding
    var mute: HotKeyBinding

    static let `default` = AppConfig(
        deviceNameKeywords: ["a27u", "redmi", "mi monitor"],
        volumeStep: 0.05,
        autoSwitchToMonitor: true,
        showHUD: true,
        interceptSystemVolumeKeys: true,
        volumeUp: HotKeyBinding(keyCode: 126, modifiers: ["control", "option"]),
        volumeDown: HotKeyBinding(keyCode: 125, modifiers: ["control", "option"]),
        mute: HotKeyBinding(keyCode: 49, modifiers: ["control", "option"])
    )

    init(
        deviceNameKeywords: [String],
        volumeStep: Double,
        autoSwitchToMonitor: Bool,
        showHUD: Bool,
        interceptSystemVolumeKeys: Bool?,
        volumeUp: HotKeyBinding,
        volumeDown: HotKeyBinding,
        mute: HotKeyBinding
    ) {
        self.deviceNameKeywords = deviceNameKeywords
        self.volumeStep = volumeStep
        self.autoSwitchToMonitor = autoSwitchToMonitor
        self.showHUD = showHUD
        self.interceptSystemVolumeKeys = interceptSystemVolumeKeys
        self.volumeUp = volumeUp
        self.volumeDown = volumeDown
        self.mute = mute
    }

    enum CodingKeys: String, CodingKey {
        case deviceNameKeywords
        case volumeStep
        case autoSwitchToMonitor
        case showHUD
        case interceptSystemVolumeKeys
        case volumeUp
        case volumeDown
        case mute
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        deviceNameKeywords = try container.decode([String].self, forKey: .deviceNameKeywords)
        volumeStep = try container.decode(Double.self, forKey: .volumeStep)
        autoSwitchToMonitor = try container.decode(Bool.self, forKey: .autoSwitchToMonitor)
        showHUD = try container.decode(Bool.self, forKey: .showHUD)
        interceptSystemVolumeKeys = try container.decodeIfPresent(Bool.self, forKey: .interceptSystemVolumeKeys) ?? true
        volumeUp = try container.decode(HotKeyBinding.self, forKey: .volumeUp)
        volumeDown = try container.decode(HotKeyBinding.self, forKey: .volumeDown)
        mute = try container.decode(HotKeyBinding.self, forKey: .mute)
    }
}

enum LastVolume {
    static var value: Float {
        get {
            let stored = UserDefaults.standard.float(forKey: "MacVoiceLastVolume")
            return stored > 0 ? stored : 0.5
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "MacVoiceLastVolume")
        }
    }
}

enum ConfigStore {
    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MacVoice", isDirectory: true)
    }

    static var fileURL: URL {
        directory.appendingPathComponent("config.json")
    }

    static func load() -> AppConfig {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) else {
            return .default
        }
        return decoded
    }

    static func ensureExists() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard !FileManager.default.fileExists(atPath: fileURL.path) else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(AppConfig.default) else { return }
        try? data.write(to: fileURL)
    }
}
