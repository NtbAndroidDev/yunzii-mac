import Foundation
import IOKit.ps

/// Battery level of a YUNZII keyboard paired over Bluetooth LE.
///
/// The stock firmware has no USB/VIA command for the battery, but over BLE the keyboard exposes the standard
/// Battery Service and macOS publishes it as an "accessory" power source (what `pmset -g accps` lists).
/// So this only works while the keyboard is connected by Bluetooth, not over the cable or 2.4G dongle.
struct KeyboardBattery: Equatable, Identifiable {
    let id: String          // accessory identifier
    let name: String
    let percent: Int
    let charging: Bool
}

enum BatteryReader {
    private typealias CopyByType = @convention(c) (Int32) -> Unmanaged<CFTypeRef>?
    private static let kIOPSSourceForAccessories: Int32 = 4

    /// IOPSCopyPowerSourcesByType is exported by IOKit but not in the public headers; IOPSCopyPowerSourcesInfo
    /// only returns the Mac's own battery/UPS.
    private static let copyByType: CopyByType? = {
        guard let h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let sym = dlsym(h, "IOPSCopyPowerSourcesByType") else { return nil }
        return unsafeBitCast(sym, to: CopyByType.self)
    }()

    static func read() -> [KeyboardBattery] {
        guard let copy = copyByType, let blob = copy(kIOPSSourceForAccessories)?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return [] }
        return list.compactMap { ps in
            guard let d = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                  let vid = d[kIOPSVendorIDKey] as? Int, LCD.vendorIDs.contains(vid),
                  let cur = d[kIOPSCurrentCapacityKey] as? Int else { return nil }
            let max = (d[kIOPSMaxCapacityKey] as? Int).flatMap { $0 > 0 ? $0 : nil } ?? 100
            let charging = (d[kIOPSIsChargingKey] as? Bool)
                ?? ((d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue)
            let name = d[kIOPSNameKey] as? String ?? "YUNZII"
            let id = d["Accessory Identifier"] as? String ?? (d[kIOPSPowerSourceIDKey] as? Int).map(String.init) ?? name
            return KeyboardBattery(id: id, name: name, percent: min(100, cur * 100 / max), charging: charging)
        }
    }
}

/// Polls BatteryReader while a view shows it (macOS refreshes BLE battery levels only every few minutes anyway).
final class BatteryMonitor: ObservableObject {
    @Published private(set) var batteries: [KeyboardBattery] = []
    private var timer: Timer?

    func start() {
        refresh()
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func stop() { timer?.invalidate(); timer = nil }

    func refresh() {
        let now = BatteryReader.read()
        if now != batteries { batteries = now }
    }

    static func symbol(_ b: KeyboardBattery) -> String {
        if b.charging { return "battery.100percent.bolt" }
        switch b.percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}
