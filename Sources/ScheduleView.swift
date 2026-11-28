import AppKit
import SwiftUI

// MARK: schedule tab

struct ScheduleView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    @EnvironmentObject var scheduler: Scheduler
    @AppStorage(Prefs.maxWritesKey) private var maxWrites = 6
    @State private var loginOn = LoginItem.isEnabled

    var body: some View {
        Group {
            if store.items.isEmpty {
                EmptyState(icon: "calendar.badge.clock", title: L("Chưa có ảnh để đặt lịch"),
                           message: L("Lịch đổi ảnh dùng các ảnh trong Thư viện. Gửi vài ảnh hoặc GIF lên bàn phím trước, rồi quay lại đây.")) {
                    Button(L("Đi tới Gửi ảnh")) { model.tab = .send }.buttonStyle(.borderedProminent)
                }
            } else if store.schedules.isEmpty {
                EmptyState(icon: "calendar.badge.plus", title: L("Chưa có lịch nào"),
                           message: L("Ví dụ: 08:00 thứ 2 đến thứ 6 hiện ảnh công việc, 20:00 hiện ngẫu nhiên một ảnh trong Yêu thích.")) {
                    Button(L("Thêm lịch đầu tiên"), action: add).buttonStyle(.borderedProminent)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        summary
                        if !loginOn { loginWarning }
                        ForEach(store.schedules) { r in ScheduleRow(rule: r) }
                    }
                    .padding(16)
                }
            }
        }
        .toolbar {
            ToolbarItem {
                Button(action: add) { Label(L("Thêm lịch"), systemImage: "plus") }
                    .help(L("Thêm lịch đổi ảnh"))
                    .disabled(store.items.isEmpty)
            }
        }
        .onAppear { loginOn = LoginItem.isEnabled }
    }

    private func add() {
        store.addSchedule(ScheduleRule(itemID: store.items.first(where: \.favorite)?.id ?? store.items.first?.id))
    }

    private var summary: some View {
        HStack(spacing: 12) {
            Image(systemName: "calendar.badge.clock").font(.title2).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                if let (r, date) = scheduler.nextUp() {
                    Text(L("Lần đổi tiếp theo: \(viDate(date))")).font(.headline)
                    Text(name(for: r)).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Text(L("Không có lịch nào đang bật")).font(.headline).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(L("Hôm nay đã ghi \(scheduler.writesToday)/\(maxWrites)")).font(.caption).monospacedDigit()
                    .foregroundStyle(scheduler.writesToday >= maxWrites ? .orange : .secondary)
                Button(L("Cài đặt…")) { openSettings() }.buttonStyle(.link).font(.caption)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
        .help(L("Nếu đến giờ mà chưa cắm bàn phím, app gửi bù khi bạn cắm vào (trong vòng 12 giờ)."))
    }

    private var loginWarning: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(L("Lịch chỉ chạy khi app đang mở. Bật \"Mở khi đăng nhập\" để không bị lỡ sau khi khởi động lại máy."))
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(L("Bật ngay")) {
                try? LoginItem.set(true)
                loginOn = LoginItem.isEnabled
                if !loginOn { model.notify(L("Không bật được. Thử lại trong Cài đặt (⌘,)."), error: true) }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.1)))
    }

    private func name(for r: ScheduleRule) -> String {
        r.itemID.map { store.item($0)?.name ?? L("ảnh đã xoá") } ?? L("Ngẫu nhiên trong Yêu thích")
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
                    Label(L("Ngẫu nhiên trong Yêu thích (\(store.items.filter(\.favorite).count))"), systemImage: "dice")
                }
                Divider()
                ForEach(store.items) { it in
                    Button(it.favorite ? "★ \(it.name)" : it.name) { store.updateSchedule(rule.id) { $0.itemID = it.id } }
                }
            } label: {
                Text(rule.itemID == nil ? L("Ngẫu nhiên (Yêu thích)") : (item?.name ?? L("Ảnh đã bị xoá — chọn lại")))
                    .lineLimit(1)
                    .foregroundStyle(rule.itemID != nil && item == nil ? Color.red : Color.primary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(rule.itemID == nil ? L("Mỗi lần chọn một ảnh khác trong mục Yêu thích") : (item?.targetTitle ?? ""))

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                if let next = ScheduleLogic.nextRun(rule, after: Date()) {
                    Text(L("Tới: \(viDate(next))")).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(rule.weekdays.isEmpty ? L("Chưa chọn ngày") : L("Đang tắt")).font(.caption).foregroundStyle(.orange)
                }
                if let last = rule.lastRun {
                    Text(L("Lần cuối: \(viDate(last))")).font(.caption2).foregroundStyle(.secondary)
                }
            }
            Button { scheduler.runNow(rule) } label: { Image(systemName: "play.fill") }
                .help(L("Gửi thử ngay"))
                .disabled(model.busy || watcher.device == nil)
            Button { store.deleteSchedule(rule.id) } label: { Image(systemName: "trash") }
                .help(L("Xoá lịch"))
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
        Text(watcher.device.map { L("● \($0.name) — đã kết nối") } ?? L("○ Chưa cắm bàn phím (USB)"))
        if model.busy { Text("⏳ \(model.status)") }
        if let (_, date) = scheduler.nextUp() { Text(L("Lịch tới: \(viDate(date))")) }
        Divider()
        Button(L("Mở Yunzii for Mac")) { open(.send) }
        Button(L("Đồng bộ giờ")) { model.syncTime(device: watcher.device) }
        .disabled(watcher.device == nil || model.busy)
        Menu(L("Chuyển trang")) {
            ForEach(LCDDevice.Page.allCases, id: \.self) { p in
                Button(p.title.prefix(1).uppercased() + p.title.dropFirst()) { model.switchPage(p, device: watcher.device) }
            }
        }
        .disabled(watcher.device == nil || model.busy)
        Menu(L("Gửi nhanh")) {
            let favs = store.items.filter(\.favorite)
            if !favs.isEmpty {
                Section(L("Yêu thích")) {
                    ForEach(favs.prefix(10)) { it in Button("★ \(it.name)") { model.resend(it, device: watcher.device) } }
                }
            }
            Section(L("Gần đây")) {
                ForEach(store.items.filter { !$0.favorite }.prefix(8)) { it in
                    Button(it.name) { model.resend(it, device: watcher.device) }
                }
            }
            if store.items.isEmpty { Text(L("Thư viện trống")) }
        }
        .disabled(watcher.device == nil || model.busy)
        Divider()
        Toggle(L("Tự đồng bộ giờ khi cắm"), isOn: $autoSync)
        Toggle(L("Mở khi đăng nhập"), isOn: Binding(get: { LoginItem.isEnabled }, set: { try? LoginItem.set($0) }))
        Button(L("Lịch đổi ảnh… (\(store.schedules.filter(\.enabled).count) đang bật)")) { open(.schedule) }
        Button(L("Cài đặt…")) { openSettings() }
        Divider()
        Button(L("Thoát Yunzii for Mac")) { NSApp.terminate(nil) }.keyboardShortcut("q")
    }

    private func open(_ tab: AppTab) {
        model.tab = tab
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}
