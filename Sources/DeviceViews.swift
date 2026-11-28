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
    @State private var dirty = false

    static let matrixEffects = [
        L("Tắt hết (All Off)"), L("Một màu (Solid Color)"), L("Thở (Breathing)"), L("Dải sáng (Band Val.)"), L("Đổi màu toàn bộ (Cycle All)"),
        L("Chạy trái/phải (Cycle Left/Right)"), L("Chạy lên/xuống (Cycle Up/Down)"), L("Mũi tên cầu vồng (Rainbow Chevron)"),
        L("Trong ra ngoài (Cycle Out/In)"), L("Trong ra ngoài kép (Out/In Dual)"), L("Chong chóng (Pinwheel)"), L("Xoắn ốc (Spiral)"),
        L("Đèn hải đăng kép (Dual Beacon)"), L("Hải đăng cầu vồng (Rainbow Beacon)"), L("Bản đồ nhiệt gõ phím (Typing Heatmap)"),
        L("Mưa số (Digital Rain)"), L("Phản hồi phím (Reactive Simple)"), L("Phản hồi lan (Reactive Nexus)"), L("Bắn tung (Splash)"),
        L("Bắn tung một màu (Solid Splash)"),
    ]

    var body: some View {
        Group {
            if watcher.device == nil {
                ConnectPrompt(what: L("chỉnh đèn"))
            } else if !loaded {
                EmptyState(icon: "lightbulb", title: L("Đang đọc cài đặt đèn…"), message: message)
            } else if matrix == nil && strip == nil {
                EmptyState(icon: "lightbulb.slash", title: L("Không chỉnh được đèn"),
                           message: message.isEmpty ? L("Bàn phím không hỗ trợ chỉnh đèn qua VIA.") : message) {
                    Button(L("Thử lại")) { load() }
                }
            } else {
                Form {
                    Section {
                        HStack(spacing: 8) {
                            Image(systemName: dirty ? "exclamationmark.circle.fill" : "checkmark.circle")
                                .foregroundStyle(dirty ? .orange : .secondary)
                            Text(message.isEmpty
                                 ? (dirty ? L("Có thay đổi chưa lưu. Rút cáp là mất, bấm \"Lưu vào bàn phím\" để giữ.")
                                          : L("Thay đổi áp dụng ngay trên bàn phím để bạn xem thử."))
                                 : message)
                                .font(.callout).foregroundStyle(dirty ? .primary : .secondary)
                        }
                    }
                    if let m = matrix {
                        LightingSection(title: L("Đèn phím (RGB matrix)"), channel: 3, value: m, effectNames: Self.matrixEffects,
                                        maxEffect: max(45, m.effect)) { matrix = $0; dirty = true }
                    }
                    if let s = strip {
                        LightingSection(title: L("Đèn cạnh (RGB light)"), channel: 2, value: s, effectNames: [L("Tắt"), L("Đứng yên")],
                                        maxEffect: max(42, s.effect)) { strip = $0; dirty = true }
                    }
                }
                .formStyle(.grouped)
            }
        }
        .toolbar {
            ToolbarItemGroup {
                Button { load() } label: { Label(L("Đọc lại"), systemImage: "arrow.clockwise") }
                    .help(L("Đọc lại cài đặt đèn từ bàn phím (bỏ thay đổi chưa lưu)"))
                    .disabled(watcher.device == nil)
                Button { save() } label: { Label(L("Lưu vào bàn phím"), systemImage: "square.and.arrow.down") }
                    .help(L("Lưu để giữ cài đặt sau khi rút cáp"))
                    .disabled(!dirty)
            }
        }
        .onAppear { if !loaded { load() } }
        .onChange(of: watcher.device?.locationID) { _ in loaded = false; dirty = false; load() }
    }

    private func load() {
        guard let dev = watcher.device else { matrix = nil; strip = nil; return }
        message = L("Đang đọc…")
        model.via(dev, { d in (try d.readLighting(channel: 3), try d.readLighting(channel: 2)) }) { r in
            loaded = true
            switch r {
            case .success(let (m, s)): matrix = m; strip = s; message = ""; dirty = false
            case .failure(let e): message = "Lỗi: \(e.localizedDescription)"
            }
        }
    }

    private func save() {
        let channels: [UInt8] = (matrix != nil ? [3] : []) + (strip != nil ? [2] : [])
        model.via(watcher.device, { d in for c in channels { try d.saveLighting(channel: c) } }) { r in
            switch r {
            case .success:
                message = ""
                dirty = false
                model.notify(L("Đã lưu cài đặt đèn vào bàn phím"))
            case .failure(let e):
                message = L("Lỗi: \(e.localizedDescription)")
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
                Text(L("Độ sáng"))
                Slider(value: $brightness, in: 0...255) { editing in
                    if !editing { send(1, [UInt8(brightness)]) { $0.brightness = Int(brightness) } }
                }
                Text("\(Int(brightness * 100 / 255))%").monospacedDigit().frame(width: 44, alignment: .trailing)
            }
            Picker(L("Hiệu ứng"), selection: Binding(get: { value.effect }, set: { e in send(2, [UInt8(e)]) { $0.effect = e } })) {
                ForEach(0...maxEffect, id: \.self) { i in
                    Text(i < effectNames.count ? "\(i). \(effectNames[i])" : L("\(i). Hiệu ứng \(i)")).tag(i)
                }
            }
            HStack {
                Text(L("Tốc độ"))
                Slider(value: $speed, in: 0...255) { editing in
                    if !editing { send(3, [UInt8(speed)]) { $0.speed = Int(speed) } }
                }
                Text("\(Int(speed * 100 / 255))%").monospacedDigit().frame(width: 44, alignment: .trailing)
            }
            LabeledContent(L("Màu nhanh")) {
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
            ColorPicker(L("Màu tuỳ chọn"), selection: $color, supportsOpacity: false)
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
                model.notify(L("Lỗi đèn: \(e.localizedDescription)"), error: true)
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
    @State private var knob: [[UInt16]]?                // [layer][0 = counter-clockwise, 1 = clockwise]; nil = no VIA encoder map
    @State private var macroCount = 16
    @State private var selected: Target?
    @State private var showBuilder = false
    @State private var category = 0
    @State private var hex = ""
    @State private var message = ""
    @State private var loading = false
    @State private var backedUp = false
    @State private var restoreFrom: URL?
    @State private var search = ""

    private var isAL80: Bool { watcher.device?.pid == LCD.al80PID }

    /// What the editor is changing: a key of the matrix, or one turn direction of the knob.
    enum Target: Equatable {
        case key(Int)
        case knob(clockwise: Bool)
    }

    private func code(_ t: Target) -> UInt16 {
        switch t {
        case .key(let i): return codes[layer][i]
        case .knob(let cw): return knob?[layer][cw ? 1 : 0] ?? 0
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if layerCount > 0 {
                    Picker(L("Layer"), selection: $layer) {
                        ForEach(0..<layerCount, id: \.self) { Text(L("Layer \($0)")).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 320)
                }
                Spacer()
                Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }

            if watcher.device == nil {
                ConnectPrompt(what: L("chỉnh keymap"))
            } else if !isAL80 {
                EmptyState(icon: "keyboard", title: L("Chưa hỗ trợ bàn phím này"),
                           message: L("Trình sửa keymap hiện chỉ có sơ đồ phím của AL80."))
            } else if codes.isEmpty {
                EmptyState(icon: "keyboard", title: loading ? L("Đang đọc keymap…") : L("Chưa tải keymap"),
                           message: loading ? L("Mất vài giây.") : message) {
                    if !loading { Button(L("Đọc keymap")) { load() } }
                }
            } else {
                keyboard
                if knob != nil { knobRow }
                editor
            }
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
        .toolbar {
            ToolbarItemGroup {
                Button { load() } label: { Label(L("Đọc lại"), systemImage: "arrow.clockwise") }
                    .help(L("Đọc lại keymap từ bàn phím"))
                    .disabled(loading || watcher.device == nil || !isAL80)
                Menu {
                    Button(L("Sao lưu keymap ngay")) { backup(note: true) }
                    Divider()
                    let files = store.keymapBackups()
                    if files.isEmpty { Text(L("Chưa có bản sao lưu")) }
                    ForEach(files.prefix(15), id: \.self) { f in
                        Button(L("Khôi phục \(f.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "keymap_", with: ""))")) {
                            restoreFrom = f
                        }
                    }
                    Divider()
                    Button(L("Mở thư mục sao lưu")) { NSWorkspace.shared.open(store.root.appendingPathComponent("keymap-backups")) }
                } label: { Label(L("Sao lưu"), systemImage: "externaldrive") }
                .fixedSize()
                .disabled(codes.isEmpty)
            }
        }
        .onExitCommand { selected = nil }
        .onAppear { if codes.isEmpty && isAL80 { load() } }
        .onChange(of: watcher.device?.locationID) { _ in codes = []; selected = nil; if isAL80 { load() } }
        .confirmationDialog(L("Khôi phục keymap từ bản sao lưu?"),
                            isPresented: Binding(get: { restoreFrom != nil }, set: { if !$0 { restoreFrom = nil } })) {
            Button(L("Khôi phục"), role: .destructive) { if let f = restoreFrom { restore(f) }; restoreFrom = nil }
        } message: { Text(L("Các phím khác với bản sao lưu sẽ được ghi lại lên bàn phím.")) }
    }

    // MARK: keyboard drawing

    private var keyboard: some View {
        GeometryReader { geo in
            let u = geo.size.width / AL80Layout.width
            ZStack(alignment: .topLeading) {
                ForEach(Array(AL80Layout.keys.enumerated()), id: \.offset) { i, k in
                    let code = codes[layer][i]
                    let sel = selected == .key(i)
                    Button { select(.key(i)) } label: {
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

    // MARK: knob

    private var knobRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "dial.medium").foregroundStyle(.secondary)
            Text(L("Núm xoay — Layer \(layer):")).font(.callout.weight(.medium))
            ForEach([false, true], id: \.self) { cw in
                let sel = selected == .knob(clockwise: cw)
                Button { select(.knob(clockwise: cw)) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: cw ? "arrow.clockwise" : "arrow.counterclockwise")
                        Text(Keycodes.label(code(.knob(clockwise: cw))))
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                    }
                    .frame(minWidth: 90)
                }
                .buttonStyle(.bordered)
                .tint(sel ? .accentColor : nil)
                .help((cw ? L("Xoay phải") : L("Xoay trái")) + ": " + Keycodes.title(code(.knob(clockwise: cw))))
            }
            Text(L("Nhấn núm là phím tròn trên sơ đồ.")).font(.caption).foregroundStyle(.secondary)
            Spacer()
        }
    }

    private func targetName(_ t: Target) -> String {
        switch t {
        case .key(let i):
            let k = AL80Layout.keys[i]
            return L("Phím \(k.row),\(k.col)\(k.encoder ? L(" (nhấn núm)") : "")")
        case .knob(let cw):
            return cw ? L("Núm xoay phải") : L("Núm xoay trái")
        }
    }

    // MARK: key editor

    private var editor: some View {
        let cats = Keycodes.categories(layers: layerCount, macros: macroCount)
        return VStack(alignment: .leading, spacing: 8) {
            if let t = selected {
                let code = code(t)
                HStack {
                    Text(L("\(targetName(t)) — Layer \(layer):")).font(.headline)
                    Text("\(Keycodes.label(code))").font(.headline.monospaced())
                    Text(Keycodes.title(code)).foregroundStyle(.secondary)
                    Spacer()
                    TextField(L("Mã hex"), text: $hex).frame(width: 90).textFieldStyle(.roundedBorder)
                    Button(L("Gán mã")) {
                        let t = hex.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "0x", with: "")
                        if let v = UInt16(t, radix: 16) { assign(v) } else { message = L("Mã hex không hợp lệ") }
                    }
                    Button { showBuilder.toggle() } label: { Label(L("Mã nâng cao"), systemImage: "slider.horizontal.3") }
                        .help(L("Tạo tổ hợp phím, Mod-Tap, Layer-Tap, One-shot"))
                        .popover(isPresented: $showBuilder, arrowEdge: .bottom) {
                            KeyBuilderView(initial: code, layers: max(1, layerCount)) { assign($0); showBuilder = false }
                        }
                }
                HStack {
                    Picker("", selection: $category) {
                        ForEach(Array(cats.enumerated()), id: \.offset) { Text($0.element.name).tag($0.offset) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .disabled(!search.isEmpty)
                    TextField(L("Tìm mã phím"), text: $search)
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
                Text(L("Chọn một phím ở trên để đổi chức năng. Thay đổi được ghi thẳng vào bàn phím; bản sao lưu được tạo tự động khi mở tab này."))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func select(_ t: Target) {
        selected = t
        hex = String(format: "%04X", code(t))
    }

    // MARK: device I/O

    private func load() {
        guard let dev = watcher.device else { return }
        loading = true
        message = L("Đang đọc keymap…")
        let keys = AL80Layout.keys
        model.via(dev, { d -> (keys: [[UInt16]], knob: [[UInt16]]?, macros: Int) in
            let n = min(try d.layerCount(), 16)
            let c = try (0..<n).map { l in try keys.map { try d.keycode(layer: l, row: $0.row, col: $0.col) } }
            var knob: [[UInt16]]? = nil
            if (try? d.encoderKeycode(layer: 0, clockwise: false)) != nil {
                knob = try (0..<n).map { l in
                    try [false, true].map { try d.encoderKeycode(layer: l, clockwise: $0) ?? 0 }
                }
            }
            let m = (try? d.macroCount()) ?? 0
            return (c, knob, m)
        }) { r in
            loading = false
            switch r {
            case .success(let res):
                let c = res.keys
                codes = c
                knob = res.knob
                macroCount = res.macros
                layerCount = c.count
                layer = min(layer, max(0, c.count - 1))
                message = L("\(c.count) layer")
                if !backedUp { backup(note: false) }
            case .failure(let e):
                message = L("Lỗi: \(e.localizedDescription)")
            }
        }
    }

    private func backup(note: Bool) {
        guard !codes.isEmpty else { return }
        let layers = codes.map { row in
            Dictionary(uniqueKeysWithValues: AL80Layout.keys.enumerated().map { ("\($0.element.row),\($0.element.col)", row[$0.offset]) })
        }
        let url = store.saveKeymapBackup(KeymapBackup(device: watcher.device?.name ?? "AL80", layers: layers, knob: knob))
        backedUp = true
        if note { message = L("Đã sao lưu: \(url.lastPathComponent)") }
    }

    private func assign(_ code: UInt16) {
        guard let t = selected else { return }
        if Keycodes.isBlocked(code) { message = L("Mã này bị chặn (bootloader/reset) để tránh hỏng bàn phím"); return }
        let l = layer
        let old = self.code(t)
        guard old != code else { return }
        let name = targetName(t)
        model.via(watcher.device, { d -> UInt16 in
            switch t {
            case .key(let i):
                let k = AL80Layout.keys[i]
                try d.setKeycode(layer: l, row: k.row, col: k.col, code)
                return try d.keycode(layer: l, row: k.row, col: k.col)
            case .knob(let cw):
                try d.setEncoderKeycode(layer: l, clockwise: cw, code)
                return try d.encoderKeycode(layer: l, clockwise: cw) ?? code
            }
        }) { r in
            switch r {
            case .success(let now):
                switch t {
                case .key(let i): codes[l][i] = now
                case .knob(let cw): knob?[l][cw ? 1 : 0] = now
                }
                hex = String(format: "%04X", now)
                let detail = L("Layer \(l), \(name): \(Keycodes.label(old)) → \(Keycodes.label(now))")
                message = now == code ? detail : L("Bàn phím không nhận mã này")
                model.log("Keymap: \(detail)")
            case .failure(let e):
                message = L("Lỗi: \(e.localizedDescription)")
            }
        }
    }

    private func restore(_ url: URL) {
        guard let b = store.loadKeymapBackup(url) else { message = L("Không đọc được bản sao lưu"); return }
        backup(note: false)    // snapshot current state first
        let keys = AL80Layout.keys
        let current = codes
        let currentKnob = knob
        model.via(watcher.device, { d -> Int in
            var n = 0
            for (l, map) in b.layers.enumerated() where l < current.count {
                for (i, k) in keys.enumerated() {
                    guard let want = map["\(k.row),\(k.col)"], want != current[l][i], !Keycodes.isBlocked(want) else { continue }
                    try d.setKeycode(layer: l, row: k.row, col: k.col, want)
                    n += 1
                }
            }
            if let saved = b.knob, let now = currentKnob {
                for (l, pair) in saved.enumerated() where l < now.count {
                    for (j, want) in pair.prefix(2).enumerated() where want != now[l][j] && !Keycodes.isBlocked(want) {
                        try d.setEncoderKeycode(layer: l, clockwise: j == 1, want)
                        n += 1
                    }
                }
            }
            return n
        }) { r in
            switch r {
            case .success(let n):
                message = L("Đã khôi phục \(n) phím")
                model.log(L("Keymap: khôi phục từ \(url.lastPathComponent), \(n) phím"))
                load()
            case .failure(let e):
                message = L("Lỗi: \(e.localizedDescription)")
            }
        }
    }
}
