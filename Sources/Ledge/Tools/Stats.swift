import Darwin
import SwiftUI

/// CPU, memory and network, sampled every 2 seconds while the stats tab is open.
@Observable @MainActor
final class SystemStats {
    private(set) var cpu: Double?
    private(set) var memoryUsed: Double = 0 // bytes
    let memoryTotal = Double(ProcessInfo.processInfo.physicalMemory)
    private(set) var download: Double = 0 // bytes per second
    private(set) var upload: Double = 0
    private(set) var battery: (percent: Int, onPower: Bool)?

    @ObservationIgnored private var lastTicks: (busy: UInt64, total: UInt64)?
    @ObservationIgnored private var lastBytes: [String: (received: UInt32, sent: UInt32)] = [:]
    @ObservationIgnored private var lastSample: Date?

    func sample() {
        let now = Date.now
        if let ticks = Self.cpuTicks() {
            if let lastTicks, ticks.total > lastTicks.total {
                cpu = Double(ticks.busy - lastTicks.busy) / Double(ticks.total - lastTicks.total)
            }
            lastTicks = ticks
        }
        memoryUsed = Self.memoryUsed() ?? memoryUsed
        let bytes = Self.interfaceBytes()
        if let lastSample, now > lastSample {
            let seconds = now.timeIntervalSince(lastSample)
            // The kernel's per-interface counters are 32-bit and wrap, so subtract with wrapping.
            let deltas = bytes.compactMap { name, value in lastBytes[name].map { (value.received &- $0.received, value.sent &- $0.sent) } }
            download = Double(deltas.reduce(0) { $0 + UInt64($1.0) }) / seconds
            upload = Double(deltas.reduce(0) { $0 + UInt64($1.1) }) / seconds
        }
        lastBytes = bytes
        lastSample = now
        battery = Alerts.battery()
    }

    private static func cpuTicks() -> (busy: UInt64, total: UInt64)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let user = UInt64(info.cpu_ticks.0), system = UInt64(info.cpu_ticks.1), idle = UInt64(info.cpu_ticks.2), nice = UInt64(info.cpu_ticks.3)
        return (user + system + nice, user + system + idle + nice)
    }

    /// "Memory Used" the way Activity Monitor counts it: app memory + wired + compressed.
    private static func memoryUsed() -> Double? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let pages = UInt64(info.internal_page_count) - UInt64(info.purgeable_count) + UInt64(info.wire_count) + UInt64(info.compressor_page_count)
        return Double(pages * UInt64(vm_kernel_page_size))
    }

    private static func interfaceBytes() -> [String: (received: UInt32, sent: UInt32)] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [:] }
        defer { freeifaddrs(first) }
        var bytes: [String: (received: UInt32, sent: UInt32)] = [:]
        for pointer in sequence(first: first, next: { $0?.pointee.ifa_next }) {
            guard let entry = pointer?.pointee, let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  let data = entry.ifa_data?.assumingMemoryBound(to: if_data.self).pointee else { continue }
            let name = String(cString: entry.ifa_name)
            guard !name.hasPrefix("lo") else { continue } // loopback isn't network traffic
            bytes[name] = (data.ifi_ibytes, data.ifi_obytes)
        }
        return bytes
    }
}

struct StatsView: View {
    let stats: SystemStats
    let usage: Usage

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Meter(name: "CPU", icon: "cpu-linear", fraction: stats.cpu, value: stats.cpu.map { "\(Int(($0 * 100).rounded()))%" } ?? "")
                Meter(name: "Memory", icon: "server-square-linear", fraction: stats.memoryUsed / stats.memoryTotal,
                      detail: String(format: "%.1f of %.0f GB", stats.memoryUsed / 1_073_741_824, stats.memoryTotal / 1_073_741_824),
                      value: "\(Int((stats.memoryUsed / stats.memoryTotal * 100).rounded()))%")
            }
            HStack(spacing: 8) {
                if let battery = stats.battery {
                    Meter(name: "Battery", icon: battery.onPower ? "battery-charge-linear" : "battery-full-linear", fraction: Double(battery.percent) / 100, warnsWhenFull: false,
                          detail: battery.onPower ? "On power" : "", value: "\(battery.percent)%")
                }
                Meter(name: "Network", icon: "earth-linear", fraction: nil, detail: "↑ \(Self.rate(stats.upload))", value: "↓ \(Self.rate(stats.download))")
            }
            if usage.showsAny {
                HStack(spacing: 8) {
                    if usage.showsClaude { Meter(name: "Claude", icon: "claude-logo", reading: usage.claude) }
                    if usage.showsCodex { Meter(name: "Codex", icon: "codex-logo", reading: usage.codex) }
                }
            }
        }
        .task {
            usage.refresh()
            while !Task.isCancelled {
                stats.sample()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        rateFormatter.string(fromByteCount: Int64(bytesPerSecond)) + "/s"
    }

    private static let rateFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .binary
        formatter.allowsNonnumericFormatting = false // "0 KB", not "Zero KB"
        formatter.allowedUnits = [.useKB, .useMB, .useGB] // "0 KB/s", never "0 bytes/s"
        return formatter
    }()
}

/// One reading on its own tile: a ring around its icon shows the level and turns orange near full.
struct Meter: View {
    let name: String
    var icon: String?
    /// Nil for readings with no ceiling, like network speed: the ring stays empty.
    var fraction: Double?
    var warnsWhenFull = true
    var detail = ""
    var value = ""
    var note: String?

    var body: some View {
        let level = min(1, max(0, fraction ?? 0))
        let warns = warnsWhenFull && level >= 0.9
        HStack(spacing: 10) {
            ZStack {
                Circle().stroke(Palette.rail, lineWidth: 3)
                Circle()
                    .trim(from: 0, to: level)
                    .stroke(warns ? Palette.warning : Palette.paper, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90)) // from the top, clockwise
                    .opacity(level > 0 ? 1 : 0)
                if let icon { Icon(name: icon, size: 14).foregroundStyle(Palette.graphite) }
            }
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(Typeface.headline).foregroundStyle(Palette.paper)
                if let line = note ?? (detail.isEmpty ? nil : detail) {
                    Text(line).font(Typeface.caption.monospacedDigit()).foregroundStyle(Palette.graphite)
                }
            }
            Spacer(minLength: 4)
            Text(value)
                .font(Typeface.heading.monospacedDigit())
                .foregroundStyle(warns ? Palette.warning : Palette.paper)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .frame(maxWidth: .infinity)
        .frame(height: 52)
        .tile(radius: 20)
        .animation(Motion.easeOut(0.25), value: level)
        .accessibilityElement(children: .combine)
    }
}

extension Meter {
    /// A Claude or Codex plan limit.
    init(name: String, icon: String? = nil, reading: UsageReading) {
        switch reading {
        case .loading:
            self.init(name: name, icon: icon, fraction: nil)
        case .unavailable(let note):
            self.init(name: name, icon: icon, fraction: nil, note: note)
        case .limit(let limit):
            self.init(name: name, icon: icon, fraction: limit.percent / 100,
                      detail: limit.resetsAt.map { "Resets in " + Self.until($0) } ?? "",
                      value: "\(Int(limit.percent.rounded()))%")
        }
    }

    private static func until(_ date: Date) -> String {
        let minutes = max(0, Int(date.timeIntervalSinceNow / 60))
        if minutes >= 1440 { return "\(minutes / 1440)d \(minutes % 1440 / 60)h" }
        if minutes >= 60 { return "\(minutes / 60)h \(minutes % 60)m" }
        return "\(minutes)m"
    }
}
