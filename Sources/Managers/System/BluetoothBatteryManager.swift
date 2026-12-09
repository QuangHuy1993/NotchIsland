import Foundation
import IOKit
import Observation

/// Battery percentage of a connected Bluetooth HID peripheral (AirPods, Mouse, Keyboard).
struct BluetoothDeviceBattery: Identifiable, Sendable, Equatable {
    let id: String
    let name: String
    let batteryPercent: Int

    var symbolName: String {
        let lower = name.lowercased()
        if lower.contains("airpods") { return "airpodspro" }
        if lower.contains("mouse") { return "computermouse.fill" }
        if lower.contains("keyboard") { return "keyboard.fill" }
        if lower.contains("trackpad") { return "rectangle.and.hand.point.up.left.filled" }
        return "battery.100"
    }
}

/// Reads connected Bluetooth device battery levels from IORegistry on a sparse 60s interval.
@MainActor
@Observable
final class BluetoothBatteryManager {
    // MARK: - Properties

    private(set) var devices: [BluetoothDeviceBattery] = []

    var isEnabled: Bool {
        didSet {
            userDefaults.set(isEnabled, forKey: DefaultsKey.enabled)
            if isEnabled {
                start()
            } else {
                teardown()
            }
        }
    }

    private let userDefaults: UserDefaults
    @ObservationIgnored private let taskBox = TaskBox()

    private enum DefaultsKey {
        static let enabled = "notchisland.bluetooth.enabled"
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

    /// Performs an initial read and starts sparse 60s background updates.
    func start() {
        guard isEnabled else { return }
        refresh()
        taskBox.pollTask?.cancel()
        taskBox.pollTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(60))
                    guard !Task.isCancelled, let self, self.isEnabled else { return }
                    self.refresh()
                } catch {
                    return
                }
            }
        }
    }

    /// Stops periodic polling.
    func teardown() {
        taskBox.pollTask?.cancel()
        taskBox.pollTask = nil
        if !isEnabled {
            devices = []
        }
    }

    /// Queries IORegistry (`AppleDeviceManagementHIDEventService`) for connected Bluetooth battery percentages.
    func refresh() {
        guard isEnabled else {
            devices = []
            return
        }

        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("AppleDeviceManagementHIDEventService"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS
        else {
            devices = []
            return
        }
        defer { IOObjectRelease(iterator) }

        var found: [BluetoothDeviceBattery] = []
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            defer {
                IOObjectRelease(entry)
                entry = IOIteratorNext(iterator)
            }

            guard let percentObj = IORegistryEntryCreateCFProperty(entry, "BatteryPercent" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber else {
                continue
            }
            let product = (IORegistryEntryCreateCFProperty(entry, "Product" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String)
                ?? "Bluetooth Device"
            let serial = (IORegistryEntryCreateCFProperty(entry, "SerialNumber" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String)
                ?? product

            found.append(
                BluetoothDeviceBattery(
                    id: serial,
                    name: product,
                    batteryPercent: max(0, min(100, percentObj.intValue))
                )
            )
        }
        devices = found
    }
}
