import Darwin
import Foundation

struct NetworkBytes: Equatable {
    var received: UInt64 = 0
    var sent: UInt64 = 0
}

/// Counts the bytes that go through the network hardware (Wi-Fi, Ethernet).
/// VPN traffic also passes through it, so VPN interfaces are left out to not count it twice.
struct NetworkReader {
    /// macOS gives apps only the lower 32 bits, so the counters start again every 4 GB.
    struct Counters: Equatable {
        var received: UInt32
        var sent: UInt32
    }

    /// By interface index, which is new for an adapter that is plugged in again.
    private var last: [UInt16: Counters]?

    /// Bytes since the previous call. Call it often enough that less than 4 GB can pass in between.
    mutating func read() -> NetworkBytes {
        guard let current = Self.counters() else { return NetworkBytes() }
        defer { last = current }
        return last.map { Self.bytes(from: $0, to: current) } ?? NetworkBytes()
    }

    static func bytes(from earlier: [UInt16: Counters], to current: [UInt16: Counters]) -> NetworkBytes {
        current.reduce(into: NetworkBytes()) { sum, interface in
            guard let start = earlier[interface.key] else { return }
            sum.received += UInt64(interface.value.received &- start.received)
            sum.sent += UInt64(interface.value.sent &- start.sent)
        }
    }

    static func counters() -> [UInt16: Counters]? {
        var request = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var size = 0
        guard sysctl(&request, 6, nil, &size, nil, 0) == 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&request, 6, &buffer, &size, nil, 0) == 0 else { return nil }

        var result: [UInt16: Counters] = [:]
        buffer.withUnsafeBytes { bytes in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= size {
                let length = Int(bytes.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard length > 0 else { break }
                defer { offset += length }
                guard bytes[offset + 3] == UInt8(RTM_IFINFO2), offset + MemoryLayout<if_msghdr2>.size <= size else { continue }
                let message = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                guard isHardware(message.ifm_index) else { continue }
                result[message.ifm_index] = Counters(received: UInt32(truncatingIfNeeded: message.ifm_data.ifi_ibytes),
                                                     sent: UInt32(truncatingIfNeeded: message.ifm_data.ifi_obytes))
            }
        }
        return result
    }

    private static func isHardware(_ index: UInt16) -> Bool {
        var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
        guard if_indextoname(UInt32(index), &name) != nil else { return false }
        return name[0] == 101 && name[1] == 110 // "en"
    }
}

/// The total of one day. It starts again at midnight.
struct NetworkUsage: Codable, Equatable {
    private(set) var received: UInt64 = 0
    private(set) var sent: UInt64 = 0
    private var updated = Date.distantPast

    mutating func add(_ bytes: NetworkBytes, at now: Date = .now, calendar: Calendar = .current) {
        if !calendar.isDate(updated, inSameDayAs: now) { self = NetworkUsage() }
        received += bytes.received
        sent += bytes.sent
        updated = now
    }
}
