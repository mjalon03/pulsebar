import Darwin
import Foundation

public final class SystemSampler: @unchecked Sendable {
    private let lock = NSLock()
    private var previousCPU: CPUTicks?
    private var previousNetwork: NetworkCounters?

    public init() {}

    public func sample() -> SystemSnapshot {
        SystemSnapshot(
            cpu: sampleCPU(),
            memory: sampleMemory(),
            network: sampleNetwork(),
            disks: sampleDisks()
        )
    }

    public func sampleCPU() -> CPUSnapshot {
        guard let current = readCPUTicks() else {
            return CPUSnapshot(usagePercent: 0)
        }
        lock.lock()
        let previous = previousCPU
        previousCPU = current
        lock.unlock()

        guard let previous else {
            return CPUSnapshot(usagePercent: 0)
        }
        let user = current.user &- previous.user
        let system = current.system &- previous.system
        let idle = current.idle &- previous.idle
        let nice = current.nice &- previous.nice
        let total = user + system + idle + nice
        let busy = user + system + nice
        let percent = total == 0 ? 0 : Double(busy) / Double(total) * 100
        return CPUSnapshot(usagePercent: min(max(percent, 0), 100))
    }

    public func sampleMemory() -> MemorySnapshot {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
            }
        }

        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let page = UInt64(pageSize == 0 ? 4096 : pageSize)

        let total = physicalMemory()
        let used: UInt64
        if result == KERN_SUCCESS {
            let active = UInt64(stats.active_count)
            let wired = UInt64(stats.wire_count)
            let compressed = UInt64(stats.compressor_page_count)
            used = min(total, (active + wired + compressed) * page)
        } else {
            used = 0
        }

        let swap = swapUsage()
        return MemorySnapshot(
            usedBytes: used,
            totalBytes: total,
            swapUsedBytes: swap.used,
            swapTotalBytes: swap.total
        )
    }

    public func sampleNetwork() -> NetworkSnapshot {
        let current = readNetworkCounters()
        let now = Date()
        lock.lock()
        let previous = previousNetwork
        previousNetwork = NetworkCounters(received: current.received, sent: current.sent, at: now)
        lock.unlock()

        guard let previous else {
            return NetworkSnapshot(
                downloadBytesPerSecond: 0,
                uploadBytesPerSecond: 0,
                receivedBytes: current.received,
                sentBytes: current.sent
            )
        }
        let interval = max(now.timeIntervalSince(previous.at), 0.2)
        let down = counterDelta(current.received, previous.received)
        let up = counterDelta(current.sent, previous.sent)
        return NetworkSnapshot(
            downloadBytesPerSecond: Double(down) / interval,
            uploadBytesPerSecond: Double(up) / interval,
            receivedBytes: current.received,
            sentBytes: current.sent
        )
    }

    public func sampleDisks() -> [DiskVolume] {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeIsInternalKey,
            .volumeIsRemovableKey,
            .volumeIsEjectableKey,
            .volumeIsLocalKey,
            .volumeIsBrowsableKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ]
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) ?? []

        let dataVolume = urls.first { $0.path == "/System/Volumes/Data" }
        var volumes: [DiskVolume] = []

        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            if values.volumeIsLocal == false { continue }
            if values.volumeIsBrowsable == false { continue }
            let path = url.path
            if shouldSkipVolume(path: path, dataVolumePresent: dataVolume != nil) { continue }

            let total = UInt64(values.volumeTotalCapacity ?? 0)
            guard total > 0 else { continue }
            let important = values.volumeAvailableCapacityForImportantUsage ?? 0
            let availableRaw = important > 0 ? important : Int64(values.volumeAvailableCapacity ?? 0)
            let available = UInt64(max(availableRaw, 0))
            let used = total > available ? total - available : 0
            let name = values.volumeName ?? url.lastPathComponent
            let isInternal = values.volumeIsInternal ?? (path == "/" || path == "/System/Volumes/Data")
            let removable = (values.volumeIsRemovable ?? false) || (values.volumeIsEjectable ?? false)
            volumes.append(
                DiskVolume(
                    name: name,
                    path: path == "/System/Volumes/Data" ? "/" : path,
                    usedBytes: used,
                    totalBytes: total,
                    isInternal: isInternal && !removable,
                    isRemovable: removable || !isInternal
                )
            )
        }

        return volumes.sorted { lhs, rhs in
            if lhs.isInternal != rhs.isInternal { return lhs.isInternal && !rhs.isInternal }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
}

private struct CPUTicks {
    var user: UInt32
    var system: UInt32
    var idle: UInt32
    var nice: UInt32
}

private struct NetworkCounters {
    var received: UInt64
    var sent: UInt64
    var at: Date
}

private func readCPUTicks() -> CPUTicks? {
    var info = host_cpu_load_info()
    var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
            host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, rebound, &count)
        }
    }
    guard result == KERN_SUCCESS else { return nil }
    return CPUTicks(
        user: info.cpu_ticks.0,
        system: info.cpu_ticks.1,
        idle: info.cpu_ticks.2,
        nice: info.cpu_ticks.3
    )
}

private func physicalMemory() -> UInt64 {
    var size: UInt64 = 0
    var length = MemoryLayout<UInt64>.size
    let result = sysctlbyname("hw.memsize", &size, &length, nil, 0)
    return result == 0 ? size : 0
}

private func swapUsage() -> (used: UInt64, total: UInt64) {
    var usage = xsw_usage()
    var length = MemoryLayout<xsw_usage>.size
    let result = sysctlbyname("vm.swapusage", &usage, &length, nil, 0)
    guard result == 0 else { return (0, 0) }
    return (usage.xsu_used, usage.xsu_total)
}

private func readNetworkCounters() -> (received: UInt64, sent: UInt64) {
    var pointer: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&pointer) == 0, let first = pointer else { return (0, 0) }
    defer { freeifaddrs(pointer) }

    var received: UInt64 = 0
    var sent: UInt64 = 0
    var cursor: UnsafeMutablePointer<ifaddrs>? = first
    while let current = cursor {
        let interface = current.pointee
        defer { cursor = interface.ifa_next }
        guard let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK) else { continue }
        let name = String(cString: interface.ifa_name)
        if name == "lo0" || name.hasPrefix("utun") || name.hasPrefix("awdl") || name.hasPrefix("llw") || name.hasPrefix("bridge") {
            continue
        }
        guard let data = interface.ifa_data else { continue }
        let stats = data.assumingMemoryBound(to: if_data.self).pointee
        received += UInt64(stats.ifi_ibytes)
        sent += UInt64(stats.ifi_obytes)
    }
    return (received, sent)
}

private func counterDelta(_ current: UInt64, _ previous: UInt64) -> UInt64 {
    if current >= previous { return current - previous }
    // 32-bit interface counters wrap at 4 GiB.
    return (UInt64(UInt32.max) - previous) + current + 1
}

private func shouldSkipVolume(path: String, dataVolumePresent: Bool) -> Bool {
    if path == "/" { return dataVolumePresent }
    if path.hasPrefix("/System/Volumes/") && path != "/System/Volumes/Data" { return true }
    let skipped = ["Preboot", "Recovery", "VM", "Update", "xarts", "iSCPreboot", "Hardware", "Data"]
    if path.hasPrefix("/Volumes/") {
        let name = URL(fileURLWithPath: path).lastPathComponent
        if skipped.contains(name) { return true }
    }
    return false
}
