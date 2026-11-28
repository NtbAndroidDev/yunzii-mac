import Combine
import Foundation
import ServiceManagement

/// One "show this image at this time" rule.
struct ScheduleRule: Codable, Identifiable, Equatable {
    var id = UUID()
    var enabled = true
    var itemID: UUID?                       // nil = random pick from favourites
    var hour = 8
    var minute = 0
    var weekdays: Set<Int> = Set(1...7)     // ISO: 1 = Monday … 7 = Sunday
    var lastRun: Date?

    var timeText: String { String(format: "%02d:%02d", hour, minute) }
}

/// Pure scheduling maths (unit-tested).
enum ScheduleLogic {
    /// A missed rule still runs if the keyboard shows up within this window.
    static let catchUp: TimeInterval = 12 * 3600

    static func isoWeekday(_ d: Date, _ cal: Calendar = .current) -> Int {
        ((cal.component(.weekday, from: d) + 5) % 7) + 1
    }

    /// The rule's time on the given day, if the rule applies to that weekday.
    static func occurrence(_ r: ScheduleRule, on day: Date, _ cal: Calendar = .current) -> Date? {
        guard r.weekdays.contains(isoWeekday(day, cal)) else { return nil }
        return cal.date(bySettingHour: r.hour, minute: r.minute, second: 0, of: day)
    }

    static func isDue(_ r: ScheduleRule, now: Date, _ cal: Calendar = .current) -> Bool {
        guard r.enabled else { return false }
        // Today's slot, or yesterday's if we are just after midnight and still inside the catch-up window.
        for back in 0...1 {
            guard let day = cal.date(byAdding: .day, value: -back, to: now),
                  let t = occurrence(r, on: day, cal), t <= now, now.timeIntervalSince(t) <= catchUp else { continue }
            if (r.lastRun ?? .distantPast) < t { return true }
        }
        return false
    }

    static func nextRun(_ r: ScheduleRule, after now: Date, _ cal: Calendar = .current) -> Date? {
        guard r.enabled, !r.weekdays.isEmpty else { return nil }
        for d in 0...7 {
            guard let day = cal.date(byAdding: .day, value: d, to: now), let t = occurrence(r, on: day, cal) else { continue }
            if t > now { return t }
        }
        return nil
    }

    static let weekdayShort = ["T2", "T3", "T4", "T5", "T6", "T7", "CN"]
}

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}

enum Prefs {
    static let autoSyncKey = "autoSyncTimeOnConnect"
    static let maxWritesKey = "maxScheduledWritesPerDay"
    static var autoSync: Bool { UserDefaults.standard.object(forKey: autoSyncKey) as? Bool ?? true }
    static var maxWrites: Int { UserDefaults.standard.object(forKey: maxWritesKey) as? Int ?? 6 }
}

/// Runs scheduled uploads and the auto time-sync, independent of the main window.
@MainActor
final class Scheduler: ObservableObject {
    let model: AppModel
    let watcher: HIDWatcher
    private var timer: Timer?
    private var bag: Set<AnyCancellable> = []
    private var knownDevices = Set<Int>()

    init(model: AppModel, watcher: HIDWatcher) {
        self.model = model
        self.watcher = watcher
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        watcher.$devices
            .receive(on: DispatchQueue.main)
            .sink { [weak self] devs in self?.devicesChanged(devs) }
            .store(in: &bag)
    }

    // MARK: daily write budget (scheduled sends only)

    private var todayKey: String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return "scheduledWrites-" + f.string(from: Date())
    }
    var writesToday: Int { UserDefaults.standard.integer(forKey: todayKey) }
    private func countWrite() { UserDefaults.standard.set(writesToday + 1, forKey: todayKey) }

    // MARK: events

    private func devicesChanged(_ devs: [LCDDevice]) {
        let now = Set(devs.map(\.locationID))
        let added = now.subtracting(knownDevices)
        knownDevices = now
        guard !added.isEmpty else { return }
        // Give the keyboard a moment after plug-in, then sync the clock and catch up missed rules.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self else { return }
            if Prefs.autoSync, let d = self.watcher.device, !self.model.busy {
                self.model.run("Tự đồng bộ giờ", on: d, history: "Tự đồng bộ giờ") { dev, _ in
                    try dev.syncTime(); return "Đã tự đồng bộ giờ khi cắm bàn phím"
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self.tick() }
        }
    }

    func tick(now: Date = Date()) {
        guard let dev = watcher.device, !model.busy else { return }
        let store = Store.shared
        for r in store.schedules where ScheduleLogic.isDue(r, now: now) {
            store.updateSchedule(r.id) { $0.lastRun = now }
            if writesToday >= Prefs.maxWrites {
                store.log("Lịch đổi ảnh", "Bỏ qua lúc \(r.timeText): đã đạt giới hạn \(Prefs.maxWrites) lần ghi/ngày",
                          success: false, device: dev.name)
                continue
            }
            guard let item = pick(r) else {
                store.log("Lịch đổi ảnh", "Bỏ qua lúc \(r.timeText): không tìm thấy ảnh", success: false, device: dev.name)
                continue
            }
            countWrite()
            model.resend(item, device: dev, historyPrefix: "Lịch")
            return      // one upload at a time; the next tick handles any other due rule
        }
    }

    /// Runs a rule immediately (the "Chạy thử" button); does not count against the daily budget.
    func runNow(_ r: ScheduleRule) {
        guard let item = pick(r) else { model.notify("Không tìm thấy ảnh cho lịch này", error: true); return }
        model.resend(item, device: watcher.device, historyPrefix: "Lịch (thử)")
    }

    private func pick(_ r: ScheduleRule) -> LibraryItem? {
        let store = Store.shared
        if let id = r.itemID { return store.item(id) }
        let favs = store.items.filter(\.favorite)
        guard !favs.isEmpty else { return nil }
        // Avoid repeating whatever was sent last, when there is a choice.
        let lastSent = store.history.first { $0.action.contains("Gửi") && $0.success }?.itemID
        let pool = favs.count > 1 ? favs.filter { $0.id != lastSent } : favs
        return pool.randomElement()
    }

    func nextUp() -> (ScheduleRule, Date)? {
        Store.shared.schedules.compactMap { r in ScheduleLogic.nextRun(r, after: Date()).map { (r, $0) } }
            .min { $0.1 < $1.1 }
    }
}
