import Darwin
import Foundation
import IOKit
import Observation

/// Snapshot of system resource utilization.
struct SystemStatsSnapshot: Sendable, Equatable {
    let cpuUsagePercent: Double
    let gpuUsagePercent: Double?
    let memoryUsedGB: Double
    let memoryTotalGB: Double
    let networkDownKBps: Double
    let networkUpKBps: Double

    static let empty = SystemStatsSnapshot(
        cpuUsagePercent: 0,
        gpuUsagePercent: nil,
        memoryUsedGB: 0,
        memoryTotalGB: Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0,
        networkDownKBps: 0,
        networkUpKBps: 0
    )
}

/// Lazily polls CPU, RAM, and network throughput ONLY while the Monitor UI is actively visible.
@MainActor
@Observable
final class SystemStatsManager {
    // MARK: - Properties

    private(set) var snapshot: SystemStatsSnapshot = .empty
    private(set) var isMonitoringActive = false

    var isEnabled: Bool {
        didSet {
            userDefaults.set(isEnabled, forKey: DefaultsKey.enabled)
            if !isEnabled {
                setMonitoringActive(false)
            }
        }
    }

    private let userDefaults: UserDefaults
    private var prevCPUTicks: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)?
    private var prevNetBytes: (rx: UInt64, tx: UInt64, timestamp: Date)?

    @ObservationIgnored private let taskBox = TaskBox()

    private enum DefaultsKey {
        static let enabled = "notchisland.monitor.enabled"
    }

    private final class TaskBox: @unchecked Sendable {
        var pollTask: Task<Void, Never>?
    }

    // MARK: - Lifecycle

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        if userDefaults.object(forKey: DefaultsKey.enabled) == nil {
            self.isEnabled = true
        } else {
            self.isEnabled = userDefaults.bool(forKey: DefaultsKey.enabled)
        }
    }

    deinit {
        taskBox.pollTask?.cancel()
    }

    // MARK: - Public Methods

    /// Starts or stops lazy polling depending on whether the Monitor UI is currently visible.
    func setMonitoringActive(_ active: Bool) {
        let shouldRun = active && isEnabled
        guard shouldRun != isMonitoringActive else { return }
        isMonitoringActive = shouldRun

        if shouldRun {
            sampleOnce()
            startPolling()
        } else {
            taskBox.pollTask?.cancel()
            taskBox.pollTask = nil
        }
    }

    /// Captures a single CPU/RAM/Network sample immediately.
    func sampleOnce(now: Date = .now) {
        let result = Self.captureOffMain(
            now: now,
            prevCPU: prevCPUTicks,
            prevNet: prevNetBytes,
            fallbackCPU: snapshot.cpuUsagePercent
        )
        prevCPUTicks = result.nextCPU
        prevNetBytes = result.nextNet
        snapshot = result.snapshot
    }

    // MARK: - Private Sampling

    private func startPolling() {
        taskBox.pollTask?.cancel()
        taskBox.pollTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(2))
                    guard !Task.isCancelled, let self, self.isMonitoringActive else { return }
                    let prevCPU = self.prevCPUTicks
                    let prevNet = self.prevNetBytes
                    let fallbackCPU = self.snapshot.cpuUsagePercent
                    let result = await Task.detached(priority: .utility) {
                        Self.captureOffMain(prevCPU: prevCPU, prevNet: prevNet, fallbackCPU: fallbackCPU)
                    }.value
                    guard !Task.isCancelled, self.isMonitoringActive else { return }
                    self.prevCPUTicks = result.nextCPU
                    self.prevNetBytes = result.nextNet
                    self.snapshot = result.snapshot
                } catch {
                    return
                }
            }
        }
    }

    private nonisolated static func captureOffMain(
        now: Date = .now,
        prevCPU: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)?,
        prevNet: (rx: UInt64, tx: UInt64, timestamp: Date)?,
        fallbackCPU: Double
    ) -> (
        snapshot: SystemStatsSnapshot,
        nextCPU: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)?,
        nextNet: (rx: UInt64, tx: UInt64, timestamp: Date)?
    ) {

        // CPU
        var loadInfo = host_cpu_load_info()
        var cpuCount = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let cpuRes = withUnsafeMutablePointer(to: &loadInfo) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(cpuCount)) { intPtr in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, intPtr, &cpuCount)
            }
        }
        var cpuPercent = fallbackCPU
        var nextCPU = prevCPU
        if cpuRes == KERN_SUCCESS {
            let user = UInt64(loadInfo.cpu_ticks.0)
            let system = UInt64(loadInfo.cpu_ticks.1)
            let idle = UInt64(loadInfo.cpu_ticks.2)
            let nice = UInt64(loadInfo.cpu_ticks.3)
            nextCPU = (user, system, idle, nice)
            if let prev = prevCPU {
                let dUser = user &- prev.user
                let dSys = system &- prev.system
                let dIdle = idle &- prev.idle
                let dNice = nice &- prev.nice
                let total = dUser &+ dSys &+ dIdle &+ dNice
                if total > 0 {
                    cpuPercent = min(100, max(0, Double(dUser &+ dSys &+ dNice) / Double(total) * 100.0))
                } else {
                    cpuPercent = 0
                }
            } else {
                cpuPercent = 0
            }
        }

        // GPU
        var gpuPercent: Double?
        var iterator: io_iterator_t = 0
        if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS {
            defer { IOObjectRelease(iterator) }
            var service = IOIteratorNext(iterator)
            while service != 0 {
                defer {
                    IOObjectRelease(service)
                    service = IOIteratorNext(iterator)
                }
                var propsRef: Unmanaged<CFMutableDictionary>?
                if IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                   let props = propsRef?.takeRetainedValue() as? [String: Any],
                   let stats = props["PerformanceStatistics"] as? [String: Any] {
                    if let util = stats["Device Utilization %"] as? NSNumber {
                        gpuPercent = min(100, max(0, util.doubleValue))
                        break
                    }
                    if let util = stats["GPU Activity(%)"] as? NSNumber {
                        gpuPercent = min(100, max(0, util.doubleValue))
                        break
                    }
                }
            }
        }

        // Memory (Activity Monitor Memory Used formula)
        let totalGB = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0
        var usedGB: Double = 0
        var vmStats = vm_statistics64()
        var vmCount = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let vmRes = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &vmCount)
            }
        }
        if vmRes == KERN_SUCCESS {
            var pageSize: vm_size_t = 4096
            host_page_size(mach_host_self(), &pageSize)
            let pageBytes = Double(pageSize)
            let appPages = vmStats.internal_page_count >= vmStats.purgeable_count
                ? (vmStats.internal_page_count - vmStats.purgeable_count)
                : vmStats.internal_page_count
            let appMemory = Double(appPages) * pageBytes
            let wired = Double(vmStats.wire_count) * pageBytes
            let compressed = Double(vmStats.compressor_page_count) * pageBytes
            usedGB = min(totalGB, (appMemory + wired + compressed) / 1_073_741_824.0)
        }

        // Network
        var downKBps: Double = 0
        var upKBps: Double = 0
        var nextNet = prevNet
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr {
            defer { freeifaddrs(ifaddrPtr) }
            var totalRx: UInt64 = 0
            var totalTx: UInt64 = 0
            var cursor: UnsafeMutablePointer<ifaddrs>? = first
            while let addr = cursor {
                if let dataPtr = addr.pointee.ifa_data,
                   addr.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK) {
                    let name = String(cString: addr.pointee.ifa_name)
                    if !name.hasPrefix("lo") {
                        let netData = dataPtr.assumingMemoryBound(to: if_data.self).pointee
                        totalRx &+= UInt64(netData.ifi_ibytes)
                        totalTx &+= UInt64(netData.ifi_obytes)
                    }
                }
                cursor = addr.pointee.ifa_next
            }
            nextNet = (totalRx, totalTx, now)
            if let prev = prevNet {
                let dt = now.timeIntervalSince(prev.timestamp)
                if dt > 0.1 {
                    let dRx = totalRx >= prev.rx ? Double(totalRx - prev.rx) : 0
                    let dTx = totalTx >= prev.tx ? Double(totalTx - prev.tx) : 0
                    downKBps = dRx / 1024.0 / dt
                    upKBps = dTx / 1024.0 / dt
                }
            }
        }

        return (
            SystemStatsSnapshot(
                cpuUsagePercent: cpuPercent,
                gpuUsagePercent: gpuPercent,
                memoryUsedGB: usedGB,
                memoryTotalGB: totalGB,
                networkDownKBps: downKBps,
                networkUpKBps: upKBps
            ),
            nextCPU,
            nextNet
        )
    }
}
