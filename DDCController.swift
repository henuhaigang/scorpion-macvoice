import Foundation
import CoreGraphics
import IOKit

typealias IOAVServiceRef = CFTypeRef

@_silgen_name("IOAVServiceCreateWithLocation")
func avServiceCreateWithLocation(_ allocator: CFAllocator?, _ location: UInt32) -> Unmanaged<CFTypeRef>?

@_silgen_name("IOAVServiceCreateWithService")
func avServiceCreateWithService(_ allocator: CFAllocator?, _ service: io_service_t) -> Unmanaged<CFTypeRef>?

@_silgen_name("IOAVServiceCreate")
func avServiceCreate(_ allocator: CFAllocator?) -> Unmanaged<CFTypeRef>?

@_silgen_name("IOAVServiceReadI2C")
func avServiceReadI2C(
    _ service: IOAVServiceRef,
    _ chipAddress: UInt32,
    _ offset: UInt32,
    _ buffer: UnsafeMutableRawPointer,
    _ size: UInt32
) -> IOReturn

@_silgen_name("IOAVServiceWriteI2C")
func avServiceWriteI2C(
    _ service: IOAVServiceRef,
    _ chipAddress: UInt32,
    _ offset: UInt32,
    _ buffer: UnsafeRawPointer,
    _ size: UInt32
) -> IOReturn

enum DDC {
    static let chipAddress: UInt32 = 0x37
    static let dataAddress: UInt32 = 0x51
    static let volumeVCP: UInt8 = 0x62
}

final class DDCController {
    private let queue = DispatchQueue(label: "com.macvoice.ddc")
    private var service: IOAVServiceRef?
    private var maxValue: UInt16 = 100
    private var cachedFraction: Float = 0

    @discardableResult
    func connect() -> Bool {
        queue.sync {
            service = Self.createService()
            guard service != nil else { return false }
            if let feature = Self.readFeature(service!, vcp: DDC.volumeVCP) {
                maxValue = feature.max > 0 ? feature.max : 100
                cachedFraction = Float(feature.current) / Float(maxValue)
            }
            return true
        }
    }

    var isAvailable: Bool {
        queue.sync { service != nil }
    }

    var volume: Float {
        queue.sync { cachedFraction }
    }

    @discardableResult
    func refresh() -> Bool {
        queue.sync {
            guard let service else { return false }
            guard let feature = Self.readFeature(service, vcp: DDC.volumeVCP) else { return false }
            maxValue = feature.max > 0 ? feature.max : 100
            cachedFraction = Float(feature.current) / Float(maxValue)
            return true
        }
    }

    @discardableResult
    func setVolume(_ fraction: Float) -> Bool {
        queue.sync {
            guard let service else { return false }
            let clamped = min(max(fraction, 0), 1)
            let value = UInt16(round(clamped * Float(maxValue)))
            guard Self.writeFeature(service, vcp: DDC.volumeVCP, value: value) else { return false }
            cachedFraction = Float(value) / Float(maxValue)
            return true
        }
    }

    private static func createService() -> IOAVServiceRef? {
        if let service = avServiceCreateWithLocation(kCFAllocatorDefault, 0) {
            return service.takeRetainedValue()
        }
        if let service = externalProxyService(),
           let created = avServiceCreateWithService(kCFAllocatorDefault, service) {
            IOObjectRelease(service)
            return created.takeRetainedValue()
        }
        return avServiceCreate(kCFAllocatorDefault)?.takeRetainedValue()
    }

    private static func externalProxyService() -> io_service_t? {
        guard let matching = IOServiceMatching("DCPAVServiceProxy") else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == kIOReturnSuccess else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var candidate: io_service_t = 0
        var service = IOIteratorNext(iterator)
        while service != 0 {
            let location = IORegistryEntryCreateCFProperty(
                service, "Location" as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue() as? String
            if location == "External" {
                candidate = service
                break
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return candidate == 0 ? nil : candidate
    }

    private static func checksum(_ bytes: [UInt8]) -> UInt8 {
        bytes.reduce(UInt8(0)) { $0 ^ $1 }
    }

    private static func writeBytes(_ service: IOAVServiceRef, _ bytes: [UInt8]) -> Bool {
        let packet = bytes
        var status: IOReturn = kIOReturnError
        for _ in 0..<3 {
            packet.withUnsafeBytes { buffer in
                status = avServiceWriteI2C(
                    service,
                    DDC.chipAddress,
                    DDC.dataAddress,
                    buffer.baseAddress!,
                    UInt32(buffer.count)
                )
            }
            if status != kIOReturnSuccess { return false }
            usleep(10_000)
        }
        return true
    }

    private static func writeFeature(_ service: IOAVServiceRef, vcp: UInt8, value: UInt16) -> Bool {
        var packet: [UInt8] = [
            0x84, 0x03, vcp, UInt8(value >> 8), UInt8(value & 0xFF), 0
        ]
        packet[5] = checksum([0x6E, 0x51] + Array(packet[0..<5]))
        guard writeBytes(service, packet) else { return false }
        usleep(150_000)
        return true
    }

    private static func readFeature(_ service: IOAVServiceRef, vcp: UInt8) -> (current: UInt16, max: UInt16)? {
        var request: [UInt8] = [0x82, 0x01, vcp, 0]
        request[3] = checksum([0x6E, 0x51] + Array(request[0..<3]))

        for _ in 0..<5 {
            guard writeBytes(service, request) else { continue }
            usleep(120_000)

            var reply = [UInt8](repeating: 0, count: 11)
            var status: IOReturn = kIOReturnError
            reply.withUnsafeMutableBytes { buffer in
                status = avServiceReadI2C(
                    service,
                    DDC.chipAddress,
                    0,
                    buffer.baseAddress!,
                    UInt32(buffer.count)
                )
            }
            guard status == kIOReturnSuccess,
                  reply[0] == 0x6E,
                  reply[2] == 0x02,
                  reply[4] == vcp,
                  checksum([0x6F, 0x51] + Array(reply[1..<10])) == reply[10] else {
                usleep(50_000)
                continue
            }
            let maximum = (UInt16(reply[6]) << 8) | UInt16(reply[7])
            let current = (UInt16(reply[8]) << 8) | UInt16(reply[9])
            return (current, maximum)
        }
        return nil
    }
}
