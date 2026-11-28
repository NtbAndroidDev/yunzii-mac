// End-to-end tests against a real, USB-connected AL80. Run with ./device-test.sh <picture-file>.
// Everything it changes is restored (lighting is never saved, the keymap key is put back);
// the picture upload replaces the current picture and is recorded in the real library/history.
// Animations are NOT touched (they would overwrite the factory GIF / boot animation).

import AppKit

@MainActor
enum R {
    static var passed = 0, failed = 0
    static func check(_ ok: Bool, _ what: String) {
        if ok { passed += 1; print("  ✓ \(what)") } else { failed += 1; print("  ✗ \(what)") }
    }
    static func pump(_ seconds: Double = 60, until cond: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !cond() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        return cond()
    }
    /// Runs blocking device work on its queue while keeping the main run loop (HID callbacks) alive.
    static func io<T>(_ dev: LCDDevice, _ work: @escaping @Sendable (LCDDevice) throws -> T) -> Result<T, Error> {
        var out: Result<T, Error>?
        dev.io.async {
            let r = Result { try work(dev) }
            DispatchQueue.main.async { out = r }
        }
        _ = pump(120) { out != nil }
        return out ?? .failure(LCDError(message: "timeout"))
    }
}

@main
struct DeviceTest {
    static func main() {
        _ = NSApplication.shared
        let picture = CommandLine.arguments.dropFirst().first
        MainActor.assumeIsolated { run(picture) }
        let (p, f) = MainActor.assumeIsolated { (R.passed, R.failed) }
        print("\n\(f == 0 ? "✅" : "❌") \(p) passed, \(f) failed")
        exit(f == 0 ? 0 : 1)
    }

    @MainActor static func run(_ picture: String?) {
        let watcher = HIDWatcher()
        guard R.pump(5, until: { watcher.device != nil }), let dev = watcher.device else {
            print("✗ không thấy bàn phím"); R.failed += 1; return
        }
        print("• Thiết bị: \(dev.name) pid=0x\(String(dev.pid, radix: 16)) màn \(dev.size.w)x\(dev.size.h)")
        let model = AppModel()
        let store = Store.shared
        let scheduler = Scheduler(model: model, watcher: watcher)   // sees the keyboard "plug in" → auto time sync

        print("• Tự đồng bộ giờ khi cắm")
        R.check(R.pump(10) { store.history.first?.action == "Tự đồng bộ giờ" && !model.busy },
                "tự đồng bộ giờ khi phát hiện bàn phím")

        // 1. Simple commands through the app's job runner (history is recorded).
        print("• Lệnh cơ bản")
        let h0 = store.history.count
        model.run("Đồng bộ giờ", on: dev, history: "Đồng bộ giờ") { d, _ in try d.syncTime(); return "Đã đồng bộ giờ" }
        R.check(R.pump { !model.busy } && model.status == "Đã đồng bộ giờ", "đồng bộ giờ")
        model.switchPage(.home, device: dev)
        R.check(R.pump { !model.busy } && model.status.hasPrefix("Đã chuyển"), "chuyển trang Home")
        R.check(store.history.count == h0 + 2 && store.history.first?.success == true, "lịch sử ghi 2 thao tác")

        // 2. Picture upload end-to-end (load → render → upload → library + history).
        if let picture {
            print("• Gửi ảnh tĩnh: \(URL(fileURLWithPath: picture).lastPathComponent)")
            model.load([URL(fileURLWithPath: picture)], device: dev)
            R.check(R.pump(10) { !model.preview.isEmpty }, "đọc + dựng ảnh 96x160")
            let n0 = store.items.count
            let t0 = Date()
            model.upload(device: dev)
            R.check(model.uploading, "lớp phủ tiến trình bật khi gửi")
            R.check(R.pump(60) { !model.busy }, "gửi xong trong \(Int(Date().timeIntervalSince(t0)))s")
            R.check(model.status == "Đã gửi ảnh lên bàn phím", "trạng thái: \(model.status)")
            R.check(store.items.count == n0 + 1, "ảnh được lưu vào thư viện")
            R.check(store.history.first?.itemID == store.items.first?.id, "lịch sử liên kết ảnh trong thư viện")
            R.check(model.toast?.isError == false, "hiện thông báo thành công")

            // 3. Re-send from the library.
            print("• Gửi lại từ thư viện")
            if let item = store.items.first {
                model.resend(item, device: dev)
                R.check(R.pump(60) { !model.busy } && model.status == "Đã gửi ảnh lên bàn phím", "gửi lại: \(model.status)")
                R.check(store.item(item.id)?.uploads == 2, "bộ đếm số lần gửi = 2")

                print("• Lịch tự động")
                let cal = Calendar.current
                let past = Date().addingTimeInterval(-60)
                let rule = ScheduleRule(itemID: item.id, hour: cal.component(.hour, from: past),
                                        minute: cal.component(.minute, from: past), weekdays: Set(1...7))
                store.addSchedule(rule)
                R.check(ScheduleLogic.isDue(rule, now: Date()), "lịch đến hạn")
                scheduler.tick()
                R.check(model.busy, "lịch bắt đầu gửi")
                R.check(R.pump(60) { !model.busy } && store.history.first?.action == "Lịch: Gửi ảnh tĩnh" && store.history.first?.success == true,
                        "lịch gửi xong, lịch sử: \(store.history.first?.action ?? "-")")
                R.check(store.schedules.first { $0.id == rule.id }?.lastRun != nil, "ghi nhận lần chạy")
                let n = store.history.count
                scheduler.tick()
                R.check(!model.busy && store.history.count == n, "không gửi lại lần hai trong cùng ngày")
                store.deleteSchedule(rule.id)
                store.delete(item.id)   // don't leave test copies in the real library
            }
        }

        // 4. Lighting: change brightness, verify, restore (never saved to EEPROM).
        print("• Đèn RGB (đổi rồi trả lại, không lưu)")
        switch R.io(dev, { try $0.readLighting(channel: 3) }) {
        case .success(let l?):
            let target = l.brightness > 60 ? l.brightness - 40 : l.brightness + 40
            let r = R.io(dev) { d -> Int in
                try d.setLighting(channel: 3, value: 1, [UInt8(target)])
                return try d.readLighting(channel: 3)?.brightness ?? -1
            }
            let got = (try? r.get()) ?? -1
            R.check(abs(got - target) <= 4, "đặt độ sáng \(l.brightness) → \(target), đọc lại \(got) (firmware làm tròn)")
            let back = R.io(dev) { d -> LCDDevice.Lighting? in try restoreBrightness(d, to: l.brightness) }
            let b = (try? back.get()) ?? nil
            R.check(b.map { abs($0.brightness - l.brightness) <= 4 && $0.effect == l.effect && $0.hue == l.hue } ?? false,
                    "đã trả đèn về như cũ (độ sáng \(b?.brightness ?? -1))")
        default:
            R.check(false, "đọc đèn")
        }

        // 5. Keymap: flip an unused (transparent) key on the last layer, verify, restore.
        print("• Keymap (đổi 1 phím trống ở layer cuối rồi trả lại)")
        let res = R.io(dev) { d -> (Int, KeyPos, UInt16, UInt16, UInt16)? in
            let layer = try d.layerCount() - 1
            for k in AL80Layout.keys {
                let old = try d.keycode(layer: layer, row: k.row, col: k.col)
                guard old == 0x01 else { continue }
                try d.setKeycode(layer: layer, row: k.row, col: k.col, 0x68)   // F13
                let mid = try d.keycode(layer: layer, row: k.row, col: k.col)
                try d.setKeycode(layer: layer, row: k.row, col: k.col, old)
                let after = try d.keycode(layer: layer, row: k.row, col: k.col)
                return (layer, k, old, mid, after)
            }
            return nil
        }
        switch res {
        case .success(let v?):
            R.check(v.3 == 0x68, "layer \(v.0) phím \(v.1.row),\(v.1.col): ghi F13, đọc lại \(Keycodes.label(v.3))")
            R.check(v.4 == v.2, "đã trả phím về \(Keycodes.label(v.4))")
        case .success(nil):
            print("  (không có phím trống ở layer cuối — bỏ qua)")
        case .failure(let e):
            R.check(false, "keymap: \(e.localizedDescription)")
        }
        R.check((try? R.io(dev) { d in try d.setKeycode(layer: 0, row: 0, col: 0, 0x7C00) }.get()) == nil,
                "mã bootloader bị chặn, không gửi xuống bàn phím")

        // Leave the keyboard on the picture page.
        model.switchPage(.picture, device: dev)
        _ = R.pump { !model.busy }
    }
}

/// The firmware rounds brightness down a little on every write, so nudge the value up until it reads back as `want`.
func restoreBrightness(_ d: LCDDevice, to want: Int) throws -> LCDDevice.Lighting? {
    for v in want...min(255, want + 8) {
        try d.setLighting(channel: 3, value: 1, [UInt8(v)])
        if let now = try d.readLighting(channel: 3), now.brightness >= want { return now }
    }
    return try d.readLighting(channel: 3)
}
