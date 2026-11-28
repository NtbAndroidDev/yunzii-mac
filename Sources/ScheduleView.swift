import AppKit
import SwiftUI

// MARK: schedule tab

struct ScheduleView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    @EnvironmentObject var scheduler: Scheduler
    @AppStorage(Prefs.autoSyncKey) private var autoSync = true
    @AppStorage(Prefs.maxWritesKey) private var maxWrites = 6
    @State private var loginOn = LoginItem.isEnabled
    @State private var loginError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                settings
                HStack {
                    Text("Lịch đổi ảnh").font(.title3.weight(.semibold))
                    Spacer()
                    Button {
                        store.addSchedule(ScheduleRule(itemID: store.items.first(where: \.favorite)?.id ?? store.items.first?.id))
                    } label: { Label("Thêm lịch", systemImage: "plus") }
                    .disabled(store.items.isEmpty)
                }
                if store.items.isEmpty {
                    hint("Thư viện đang trống. Gửi hoặc lưu vài ảnh/GIF trước, rồi quay lại đặt lịch.")
                } else if store.schedules.isEmpty {
                    hint("Chưa có lịch nào. Ví dụ: 08:00 các ngày T2–T6 hiện ảnh công việc, 20:00 hiện ảnh ngẫu nhiên trong Yêu thích.")
                }
                ForEach(store.schedules) { r in ScheduleRow(rule: r) }
            }
            .padding(16)
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let (r, date) = scheduler.nextUp() {
                Label("Lần đổi tiếp theo: \(viDate(date)) — \(name(for: r))", systemImage: "calendar.badge.clock")
                    .font(.headline)
            } else {
                Label("Chưa có lịch nào đang bật", systemImage: "calendar").font(.headline).foregroundStyle(.secondary)
            }
            Toggle(isOn: Binding(get: { loginOn }, set: { on in
                do { try LoginItem.set(on); loginOn = LoginItem.isEnabled; loginError = nil }
                catch { loginError = error.localizedDescription; loginOn = LoginItem.isEnabled }
            })) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Mở Yunzii for Mac khi đăng nhập macOS")
                    Text("Lịch chỉ chạy khi app đang mở (đóng cửa sổ thì app vẫn chạy ở thanh menu).")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
            Toggle("Tự đồng bộ giờ mỗi khi cắm bàn phím", isOn: $autoSync)
            HStack {
                Stepper(value: $maxWrites, in: 1...48) {
                    Text("Giới hạn ghi theo lịch: \(maxWrites) lần/ngày")
                }
                .fixedSize()
                Text("· hôm nay đã ghi \(scheduler.writesToday)").foregroundStyle(.secondary)
                Spacer()
            }
            .help("Màn lưu ảnh vào flash; giới hạn này chống ghi quá nhiều nếu đặt lịch dày")
            Text("Nếu đến giờ mà chưa cắm bàn phím, app sẽ gửi bù khi bạn cắm vào (trong vòng 12 giờ).")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
    }

    private func hint(_ s: String) -> some View {
        Text(s).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.3), style: StrokeStyle(dash: [5, 4])))
    }

    private func name(for r: ScheduleRule) -> String {
        r.itemID.map { store.item($0)?.name ?? "ảnh đã xoá" } ?? "ngẫu nhiên trong Yêu thích"
    }
}

struct ScheduleRow: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    @EnvironmentObject var scheduler: Scheduler
    let rule: ScheduleRule
    @State private var thumb: CGImage?

    private var item: LibraryItem? { store.item(rule.itemID) }

    var body: some View {
        HStack(spacing: 14) {
            Toggle("", isOn: Binding(get: { rule.enabled }, set: { v in store.updateSchedule(rule.id) { $0.enabled = v } }))
                .toggleStyle(.switch).labelsHidden()

            DatePicker("", selection: Binding(get: {
                Calendar.current.date(bySettingHour: rule.hour, minute: rule.minute, second: 0, of: Date()) ?? Date()
            }, set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                store.updateSchedule(rule.id) { $0.hour = c.hour ?? 8; $0.minute = c.minute ?? 0; $0.lastRun = nil }
            }), displayedComponents: .hourAndMinute)
            .labelsHidden()
            .frame(width: 90)

            HStack(spacing: 3) {
                ForEach(1...7, id: \.self) { d in
                    let on = rule.weekdays.contains(d)
                    Button(ScheduleLogic.weekdayShort[d - 1]) {
                        store.updateSchedule(rule.id) { if on { $0.weekdays.remove(d) } else { $0.weekdays.insert(d) } }
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.semibold))
                    .frame(width: 28, height: 24)
                    .background(RoundedRectangle(cornerRadius: 5).fill(on ? Color.accentColor : Color.secondary.opacity(0.15)))
                    .foregroundStyle(on ? Color.white : Color.secondary)
                }
            }

            ZStack {
                RoundedRectangle(cornerRadius: 3).fill(Color.black)
                if rule.itemID == nil { Image(systemName: "dice.fill").foregroundStyle(.white) }
                else if let thumb { Image(decorative: thumb, scale: 1).resizable().interpolation(.none).aspectRatio(contentMode: .fit) }
            }
            .frame(width: 24, height: 38)
            .clipShape(RoundedRectangle(cornerRadius: 3))

            Menu {
                Button { store.updateSchedule(rule.id) { $0.itemID = nil } } label: {
                    Label("Ngẫu nhiên trong Yêu thích (\(store.items.filter(\.favorite).count))", systemImage: "dice")
                }
                Divider()
                ForEach(store.items) { it in
                    Button(it.favorite ? "★ \(it.name)" : it.name) { store.updateSchedule(rule.id) { $0.itemID = it.id } }
                }
            } label: {
                Text(rule.itemID == nil ? "Ngẫu nhiên (Yêu thích)" : (item?.name ?? "Ảnh đã bị xoá — chọn lại"))
                    .lineLimit(1)
                    .foregroundStyle(rule.itemID != nil && item == nil ? Color.red : Color.primary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(rule.itemID == nil ? "Mỗi lần chọn một ảnh khác trong mục Yêu thích" : (item?.targetTitle ?? ""))

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                if let next = ScheduleLogic.nextRun(rule, after: Date()) {
                    Text("Tới: \(viDate(next))").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(rule.weekdays.isEmpty ? "Chưa chọn ngày" : "Đang tắt").font(.caption).foregroundStyle(.orange)
                }
                if let last = rule.lastRun {
                    Text("Lần cuối: \(viDate(last))").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Button { scheduler.runNow(rule) } label: { Image(systemName: "play.fill") }
                .help("Gửi thử ngay")
                .disabled(model.busy || watcher.device == nil)
            Button { store.deleteSchedule(rule.id) } label: { Image(systemName: "trash") }
                .help("Xoá lịch")
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(rule.enabled ? 0.08 : 0.03)))
        .opacity(rule.enabled ? 1 : 0.6)
        .onAppear(perform: loadThumb)
        .onChange(of: rule.itemID) { _ in loadThumb() }
    }

    private func loadThumb() {
        guard let it = item else { thumb = nil; return }
        let f = store.frames(for: it)
        thumb = f.isEmpty ? nil : f[min(it.posterIndex, f.count - 1)]
    }
}

// MARK: menu bar

struct MenuBarContent: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    @EnvironmentObject var store: Store
    @EnvironmentObject var scheduler: Scheduler
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Prefs.autoSyncKey) private var autoSync = true

    var body: some View {
        Text(watcher.device.map { "● \($0.name) — đã kết nối" } ?? "○ Chưa cắm bàn phím (USB)")
        if model.busy { Text("⏳ \(model.status)") }
        if let (_, date) = scheduler.nextUp() { Text("Lịch tới: \(viDate(date))") }
        Divider()
        Button("Mở Yunzii for Mac") { open(0) }
        Button("Đồng bộ giờ") {
            model.run("Đồng bộ giờ", on: watcher.device, history: "Đồng bộ giờ") { d, _ in try d.syncTime(); return "Đã đồng bộ giờ" }
        }
        .disabled(watcher.device == nil || model.busy)
        Menu("Chuyển trang") {
            ForEach(LCDDevice.Page.allCases, id: \.self) { p in
                Button(p.title.prefix(1).uppercased() + p.title.dropFirst()) { model.switchPage(p, device: watcher.device) }
            }
        }
        .disabled(watcher.device == nil || model.busy)
        Menu("Gửi nhanh") {
            let favs = store.items.filter(\.favorite)
            if !favs.isEmpty {
                Section("Yêu thích") {
                    ForEach(favs.prefix(10)) { it in Button("★ \(it.name)") { model.resend(it, device: watcher.device) } }
                }
            }
            Section("Gần đây") {
                ForEach(store.items.filter { !$0.favorite }.prefix(8)) { it in
                    Button(it.name) { model.resend(it, device: watcher.device) }
                }
            }
            if store.items.isEmpty { Text("Thư viện trống") }
        }
        .disabled(watcher.device == nil || model.busy)
        Divider()
        Toggle("Tự đồng bộ giờ khi cắm", isOn: $autoSync)
        Toggle("Mở khi đăng nhập", isOn: Binding(get: { LoginItem.isEnabled }, set: { try? LoginItem.set($0) }))
        Button("Lịch đổi ảnh… (\(store.schedules.filter(\.enabled).count) đang bật)") { open(6) }
        Divider()
        Button("Thoát Yunzii for Mac") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }

    private func open(_ tab: Int) {
        model.tab = tab
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}
