import AppKit
import SwiftUI

/// "Thiết bị" tab: everything the keyboard reports over USB/VIA, plus a live key tester.
struct DeviceInfoView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    @EnvironmentObject var store: Store

    @State private var info: LCDDevice.Info?
    @State private var lighting: LCDDevice.Lighting?
    @State private var error: String?
    @State private var labels: [UInt16] = []          // layer-0 keycodes, for key captions
    @State private var pressed: Set<Int> = []         // row*cols+col
    @State private var tested: Set<Int> = []
    @State private var testing = true
    @State private var polling = false
    @State private var timer: Timer?
    @StateObject private var battery = BatteryMonitor()

    private var cols: Int { AL80Layout.cols }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if watcher.device == nil {
                    if !battery.batteries.isEmpty {
                        batteryCard.frame(maxWidth: 420)
                    }
                    ConnectPrompt(what: L("xem thông tin và thử phím")).frame(minHeight: 400)
                } else {
                    cards
                    keyTester
                }
            }
            .padding(16)
        }
        .onAppear { load(); startPolling(); battery.start() }
        .onDisappear { stopPolling(); battery.stop() }
        .onChange(of: watcher.device?.locationID) { _ in info = nil; labels = []; tested = []; load() }
    }

    // MARK: info cards

    private var cards: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            card(L("Bàn phím"), "keyboard") {
                row(L("Tên"), info?.product ?? watcher.device?.name ?? "—")
                row(L("Hãng (chip)"), info.map { $0.manufacturer.isEmpty ? "—" : $0.manufacturer } ?? "—")
                row("VID : PID", info.map { String(format: "%04X : %04X", $0.vendorID, $0.productID) } ?? "—")
                row(L("Firmware"), info.map { "v\($0.firmwareText)" } ?? "—")
                row(L("Kết nối"), info.map { L("\($0.transport) (dây)") } ?? "—")
            }
            card(L("Màn hình LCD"), "rectangle.portrait") {
                let s: (w: Int, h: Int) = watcher.device?.size ?? (96, 160)
                row(L("Kích thước"), "\(s.w)×\(s.h) · RGB565")
                row(L("Trang GIF / khởi động"), L("≤\(AnimationTarget.gif.frameLimit) / ≤\(AnimationTarget.boot.frameLimit) khung"))
                row(L("Góc Home"), L("96×64 · ≤\(AnimationTarget.home.frameLimit) khung"))
                if let last = store.items.filter({ $0.lastUploaded != nil }).max(by: { $0.lastUploaded! < $1.lastUploaded! }) {
                    row(L("Gửi gần nhất"), "\(last.name) · \(viDate(last.lastUploaded!))")
                } else {
                    row(L("Gửi gần nhất"), "—")
                }
            }
            batteryCard
            card("Firmware QMK / VIA", "cpu") {
                row(L("Giao thức VIA"), info.map { "v\($0.viaProtocol)" } ?? "—")
                row(L("Layer"), info.map { "\($0.layers)" } ?? "—")
                row(L("Macro"), info.map { L("\($0.macroCount) macro · \($0.macroBuffer.formatted()) byte") } ?? "—")
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    row(L("Thời gian chạy"), info.map { uptimeText($0, now: ctx.date) } ?? "—")
                }
            }
            card(L("Đèn"), "lightbulb") {
                if let l = lighting {
                    row(L("Độ sáng"), "\(l.brightness * 100 / 255)%")
                    row(L("Hiệu ứng"), l.effect < LightingView.matrixEffects.count ? LightingView.matrixEffects[l.effect] : L("Hiệu ứng \(l.effect)"))
                    HStack {
                        Text(L("Màu")).foregroundStyle(.secondary)
                        Spacer()
                        Circle().fill(Color(hue: Double(l.hue) / 255, saturation: Double(l.sat) / 255, brightness: 1))
                            .frame(width: 14, height: 14)
                    }
                    .font(.callout)
                } else {
                    row(L("Trạng thái"), "—")
                }
                Button(L("Chỉnh đèn…")) { model.tab = .lighting }.controlSize(.small)
            }
            card(L("Ứng dụng"), "app.badge") {
                row(L("Thư viện"), L("\(store.items.count) ảnh/GIF"))
                row(L("Preset"), "\(store.profiles.count)")
                row(L("Lịch đổi ảnh"), L("\(store.schedules.filter(\.enabled).count) đang bật"))
                HStack {
                    Button(L("Làm mới")) { load(); battery.refresh() }.controlSize(.small)
                    if let error { Text(error).font(.caption2).foregroundStyle(.red).lineLimit(1) }
                }
            }
        }
    }

    private var batteryCard: some View {
        card(L("Pin"), battery.batteries.first.map(BatteryMonitor.symbol) ?? "battery.75percent") {
            if battery.batteries.isEmpty {
                Text(L("Firmware gốc không cho máy tính đọc mức pin qua USB (kể cả app Windows chính hãng). Nối bàn phím bằng Bluetooth để xem pin ở đây, hoặc xem trên trang Home của màn LCD."))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(battery.batteries) { b in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(battery.batteries.count > 1 ? b.name : L("Mức pin")).foregroundStyle(.secondary)
                            Spacer()
                            if b.charging { Image(systemName: "bolt.fill").foregroundStyle(.green) }
                            Text("\(b.percent)%").monospacedDigit().fontWeight(.semibold)
                                .foregroundStyle(b.percent <= 20 && !b.charging ? Color.red : Color.primary)
                        }
                        .font(.callout)
                        ProgressView(value: Double(b.percent), total: 100)
                            .tint(b.percent <= 20 && !b.charging ? .red : .green)
                    }
                }
                row(L("Trạng thái"), battery.batteries.contains(where: \.charging) ? L("Đang sạc") : L("Đang dùng pin"))
                Text(L("Đọc qua Bluetooth. macOS chỉ cập nhật mức pin vài phút một lần; khi cắm dây sẽ không đọc được."))
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if watcher.device != nil {
                Button { model.switchPage(.home, device: watcher.device) } label: {
                    Label(L("Xem pin trên màn bàn phím"), systemImage: "rectangle.portrait.on.rectangle.portrait")
                }
                .controlSize(.small)
                .disabled(model.busy)
            }
        }
    }

    private func card<C: View>(_ title: String, _ icon: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.headline)
            Divider()
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(.secondary)
            Spacer()
            Text(v).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
        }
        .font(.callout)
    }

    private func uptimeText(_ i: LCDDevice.Info, now: Date) -> String {
        let s = Int(Double(i.uptimeMs) / 1000 + now.timeIntervalSince(i.readAt))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? L("\(h) giờ \(m) phút") : L("\(m) phút \(sec) giây")
    }

    // MARK: key tester

    private var keyTester: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(L("Thử phím"), systemImage: "keyboard.badge.ellipsis").font(.headline)
                Text(L("Nhấn các phím trên bàn phím — phím đang nhấn sáng xanh dương, phím đã thử chuyển xanh lá."))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("\(tested.count)/\(AL80Layout.keys.count)").monospacedDigit().foregroundStyle(.secondary)
                Toggle(L("Bật"), isOn: $testing).toggleStyle(.switch).controlSize(.small)
                    .onChange(of: testing) { on in on ? startPolling() : stopPolling() }
                Button(L("Làm lại")) { tested = [] }.controlSize(.small)
            }
            if watcher.device?.pid == LCD.al80PID {
                KeyboardCanvas { i, k in
                    let id = k.row * cols + k.col
                    let label = i < labels.count ? Keycodes.label(labels[i]) : "\(k.row),\(k.col)"
                    let fill: Color = pressed.contains(id) ? .accentColor
                        : tested.contains(id) ? Color.green.opacity(0.55) : Color.secondary.opacity(0.22)
                    return (label, fill, pressed.contains(id) ? Color.white : Color.primary)
                }
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            } else {
                Text(L("Sơ đồ phím hiện chỉ có cho AL80")).foregroundStyle(.secondary)
            }
            if !pressed.isEmpty {
                Text(L("Đang nhấn: ") + AL80Layout.keys.enumerated()
                    .filter { pressed.contains($0.element.row * cols + $0.element.col) }
                    .map { $0.offset < labels.count ? Keycodes.label(labels[$0.offset]) : "\($0.element.row),\($0.element.col)" }
                    .joined(separator: " + "))
                    .font(.callout.monospaced())
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
    }

    // MARK: device I/O

    private func load() {
        guard let dev = watcher.device else { return }
        error = nil
        let keys = AL80Layout.keys
        let isAL80 = dev.pid == LCD.al80PID
        model.via(dev, { d -> (LCDDevice.Info, LCDDevice.Lighting?, [UInt16]) in
            let i = try d.readInfo()
            let l = try d.readLighting(channel: 3)
            let codes = isAL80 ? try keys.map { try d.keycode(layer: 0, row: $0.row, col: $0.col) } : []
            return (i, l, codes)
        }) { r in
            switch r {
            case .success(let (i, l, c)): info = i; lighting = l; labels = c
            case .failure(let e): error = e.localizedDescription
            }
        }
    }

    private func startPolling() {
        guard testing, timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { _ in
            Task { @MainActor in poll() }
        }
    }

    private func stopPolling() {
        timer?.invalidate()
        timer = nil
        pressed = []
    }

    @MainActor private func poll() {
        guard !polling, !model.busy, let dev = watcher.device else { return }
        polling = true
        let rows = AL80Layout.rows, c = cols
        model.via(dev, { d in try d.pressedKeys(rows: rows, cols: c) }) { r in
            polling = false
            if case .success(let p) = r {
                pressed = p
                tested.formUnion(p)
            }
        }
    }
}

/// Draws the AL80 layout; `style` returns caption, fill and text colour for each key.
struct KeyboardCanvas: View {
    let style: (Int, KeyPos) -> (String, Color, Color)

    var body: some View {
        GeometryReader { geo in
            let u = geo.size.width / AL80Layout.width
            ZStack(alignment: .topLeading) {
                ForEach(Array(AL80Layout.keys.enumerated()), id: \.offset) { i, k in
                    let (label, fill, fg) = style(i, k)
                    ZStack {
                        RoundedRectangle(cornerRadius: k.encoder ? 100 : 5).fill(fill)
                        RoundedRectangle(cornerRadius: k.encoder ? 100 : 5).strokeBorder(Color.secondary.opacity(0.35))
                        Text(label)
                            .font(.system(size: max(8, min(12, u * 0.24)), weight: .medium))
                            .minimumScaleFactor(0.5).lineLimit(2).multilineTextAlignment(.center)
                            .foregroundStyle(fg).padding(2)
                    }
                    .frame(width: k.w * u - 4, height: k.h * u - 4)
                    .offset(x: k.x * u + 2, y: k.y * u + 2)
                    .animation(.easeOut(duration: 0.08), value: fill)
                }
            }
        }
        .aspectRatio(AL80Layout.width / AL80Layout.height, contentMode: .fit)
    }
}
