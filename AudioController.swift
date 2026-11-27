import Foundation
import CoreAudio
import AudioToolbox

struct AudioDeviceInfo {
    let id: AudioDeviceID
    let name: String
    let uid: String
}

final class AudioController {
    var onDevicesChanged: (() -> Void)?

    private static let deviceListener: AudioObjectPropertyListenerProc = { _, _, _, userData in
        guard let userData else { return noErr }
        let controller = Unmanaged<AudioController>.fromOpaque(userData).takeUnretainedValue()
        controller.onDevicesChanged?()
        return noErr
    }

    private var listening = false

    func startDeviceListener() {
        guard !listening else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectAddPropertyListener(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            Self.deviceListener,
            Unmanaged.passUnretained(self).toOpaque()
        )
        listening = status == noErr
    }

    func listDevices() -> [AudioDeviceInfo] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size
        ) == noErr else { return [] }

        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids
        ) == noErr else { return [] }

        return ids.compactMap { id in
            guard isOutputDevice(id), let name = stringValue(id, selector: kAudioObjectPropertyName) else {
                return nil
            }
            let uid = stringValue(id, selector: kAudioDevicePropertyDeviceUID) ?? ""
            return AudioDeviceInfo(id: id, name: name, uid: uid)
        }
    }

    func targetDevice(keywords: [String]) -> AudioDeviceInfo? {
        let devices = listDevices()
        for keyword in keywords where !keyword.isEmpty {
            if let match = devices.first(where: { $0.name.localizedCaseInsensitiveContains(keyword) }) {
                return match
            }
        }
        guard let defaultID = defaultOutputID() else { return nil }
        if let match = devices.first(where: { $0.id == defaultID }) { return match }
        return AudioDeviceInfo(
            id: defaultID,
            name: stringValue(defaultID, selector: kAudioObjectPropertyName) ?? "Default Output",
            uid: ""
        )
    }

    func defaultOutputID() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var id: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id
        ) == noErr else { return nil }
        return id
    }

    @discardableResult
    func setDefaultOutput(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = id
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        return AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, size, &deviceID
        ) == noErr
    }

    func volume(for id: AudioDeviceID) -> Float? {
        var total: Float32 = 0
        var count = 0
        for element in volumeElements(for: id) {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: element
            )
            var value: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { continue }
            total += value
            count += 1
        }
        return count > 0 ? total / Float(count) : nil
    }

    @discardableResult
    func setVolume(_ value: Float, for id: AudioDeviceID) -> Bool {
        let clamped = min(max(value, 0), 1)
        var changed = false
        for element in volumeElements(for: id) {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: element
            )
            var scalar = clamped
            let size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectSetPropertyData(id, &address, 0, nil, size, &scalar) == noErr { changed = true }
        }
        return changed
    }

    func supportsMute(for id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        return AudioObjectHasProperty(id, &address)
    }

    func isMuted(for id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return false }
        return value != 0
    }

    @discardableResult
    func setMuted(_ muted: Bool, for id: AudioDeviceID) -> Bool {
        var changed = false
        for element in volumeElements(for: id) {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: element
            )
            var value: UInt32 = muted ? 1 : 0
            let size = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectSetPropertyData(id, &address, 0, nil, size, &value) == noErr { changed = true }
        }
        return changed
    }

    private func isOutputDevice(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr else { return false }
        return size > 0
    }

    private func volumeElements(for id: AudioDeviceID) -> [AudioObjectPropertyElement] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(id, &address) { return [kAudioObjectPropertyElementMain] }
        return [1, 2]
    }

    private func stringValue(_ id: AudioObjectID, selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return nil }
        var value: Unmanaged<CFString>?
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }
}
