import AppKit
import SwiftUI

// MARK: lighting (VIA custom values, channel 3 = per-key RGB matrix, channel 2 = RGB light)

struct LightingView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    @State private var matrix: LCDDevice.Lighting?
    @State private var strip: LCDDevice.Lighting?
    @State private var loaded = false
    @State private var message = ""

    static let matrixEffects = [
        "Tắt hết (All Off)", "Một màu (Solid Color)", "Thở (Breathing)", "Dải sáng (Band Val.)", "Đổi màu toàn bộ (Cycle All)",
        "Chạy trái/phải (Cycle Left/Right)", "Chạy lên/xuống (Cycle Up/Down)", "Mũi tên cầu vồng (Rainbow Chevron)",
        "Trong ra ngoài (Cycle Out/In)", "Trong ra ngoài kép (Out/In Dual)", "Chong chóng (Pinwheel)", "Xoắn ốc (Spiral)",
        "Đèn hải đăng kép (Dual Beacon)", "Hải đăng cầu vồng (Rainbow Beacon)", "Bản đồ nhiệt gõ phím (Typing Heatmap)",
        "Mưa số (Digital Rain)", "Phản hồi phím (Reactive Simple)", "Phản hồi lan (Reactive Nexus)", "Bắn tung (Splash)",
        "Bắn tung một màu (Solid Splash)",
    ]

    var body: some View {
        Form {
            Section {
                HStack {
                    if watcher.device == nil {
                        Text("Cắm bàn phím bằng cáp USB để chỉnh đèn").foregroundStyle(.secondary)
                    } else {
                        Text(message.isEmpty ? "Thay đổi áp dụng ngay. Bấm \"Lưu vào bàn phím\" để giữ sau khi rút cáp." : message)
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { load() } label: { Label("Đọc lại", systemImage: "arrow.clockwise") }
                    Button { save() } label: { Label("Lưu vào bàn phím", systemImage: "square.and.arrow.down") }
                        .buttonStyle(.borderedProminent)
                        .disabled(matrix == nil && strip == nil)
                }
                .disabled(watcher.device == nil)
            }
            if let m = matrix {
                LightingSection(title: "Đèn phím (RGB matrix)", channel: 3, value: m, effectNames: Self.matrixEffects,
                                maxEffect: max(45, m.effect)) { matrix = $0 }
            }
            if let s = strip {
                LightingSection(title: "Đèn cạnh (RGB light)", channel: 2, value: s, effectNames: ["Tắt", "Đứng yên"],
                                maxEffect: max(42, s.effect)) { strip = $0 }
            }
            if loaded && matrix == nil && strip == nil {
                Text("Bàn phím không hỗ trợ chỉnh đèn qua VIA.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { if !loaded { load() } }
        .onChange(of: watcher.device?.locationID) { _ in load() }
    }

    private func load() {
        guard let dev = watcher.device else { matrix = nil; strip = nil; return }
        message = "Đang đọc…"
        model.via(dev, { d in (try d.readLighting(channel: 3), try d.readLighting(channel: 2)) }) { r in
            loaded = true
            switch r {
            case .success(let (m, s)): matrix = m; strip = s; message = ""
            case .failure(let e): message = "Lỗi: \(e.localizedDescription)"
            }
        }
    }

    private func save() {
        let channels: [UInt8] = (matrix != nil ? [3] : []) + (strip != nil ? [2] : [])
        model.via(watcher.device, { d in for c in channels { try d.saveLighting(channel: c) } }) { r in
            switch r {
            case .success:
                message = "Đã lưu cài đặt đèn vào bàn phím"
                Store.shared.log("Đèn RGB", "Lưu cài đặt đèn", success: true, device: watcher.device?.name)
            case .failure(let e):
                message = "Lỗi: \(e.localizedDescription)"
            }
        }
    }
}

struct LightingSection: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    let title: String
    let channel: UInt8
    let value: LCDDevice.Lighting
    let effectNames: [String]
    let maxEffect: Int
    let onChange: (LCDDevice.Lighting) -> Void

    @State private var brightness: Double = 0
    @State private var speed: Double = 0
    @State private var color: Color = .white
    @State private var colorToken = 0
    @State private var synced = false

    /// Hues for the quick colour row (-1 = white).
    static let swatches: [Double] = [0, 0.07, 0.15, 0.33, 0.5, 0.6, 0.75, 0.88, -1]

    var body: some View {
        Section(title) {
            HStack {
                Text("Độ sáng")
                Slider(value: $brightness, in: 0...255) { editing in
                    if !editing { send(1, [UInt8(brightness)]) { $0.brightness = Int(brightness) } }
                }
                Text("\(Int(brightness * 100 / 255))%").monospacedDigit().frame(width: 44, alignment: .trailing)
            }
            Picker("Hiệu ứng", selection: Binding(get: { value.effect }, set: { e in send(2, [UInt8(e)]) { $0.effect = e } })) {
                ForEach(0...maxEffect, id: \.self) { i in
                    Text(i < effectNames.count ? "\(i). \(effectNames[i])" : "\(i). Hiệu ứng \(i)").tag(i)
                }
            }
            HStack {
                Text("Tốc độ")
                Slider(value: $speed, in: 0...255) { editing in
                    if !editing { send(3, [UInt8(speed)]) { $0.speed = Int(speed) } }
                }
                Text("\(Int(speed * 100 / 255))%").monospacedDigit().frame(width: 44, alignment: .trailing)
            }
            LabeledContent("Màu nhanh") {
                HStack(spacing: 6) {
                    ForEach(Array(Self.swatches.enumerated()), id: \.offset) { _, h in
                        let c = h < 0 ? Color.white : Color(hue: h, saturation: 1, brightness: 1)
                        Button { color = c } label: {
                            Circle().fill(c).frame(width: 18, height: 18)
                                .overlay(Circle().strokeBorder(Color.secondary.opacity(0.5)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            ColorPicker("Màu tuỳ chọn", selection: $color, supportsOpacity: false)
                .onChange(of: color) { c in
                    guard synced else { return }
                    colorToken += 1
                    let token = colorToken
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        guard token == colorToken else { return }
                        let ns = NSColor(c).usingColorSpace(.sRGB) ?? .white
                        let h = Int((ns.hueComponent * 255).rounded()), s = Int((ns.saturationComponent * 255).rounded())
                        send(4, [UInt8(h), UInt8(s)]) { $0.hue = h; $0.sat = s }
                    }
                }
        }
        .onAppear(perform: sync)
        .onChange(of: value) { _ in sync() }
    }

    private func sync() {
        synced = false
        brightness = Double(value.brightness)
        speed = Double(value.speed)
        color = Color(hue: Double(value.hue) / 255, saturation: Double(value.sat) / 255, brightness: 1)
        DispatchQueue.main.async { synced = true }
    }

    private func send(_ v: UInt8, _ data: [UInt8], _ apply: @escaping (inout LCDDevice.Lighting) -> Void) {
        let ch = channel
        // The firmware rounds values to its own steps, so read the channel back after writing.
        model.via(watcher.device, { d -> LCDDevice.Lighting? in
            try d.setLighting(channel: ch, value: v, data)
            return try d.readLighting(channel: ch)
        }) { r in
            switch r {
            case .success(let actual):
                if let actual { onChange(actual) } else { var n = value; apply(&n); onChange(n) }
            case .failure(let e):
                model.status = "Lỗi đèn: \(e.localizedDescription)"
            }
        }
    }
}

// MARK: keymap (VIA dynamic keymap)

struct KeymapView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    @EnvironmentObject var store: Store

    @State private var layerCount = 0
    @State private var layer = 0
    @State private var codes: [[UInt16]] = []          // [layer][key index in AL80Layout.keys]
    @State private var selected: Int?
    @State private var category = 0
    @State private var hex = ""
    @State private var message = ""
    @State private var loading = false
    @State private var backedUp = false
    @State private var restoreFrom: URL?
    @State private var search = ""

    private var isAL80: Bool { watcher.device?.pid == LCD.al80PID }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if layerCount > 0 {
                    Picker("Layer", selection: $layer) {
                        ForEach(0..<layerCount, id: \.self) { Text("Layer \($0)").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 320)
                }
                Spacer()
                Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Button { load() } label: { Label("Đọc lại", systemImage: "arrow.clockwise") }
                    .disabled(loading || watcher.device == nil || !isAL80)
                Menu {
                    Button("Sao lưu keymap ngay") { backup(note: true) }
                    Divider()
                    let files = store.keymapBackups()
                    if files.isEmpty { Text("Chưa có bản sao lưu") }
                    ForEach(files.prefix(15), id: \.self) { f in
                        Button("Khôi phục \(f.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "keymap_", with: ""))") {
                            restoreFrom = f
                        }
                    }
                    Divider()
                    Button("Mở thư mục sao lưu") { NSWorkspace.shared.open(store.root.appendingPathComponent("keymap-backups")) }
                } label: { Label("Sao lưu", systemImage: "externaldrive") }
                .fixedSize()
                .disabled(codes.isEmpty)
            }

            if watcher.device == nil {
                placeholder("Cắm bàn phím bằng cáp USB để chỉnh keymap")
            } else if !isAL80 {
                placeholder("Trình sửa keymap hiện chỉ có sơ đồ phím của AL80")
            } else if codes.isEmpty {
                placeholder(loading ? "Đang đọc keymap…" : "Bấm \"Đọc lại\" để tải keymap")
            } else {
                keyboard
                editor
            }
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear { if codes.isEmpty && isAL80 { load() } }
        .onChange(of: watcher.device?.locationID) { _ in codes = []; selected = nil; if isAL80 { load() } }
        .confirmationDialog("Khôi phục keymap từ bản sao lưu?",
                            isPresented: Binding(get: { restoreFrom != nil }, set: { if !$0 { restoreFrom = nil } })) {
            Button("Khôi phục", role: .destructive) { if let f = restoreFrom { restore(f) }; restoreFrom = nil }
        } message: { Text("Các phím khác với bản sao lưu sẽ được ghi lại lên bàn phím.") }
    }

    private func placeholder(_ s: String) -> some View {
        Text(s).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: keyboard drawing

    private var keyboard: some View {
        GeometryReader { geo in
            let u = geo.size.width / AL80Layout.width
            ZStack(alignment: .topLeading) {
                ForEach(Array(AL80Layout.keys.enumerated()), id: \.offset) { i, k in
                    let code = codes[layer][i]
                    let sel = selected == i
                    Button { select(i) } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: k.encoder ? 100 : 5)
                                .fill(sel ? Color.accentColor : (code == 0x01 ? Color.secondary.opacity(0.12) : Color.secondary.opacity(0.25)))
                            RoundedRectangle(cornerRadius: k.encoder ? 100 : 5)
                                .strokeBorder(Color.secondary.opacity(0.4))
                            Text(Keycodes.label(code))
                                .font(.system(size: max(8, min(12, u * 0.24)), weight: .medium))
                                .minimumScaleFactor(0.5)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(sel ? Color.white : (code == 0x01 ? Color.secondary : Color.primary))
                                .padding(2)
                        }
                        .frame(width: k.w * u - 4, height: k.h * u - 4)
                    }
                    .buttonStyle(.plain)
                    .help("\(k.row),\(k.col): \(Keycodes.title(code))")
                    .offset(x: k.x * u + 2, y: k.y * u + 2)
                }
            }
            .frame(width: AL80Layout.width * u, height: AL80Layout.height * u, alignment: .topLeading)
        }
        .aspectRatio(AL80Layout.width / AL80Layout.height, contentMode: .fit)
        .frame(maxWidth: 820)
        .frame(maxWidth: .infinity)
    }

    // MARK: key editor

    private var editor: some View {
        let cats = Keycodes.categories(layers: layerCount)
        return VStack(alignment: .leading, spacing: 8) {
            if let i = selected {
                let k = AL80Layout.keys[i]
                let code = codes[layer][i]
                HStack {
                    Text("Phím \(k.row),\(k.col)\(k.encoder ? " (núm xoay)" : "") — Layer \(layer):").font(.headline)
                    Text("\(Keycodes.label(code))").font(.headline.monospaced())
                    Text(Keycodes.title(code)).foregroundStyle(.secondary)
                    Spacer()
                    TextField("Mã hex", text: $hex).frame(width: 90).textFieldStyle(.roundedBorder)
                    Button("Gán mã") {
                        let t = hex.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "0x", with: "")
                        if let v = UInt16(t, radix: 16) { assign(v) } else { message = "Mã hex không hợp lệ" }
                    }
                }
                HStack {
                    Picker("", selection: $category) {
                        ForEach(Array(cats.enumerated()), id: \.offset) { Text($0.element.name).tag($0.offset) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .disabled(!search.isEmpty)
                    TextField("Tìm mã phím", text: $search)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 150)
                }
                let list = search.isEmpty
                    ? cats[min(category, cats.count - 1)].entries
                    : Array(Set(cats.flatMap(\.entries))).filter {
                        $0.label.localizedCaseInsensitiveContains(search) || $0.title.localizedCaseInsensitiveContains(search)
                    }.sorted { $0.code < $1.code }
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 6)], spacing: 6) {
                        ForEach(list) { e in
                            Button { assign(e.code) } label: {
                                Text(e.label.isEmpty ? "∅" : e.label)
                                    .font(.system(size: 11, weight: .medium))
                                    .lineLimit(1).minimumScaleFactor(0.6)
                                    .frame(width: 60, height: 30)
                            }
                            .buttonStyle(.bordered)
                            .tint(e.code == code ? .accentColor : nil)
                            .help(e.title)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                Text("Chọn một phím ở trên để đổi chức năng. Thay đổi được ghi thẳng vào bàn phím; bản sao lưu được tạo tự động khi mở tab này.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func select(_ i: Int) {
        selected = i
        hex = String(format: "%04X", codes[layer][i])
    }

    // MARK: device I/O

    private func load() {
        guard let dev = watcher.device else { return }
        loading = true
        message = "Đang đọc keymap…"
        let keys = AL80Layout.keys
        model.via(dev, { d -> [[UInt16]] in
            let n = min(try d.layerCount(), 16)
            return try (0..<n).map { l in try keys.map { try d.keycode(layer: l, row: $0.row, col: $0.col) } }
        }) { r in
            loading = false
            switch r {
            case .success(let c):
                codes = c
                layerCount = c.count
                layer = min(layer, max(0, c.count - 1))
                message = "\(c.count) layer"
                if !backedUp { backup(note: false) }
            case .failure(let e):
                message = "Lỗi: \(e.localizedDescription)"
            }
        }
    }

    private func backup(note: Bool) {
        guard !codes.isEmpty else { return }
        let layers = codes.map { row in
            Dictionary(uniqueKeysWithValues: AL80Layout.keys.enumerated().map { ("\($0.element.row),\($0.element.col)", row[$0.offset]) })
        }
        let url = store.saveKeymapBackup(KeymapBackup(device: watcher.device?.name ?? "AL80", layers: layers))
        backedUp = true
        if note { message = "Đã sao lưu: \(url.lastPathComponent)" }
    }

    private func assign(_ code: UInt16) {
        guard let i = selected else { return }
        if Keycodes.isBlocked(code) { message = "Mã này bị chặn (bootloader/reset) để tránh hỏng bàn phím"; return }
        let k = AL80Layout.keys[i]
        let l = layer
        let old = codes[l][i]
        guard old != code else { return }
        model.via(watcher.device, { d -> UInt16 in
            try d.setKeycode(layer: l, row: k.row, col: k.col, code)
            return try d.keycode(layer: l, row: k.row, col: k.col)
        }) { r in
            switch r {
            case .success(let now):
                codes[l][i] = now
                hex = String(format: "%04X", now)
                let detail = "Layer \(l), phím \(k.row),\(k.col): \(Keycodes.label(old)) → \(Keycodes.label(now))"
                message = now == code ? detail : "Bàn phím không nhận mã này"
                Store.shared.log("Keymap", detail, success: now == code, device: watcher.device?.name)
            case .failure(let e):
                message = "Lỗi: \(e.localizedDescription)"
            }
        }
    }

    private func restore(_ url: URL) {
        guard let b = store.loadKeymapBackup(url) else { message = "Không đọc được bản sao lưu"; return }
        backup(note: false)    // snapshot current state first
        let keys = AL80Layout.keys
        let current = codes
        model.via(watcher.device, { d -> Int in
            var n = 0
            for (l, map) in b.layers.enumerated() where l < current.count {
                for (i, k) in keys.enumerated() {
                    guard let want = map["\(k.row),\(k.col)"], want != current[l][i], !Keycodes.isBlocked(want) else { continue }
                    try d.setKeycode(layer: l, row: k.row, col: k.col, want)
                    n += 1
                }
            }
            return n
        }) { r in
            switch r {
            case .success(let n):
                message = "Đã khôi phục \(n) phím"
                Store.shared.log("Keymap", "Khôi phục từ \(url.lastPathComponent): \(n) phím", success: true, device: watcher.device?.name)
                load()
            case .failure(let e):
                message = "Lỗi: \(e.localizedDescription)"
            }
        }
    }
}
