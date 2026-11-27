import Foundation
import AppKit
import CoreAudio
import ApplicationServices
import Darwin

enum Output {
    static func line(_ text: String = "") {
        print(text)
        fflush(stdout)
    }
}

func usage() {
    Output.line("""
    MacVoice - 用键盘快捷键控制显示器/系统音量

    用法:
      macvoice                 启动后台服务（等同于 --daemon）
      macvoice --daemon        启动后台服务并监听全局快捷键
      macvoice --devices       列出所有音频输出设备
      macvoice --status        显示当前音量控制通道和音量
      macvoice --set 65        设置音量为 65%（优先 DDC，回退 CoreAudio）
      macvoice --mute          静音
      macvoice --unmute        取消静音
      macvoice --toggle        切换静音
      macvoice --ddc           读取显示器 DDC/CI 音量
      macvoice --ddc-set 65    直接通过 DDC/CI 设置显示器音量
      macvoice --config        显示配置文件路径和内容
      macvoice --request-accessibility  申请拦截键盘音量键所需权限
      macvoice --watch-keys [秒]  诊断：记录键盘按键代码
      macvoice --autostart on|off  设置开机自启
      macvoice --help          显示帮助

    键盘音量键（已自动接管）:
      Fn + F9          静音 / 取消静音
      Fn + F10         音量减少
      Fn + F11         音量增加

    备用快捷键:
      Control + Option + 上箭头   音量增加
      Control + Option + 下箭头   音量减少
      Control + Option + M        静音切换

    配置文件: ~/Library/Application Support/MacVoice/config.json
    """)
}

final class Daemon {
    private let config: AppConfig
    private let audio = AudioController()
    private let ddc = DDCController()
    private let hud = VolumeHUD()
    private let hotkeys = HotKeyManager()
    private var interceptor: SystemKeyInterceptor?
    private var menuBar: MenuBarController?
    private var useDDC = false

    init(config: AppConfig) {
        self.config = config
    }

    func start() {
        _ = NSApplication.shared
        NSApplication.shared.setActivationPolicy(.accessory)
        menuBar = MenuBarController()

        audio.onDevicesChanged = { [weak self] in self?.handleDevicesChanged() }
        audio.startDeviceListener()
        refreshDDC()

        let up = HotKeyModifier.flags(config.volumeUp.modifiers)
        let down = HotKeyModifier.flags(config.volumeDown.modifiers)
        let mute = HotKeyModifier.flags(config.mute.modifiers)

        let upOK = hotkeys.register(keyCode: config.volumeUp.keyCode, modifiers: up) { [weak self] in
            self?.adjustVolume(by: 1)
        }
        let downOK = hotkeys.register(keyCode: config.volumeDown.keyCode, modifiers: down) { [weak self] in
            self?.adjustVolume(by: -1)
        }
        let muteOK = hotkeys.register(keyCode: config.mute.keyCode, modifiers: mute) { [weak self] in
            self?.toggleMute()
        }

        if config.interceptSystemVolumeKeys != false {
            let systemKeys = SystemKeyInterceptor { [weak self] action in
                switch action {
                case .volumeUp: self?.adjustVolume(by: 1)
                case .volumeDown: self?.adjustVolume(by: -1)
                case .mute: self?.toggleMute()
                }
            }
            if systemKeys.start() {
                interceptor = systemKeys
                Output.line("已通过事件拦截接管音量键，系统原生弹窗已屏蔽")
            } else if systemKeys.startHID() {
                interceptor = systemKeys
                Output.line("已通过 HID 接管音量键（原生弹窗需辅助功能权限才能屏蔽）")
            } else {
                registerNativeVolumeHotkeys()
                Output.line("无法监听键盘音量键，已启用备用快捷键")
            }
        }

        Output.line("MacVoice 已启动")
        Output.line("控制通道: \(useDDC ? "DDC/CI (显示器)" : "CoreAudio")")
        Output.line("音量+ : \(HotKeyModifier.names(up)) + keyCode \(config.volumeUp.keyCode)  \(upOK ? "OK" : "失败")")
        Output.line("音量- : \(HotKeyModifier.names(down)) + keyCode \(config.volumeDown.keyCode)  \(downOK ? "OK" : "失败")")
        Output.line("静音  : \(HotKeyModifier.names(mute)) + keyCode \(config.mute.keyCode)  \(muteOK ? "OK" : "失败")")
    }

    private func registerNativeVolumeHotkeys() {
        hotkeys.register(keyCode: 72, modifiers: 0) { [weak self] in self?.adjustVolume(by: 1) }
        hotkeys.register(keyCode: 73, modifiers: 0) { [weak self] in self?.adjustVolume(by: -1) }
        hotkeys.register(keyCode: 74, modifiers: 0) { [weak self] in self?.toggleMute() }
        hotkeys.register(keyCode: 111, modifiers: 0) { [weak self] in self?.adjustVolume(by: 1) }
        hotkeys.register(keyCode: 103, modifiers: 0) { [weak self] in self?.adjustVolume(by: 1) }
        hotkeys.register(keyCode: 109, modifiers: 0) { [weak self] in self?.adjustVolume(by: -1) }
        hotkeys.register(keyCode: 101, modifiers: 0) { [weak self] in self?.toggleMute() }
    }

    private func handleDevicesChanged() {
        refreshDDC()
        syncDefaultDevice()
    }

    private func refreshDDC() {
        useDDC = ddc.connect()
        if useDDC {
            ddc.refresh()
            if ddc.volume > 0 { LastVolume.value = ddc.volume }
        }
    }

    private func syncDefaultDevice() {
        guard config.autoSwitchToMonitor,
              let target = audio.targetDevice(keywords: config.deviceNameKeywords),
              audio.defaultOutputID() != target.id else { return }
        if audio.setDefaultOutput(target.id) {
            Output.line("已切换默认输出: \(target.name)")
        }
    }

    private func adjustVolume(by direction: Float) {
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            guard let self else { return }
            let current = self.currentVolumeValue()
            let next = min(max(current + Float(self.config.volumeStep) * direction, 0), 1)
            self.applyVolume(next)
            if next > 0 { LastVolume.value = next }
            Output.line("音量 -> \(Int(next * 100))%")
            DispatchQueue.main.async {
                self.present(text: "音量 \(Int(next * 100))%", level: next)
            }
        }
    }

    private func toggleMute() {
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            guard let self else { return }
            let current = self.currentVolumeValue()
            let muted = current <= 0.001
            let target = muted ? LastVolume.value : 0
            self.applyVolume(target)
            Output.line(muted ? "静音" : "取消静音 -> \(Int(target * 100))%")
            DispatchQueue.main.async {
                self.present(
                    text: muted ? "音量 \(Int(target * 100))%" : "已静音",
                    level: muted ? target : 0
                )
            }
        }
    }

    private func currentVolumeValue() -> Float {
        if useDDC { return ddc.volume }
        guard let device = audio.targetDevice(keywords: config.deviceNameKeywords) else { return 0 }
        return audio.volume(for: device.id) ?? 0
    }

    private func applyVolume(_ value: Float) {
        if useDDC {
            ddc.setVolume(value)
            return
        }
        guard let device = audio.targetDevice(keywords: config.deviceNameKeywords) else { return }
        audio.setVolume(value, for: device.id)
    }

    private func present(text: String, level: Float) {
        guard config.showHUD else { return }
        hud.show(text: text, level: level)
    }
}

var daemonRef: Daemon?

private let daemonLockURL = ConfigStore.directory.appendingPathComponent("daemon.lock")

private func daemonIsRunning(_ pid: Int32) -> Bool {
    kill(pid, 0) == 0
}

private func acquireDaemonLock() -> Bool {
    if let data = try? Data(contentsOf: daemonLockURL),
       let text = String(data: data, encoding: .utf8),
       let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)),
       pid > 0, pid != getpid(), daemonIsRunning(pid) {
        return false
    }
    try? FileManager.default.createDirectory(at: ConfigStore.directory, withIntermediateDirectories: true)
    try? "\(getpid())".write(to: daemonLockURL, atomically: true, encoding: .utf8)
    return true
}

private func releaseDaemonLock() {
    guard let data = try? Data(contentsOf: daemonLockURL),
          let text = String(data: data, encoding: .utf8),
          let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)),
          pid == getpid() else { return }
    try? FileManager.default.removeItem(at: daemonLockURL)
}

func startDaemon() {
    guard acquireDaemonLock() else {
        Output.line("MacVoice 已在运行")
        exit(0)
    }
    _ = atexit { releaseDaemonLock() }
    ConfigStore.ensureExists()
    let daemon = Daemon(config: ConfigStore.load())
    daemonRef = daemon
    daemon.start()
    NSApplication.shared.run()
}

func printDevices() {
    let devices = AudioController().listDevices()
    guard !devices.isEmpty else {
        Output.line("未找到音频输出设备")
        return
    }
    let audio = AudioController()
    for device in devices {
        let volume = audio.volume(for: device.id).map { String(format: "%.0f%%", $0 * 100) } ?? "N/A"
        Output.line("[\(device.id)] \(device.name)  音量: \(volume)  UID: \(device.uid)")
    }
}

func printStatus() {
    let config = ConfigStore.load()
    let audio = AudioController()
    let ddc = DDCController()
    let connected = ddc.connect()
    if connected {
        Output.line("控制通道 : DDC/CI (显示器)")
        Output.line("显示器音量: \(Int(ddc.volume * 100))%")
    } else {
        Output.line("控制通道 : CoreAudio")
    }
    guard let target = audio.targetDevice(keywords: config.deviceNameKeywords) else {
        Output.line("未找到目标输出设备")
        return
    }
    let defaultID = audio.defaultOutputID()
    let volume = audio.volume(for: target.id).map { String(format: "%.0f%%", $0 * 100) } ?? "N/A（该设备无软件音量属性，由显示器 DDC/CI 控制）"
    Output.line("音频设备 : \(target.name) [\(target.id)]")
    Output.line("默认输出 : \(defaultID.map(String.init) ?? "N/A")")
    Output.line("设备音量 : \(volume)")
    Output.line("静音状态 : \(audio.isMuted(for: target.id) ? "静音" : "正常")")
    Output.line("配置文件 : \(ConfigStore.fileURL.path)")
}

func setVolume(_ raw: String) {
    guard let value = Double(raw), value >= 0, value <= 100 else {
        Output.line("音量必须是 0 到 100 之间的数字")
        return
    }
    if value > 0 { LastVolume.value = Float(value / 100) }
    let ddc = DDCController()
    if ddc.connect() && ddc.setVolume(Float(value / 100)) {
        Output.line("显示器音量已设为 \(Int(value))%")
        return
    }
    let config = ConfigStore.load()
    let audio = AudioController()
    guard let target = audio.targetDevice(keywords: config.deviceNameKeywords) else {
        Output.line("未找到目标输出设备")
        return
    }
    if audio.setVolume(Float(value / 100), for: target.id) {
        Output.line("\(target.name) 音量已设为 \(Int(value))%")
    } else {
        Output.line("无法设置音量：该设备没有软件音量属性，请确认显示器已开启 DDC/CI")
    }
}

func changeMute(_ mode: String) {
    let ddc = DDCController()
    if ddc.connect() {
        let current = ddc.volume
        if current > 0 { LastVolume.value = current }
        let muted: Bool
        switch mode {
        case "--mute": muted = true
        case "--unmute": muted = false
        default: muted = current <= 0.001
        }
        let target = muted ? 0 : LastVolume.value
        ddc.setVolume(target)
        Output.line(muted ? "显示器已静音" : "显示器已取消静音（音量 \(Int(target * 100))%）")
        return
    }
    let config = ConfigStore.load()
    let audio = AudioController()
    guard let target = audio.targetDevice(keywords: config.deviceNameKeywords) else {
        Output.line("未找到目标输出设备")
        return
    }
    let muted: Bool
    switch mode {
    case "--mute": muted = true
    case "--unmute": muted = false
    default: muted = !audio.isMuted(for: target.id)
    }
    if audio.setMuted(muted, for: target.id) {
        Output.line("\(target.name) \(muted ? "已静音" : "已取消静音")")
    } else {
        Output.line("该设备不支持静音属性，请使用 --set 0 或 --set 50")
    }
}

func printDDCStatus() {
    let ddc = DDCController()
    guard ddc.connect() else {
        Output.line("未找到可用的显示器 DDC/CI 通道")
        return
    }
    guard ddc.refresh() else {
        Output.line("DDC/CI 通道可用，但读取音量失败（请确认显示器已开启 DDC/CI）")
        return
    }
    Output.line("显示器音量: \(Int(ddc.volume * 100))%")
}

func printConfig() {
    ConfigStore.ensureExists()
    Output.line(ConfigStore.fileURL.path)
    if let data = try? Data(contentsOf: ConfigStore.fileURL), let text = String(data: data, encoding: .utf8) {
        Output.line(text)
    } else {
        Output.line("配置文件尚不存在，启动一次后台服务后会自动创建。")
    }
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case nil, "--daemon":
    startDaemon()
case "--help", "-h":
    usage()
case "--devices":
    printDevices()
case "--status":
    printStatus()
case "--set":
    if arguments.count > 1 { setVolume(arguments[1]) } else { usage() }
case "--ddc-set":
    if arguments.count > 1, let value = Double(arguments[1]), value >= 0, value <= 100 {
        let ddc = DDCController()
        if ddc.connect() && ddc.setVolume(Float(value / 100)) {
            Output.line("显示器音量已设为 \(Int(value))%")
        } else {
            Output.line("DDC/CI 设置失败")
        }
    } else {
        Output.line("音量必须是 0 到 100 之间的数字")
        usage()
    }
case "--ddc":
    printDDCStatus()
case "--mute", "--unmute", "--toggle":
    changeMute(arguments[0])
case "--autostart":
    if arguments.count > 1, arguments[1] == "on" || arguments[1] == "off" {
        AutoStartManager.setEnabled(arguments[1] == "on")
        Output.line("开机自启已\(arguments[1] == "on" ? "开启" : "关闭")")
    } else {
        Output.line("用法: macvoice --autostart on|off")
    }
case "--config":
    printConfig()
case "--watch-keys":
    let logger = KeyLogger()
    guard logger.start() else {
        Output.line("无法创建按键监听，请先运行 --request-accessibility")
        exit(1)
    }
    let seconds = arguments.count > 1 ? (Double(arguments[1]) ?? 30) : 30
    Output.line("开始记录按键 \(Int(seconds)) 秒，请按你的音量键")
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { exit(0) }
    CFRunLoopRun()
case "--request-accessibility":
    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
    let trusted = AXIsProcessTrustedWithOptions(options)
    Output.line(trusted ? "辅助功能权限已就绪" : "请在 系统设置 > 隐私与安全性 > 辅助功能 中允许 MacVoice，然后重启服务")
default:
    Output.line("未知参数: \(arguments[0])")
    usage()
}
