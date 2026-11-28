import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: macro editor (VIA dynamic macros)

struct MacroView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher

    @State private var count = 0
    @State private var bufferSize = 0
    @State private var original: [UInt8] = []        // buffer as last read from / written to the keyboard
    @State private var macros: [[MacroStep]] = []
    @State private var selected = 0
    @State private var loaded = false
    @State private var loading = false
    @State private var saving = false
    @State private var message = ""
    @State private var showShortcut = false

    private var encoded: [UInt8] { Macros.encode(all: macros) }
    private var dirty: Bool { loaded && macros != Macros.decode(buffer: original, count: count) }
    private var overCapacity: Bool { encoded.count > bufferSize }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if watcher.device == nil {
                ConnectPrompt(what: L("chỉnh macro"))
            } else if !loaded {
                EmptyState(icon: "command.square", title: loading ? L("Đang đọc macro…") : L("Chưa tải macro"),
                           message: loading ? L("Mất vài giây.") : message) {
                    if !loading { Button(L("Đọc macro")) { load() } }
                }
            } else if count == 0 {
                EmptyState(icon: "command.square", title: L("Bàn phím không hỗ trợ macro"),
                           message: L("Firmware này không có bộ nhớ macro VIA."))
            } else {
                HStack(alignment: .top, spacing: 14) {
                    list.frame(width: 230)
                    Divider()
                    editor
                }
                footer
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .toolbar {
            ToolbarItemGroup {
                Button { load() } label: { Label(L("Đọc lại"), systemImage: "arrow.clockwise") }
                    .help(L("Đọc lại macro từ bàn phím (bỏ thay đổi chưa ghi)"))
                    .disabled(loading || saving || watcher.device == nil)
                Menu {
                    Button(L("Xuất macro ra file…")) { exportFile() }
                    Button(L("Nhập macro từ file…")) { importFile() }
                } label: { Label(L("File"), systemImage: "square.and.arrow.up.on.square") }
                .fixedSize()
                .disabled(!loaded || count == 0)
            }
        }
        .onAppear { if !loaded && watcher.device != nil { load() } }
        .onChange(of: watcher.device?.locationID) { _ in loaded = false; macros = []; if watcher.device != nil { load() } }
    }

    // MARK: list

    private var list: some View {
        List(selection: Binding<Int?>(get: { selected }, set: { if let v = $0 { selected = v } })) {
            ForEach(macros.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 2) {
                    Text("M\(i)").font(.headline.monospaced())
                    Text(macros[i].isEmpty ? L("(trống)") : Macros.summary(macros[i]))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .tag(i)
            }
        }
        .listStyle(.bordered(alternatesRowBackgrounds: true))
    }

    // MARK: steps editor

    @ViewBuilder private var editor: some View {
        if macros.indices.contains(selected) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(L("Macro M\(selected)")).font(.title3.weight(.semibold))
                    Spacer()
                    addMenu
                    Button(role: .destructive) { macros[selected] = [] } label: { Label(L("Xoá hết"), systemImage: "trash") }
                        .disabled(macros[selected].isEmpty)
                }
                if macros[selected].isEmpty {
                    Text(L("Macro trống. Thêm bước: gõ một đoạn chữ, bấm phím tắt (vd ⌘⇧4), hoặc chờ giữa các bước."))
                        .font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 80)
                } else {
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(macros[selected].indices, id: \.self) { j in
                                StepRow(step: $macros[selected][j],
                                        canUp: j > 0, canDown: j < macros[selected].count - 1,
                                        move: { move(j, by: $0) },
                                        delete: { macros[selected].remove(at: j) })
                            }
                        }
                    }
                }
                Text(L("Gán macro vào phím: tab Keymap › chọn phím › nhóm Đặc biệt › M\(selected). Chữ chỉ gõ được ký tự ASCII (không dấu) theo bố cục US."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var addMenu: some View {
        Menu {
            Button(L("Gõ chữ")) { append(.text("")) }
            Button(L("Phím tắt…")) { showShortcut = true }
            Button(L("Bấm một phím")) { append(.tap(0x28)) }
            Divider()
            Button(L("Giữ phím")) { append(.down(0xE3)) }
            Button(L("Thả phím")) { append(.up(0xE3)) }
            Button(L("Chờ")) { append(.delay(100)) }
        } label: { Label(L("Thêm bước"), systemImage: "plus") }
        .fixedSize()
        .popover(isPresented: $showShortcut, arrowEdge: .bottom) {
            ShortcutPicker { mods, key in
                macros[selected] += Macros.shortcut(mods: mods, key: key)
                showShortcut = false
            }
        }
    }

    private func append(_ s: MacroStep) { macros[selected].append(s) }

    private func move(_ j: Int, by d: Int) {
        let k = j + d
        guard macros[selected].indices.contains(k) else { return }
        macros[selected].swapAt(j, k)
    }

    // MARK: footer

    private var footer: some View {
        HStack(spacing: 12) {
            let used = encoded.count
            ProgressView(value: Double(min(used, bufferSize)), total: Double(max(1, bufferSize)))
                .frame(width: 160)
                .tint(overCapacity ? .red : nil)
            Text(L("\(used) / \(bufferSize) byte"))
                .font(.caption.monospacedDigit())
                .foregroundStyle(overCapacity ? .red : .secondary)
            Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            Button(L("Hoàn tác")) { macros = Macros.decode(buffer: original, count: count); message = "" }
                .disabled(!dirty || saving)
            Button { save() } label: {
                if saving { ProgressView().controlSize(.small) } else { Text(L("Ghi vào bàn phím")) }
            }
            .keyboardShortcut("s")
            .buttonStyle(.borderedProminent)
            .disabled(!dirty || overCapacity || saving)
            .help(overCapacity ? L("Vượt dung lượng bộ nhớ macro") : L("Chỉ ghi phần thay đổi để giữ tuổi thọ bộ nhớ"))
        }
    }

    // MARK: device I/O

    private func load() {
        guard let dev = watcher.device else { return }
        loading = true
        message = ""
        model.via(dev, { d -> (Int, Int, [UInt8]) in
            let c = try d.macroCount(), size = try d.macroBufferSize()
            guard c > 0, size > 0 else { return (0, 0, []) }
            return (c, size, try d.readMacroBuffer(size: size, count: c))
        }) { r in
            loading = false
            switch r {
            case .success(let (c, size, buf)):
                count = c; bufferSize = size; original = buf
                macros = Macros.decode(buffer: buf, count: c)
                selected = min(selected, max(0, c - 1))
                loaded = true
                message = L("\(c) macro")
            case .failure(let e):
                message = L("Lỗi: \(e.localizedDescription)")
            }
        }
    }

    private func save() {
        let new = encoded, old = original, c = count
        guard new.count <= bufferSize else { return }
        saving = true
        model.via(watcher.device, { d -> (Int, [UInt8]) in
            let n = try d.writeMacroBuffer(new, old: old)
            return (n, try d.readMacroBuffer(size: new.count, count: c))
        }) { r in
            saving = false
            switch r {
            case .success(let (n, back)):
                original = back
                let ok = Macros.decode(buffer: back, count: count) == macros
                message = ok ? L("Đã ghi (\(n) khối)") : L("Bàn phím lưu khác với bản sửa, hãy đọc lại")
                model.log(L("Macro: ghi \(n) khối, \(new.count) byte"))
                model.notify(ok ? L("Đã lưu macro vào bàn phím") : message, error: !ok)
            case .failure(let e):
                message = L("Lỗi: \(e.localizedDescription)")
                model.notify(message, error: true)
            }
        }
    }

    private func exportFile() {
        let p = NSSavePanel()
        p.allowedContentTypes = [.json]
        p.nameFieldStringValue = "macros.json"
        guard p.runModal() == .OK, let url = p.url else { return }
        do {
            let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted]
            try enc.encode(macros).write(to: url)
            message = L("Đã xuất \(url.lastPathComponent)")
        } catch { message = L("Lỗi: \(error.localizedDescription)") }
    }

    private func importFile() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.json]
        guard p.runModal() == .OK, let url = p.url else { return }
        do {
            let m = try JSONDecoder().decode([[MacroStep]].self, from: Data(contentsOf: url))
            macros = (0..<count).map { $0 < m.count ? m[$0] : [] }
            message = m.count > count ? L("Đã nhập \(count)/\(m.count) macro (bàn phím có \(count) ô)") : L("Đã nhập, bấm Ghi để lưu")
        } catch { message = L("File macro không hợp lệ") }
    }
}

// MARK: one step

private struct StepRow: View {
    @Binding var step: MacroStep
    let canUp: Bool, canDown: Bool
    let move: (Int) -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            content
            Spacer(minLength: 4)
            Button { move(-1) } label: { Image(systemName: "chevron.up") }.disabled(!canUp)
            Button { move(1) } label: { Image(systemName: "chevron.down") }.disabled(!canDown)
            Button(role: .destructive, action: delete) { Image(systemName: "minus.circle") }
        }
        .buttonStyle(.borderless)
        .padding(8)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .text(let t):
            Image(systemName: "character.cursor.ibeam").frame(width: 18)
            TextField(L("Đoạn chữ cần gõ"), text: Binding(get: { t }, set: { step = .text(Macros.typeable($0)) }))
                .textFieldStyle(.roundedBorder)
            Toggle(L("Enter cuối"), isOn: Binding(get: { t.hasSuffix("\n") }, set: {
                let base = t.hasSuffix("\n") ? String(t.dropLast()) : t
                step = .text($0 ? base + "\n" : base)
            }))
            .toggleStyle(.checkbox)
        case .tap(let k), .down(let k), .up(let k):
            Image(systemName: "keyboard").frame(width: 18)
            Picker("", selection: Binding(get: { kind }, set: { setKind($0, k) })) {
                Text(L("Bấm")).tag(0); Text(L("Giữ")).tag(1); Text(L("Thả")).tag(2)
            }
            .labelsHidden().pickerStyle(.segmented).frame(width: 150)
            KeyPickerMenu(code: k) { setKind(kind, $0) }
        case .delay(let ms):
            Image(systemName: "timer").frame(width: 18)
            Text(L("Chờ"))
            TextField("", value: Binding(get: { ms }, set: { step = .delay(max(0, min($0, Macros.maxDelay))) }), format: .number)
                .textFieldStyle(.roundedBorder).frame(width: 80)
            Text("ms").foregroundStyle(.secondary)
        case .raw(let b):
            Image(systemName: "questionmark.square.dashed").frame(width: 18)
            Text(L("Bước không sửa được ở đây: \(b.map { String(format: "%02X", $0) }.joined(separator: " "))"))
                .font(.caption.monospaced()).foregroundStyle(.secondary)
        }
    }

    private var kind: Int {
        switch step { case .down: return 1; case .up: return 2; default: return 0 }
    }

    private func setKind(_ kind: Int, _ k: UInt8) {
        step = kind == 1 ? .down(k) : kind == 2 ? .up(k) : .tap(k)
    }
}

// MARK: shared pickers

/// Menu of every 8-bit keycode, grouped like the keymap editor.
struct KeyPickerMenu: View {
    let code: UInt8
    let pick: (UInt8) -> Void

    var body: some View {
        Menu {
            ForEach(Keycodes.macroKeys) { c in
                Menu(c.name) {
                    ForEach(c.entries) { e in
                        Button("\(e.label)  —  \(e.title)") { pick(UInt8(e.code)) }
                    }
                }
            }
        } label: {
            Text(code == 0 ? L("Chọn phím") : Keycodes.label(UInt16(code)))
                .font(.system(size: 12, weight: .medium))
                .frame(minWidth: 60)
        }
        .fixedSize()
        .help(code == 0 ? "" : Keycodes.title(UInt16(code)))
    }
}

/// Modifier checkboxes (left-hand keycodes) plus a key, for adding a whole shortcut to a macro.
struct ShortcutPicker: View {
    let done: ([UInt8], UInt8) -> Void
    @State private var ctrl = false
    @State private var shift = false
    @State private var alt = false
    @State private var cmd = true
    @State private var key: UInt8 = 0x06   // C

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Phím tắt")).font(.headline)
            HStack {
                Toggle("⌃ Ctrl", isOn: $ctrl); Toggle("⇧ Shift", isOn: $shift)
                Toggle("⌥ Opt", isOn: $alt); Toggle("⌘ Cmd", isOn: $cmd)
            }
            .toggleStyle(.checkbox)
            HStack {
                Text(L("Phím:"))
                KeyPickerMenu(code: key) { key = $0 }
                Spacer()
                Button(L("Thêm")) {
                    let mods: [UInt8] = [(ctrl, 0xE0), (shift, 0xE1), (alt, 0xE2), (cmd, 0xE3)].filter(\.0).map(\.1)
                    done(mods, key)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
        .frame(width: 340)
    }
}

/// Builds combo / mod-tap / layer-tap / one-shot keycodes for the keymap editor.
struct KeyBuilderView: View {
    let layers: Int
    let assign: (UInt16) -> Void

    @State private var kind: KeyBuilder.Kind
    @State private var ctrl: Bool
    @State private var shift: Bool
    @State private var alt: Bool
    @State private var gui: Bool
    @State private var right: Bool
    @State private var key: UInt8
    @State private var layer: Int

    init(initial: UInt16, layers: Int, assign: @escaping (UInt16) -> Void) {
        self.layers = layers
        self.assign = assign
        let p = KeyBuilder.parse(initial)
        let m = p?.mods ?? [.gui]
        _kind = State(initialValue: p?.kind ?? .combo)
        _ctrl = State(initialValue: m.contains(.ctrl)); _shift = State(initialValue: m.contains(.shift))
        _alt = State(initialValue: m.contains(.alt)); _gui = State(initialValue: m.contains(.gui))
        _right = State(initialValue: m.contains(.right))
        let k = p?.key ?? (initial <= 0xFF && initial >= 0x04 ? UInt8(initial) : 0x04)
        _key = State(initialValue: k == 0 ? 0x04 : k)
        _layer = State(initialValue: min(p?.layer ?? 1, max(0, layers - 1)))
    }

    private var mods: KeyBuilder.Mods {
        var m: KeyBuilder.Mods = []
        if ctrl { m.insert(.ctrl) }; if shift { m.insert(.shift) }
        if alt { m.insert(.alt) }; if gui { m.insert(.gui) }; if right { m.insert(.right) }
        return m
    }

    private var result: UInt16? { KeyBuilder.make(kind, mods: mods, key: key, layer: layer) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Mã nâng cao")).font(.headline)
            Picker("", selection: $kind) {
                ForEach(KeyBuilder.Kind.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            if kind.needsMods {
                HStack {
                    Toggle("Ctrl", isOn: $ctrl); Toggle("Shift", isOn: $shift)
                    Toggle("Opt/Alt", isOn: $alt); Toggle("Cmd/Win", isOn: $gui)
                }
                .toggleStyle(.checkbox)
                Toggle(L("Dùng mod bên phải"), isOn: $right).toggleStyle(.checkbox)
            }
            if kind == .layerTap {
                Picker(L("Layer khi giữ"), selection: $layer) {
                    ForEach(0..<max(1, layers), id: \.self) { Text(L("Layer \($0)")).tag($0) }
                }
                .frame(width: 220)
            }
            if kind.needsKey {
                HStack { Text(L("Phím:")); KeyPickerMenu(code: key) { key = $0 } }
            }
            Divider()
            HStack {
                if let c = result {
                    Text(Keycodes.label(c)).font(.headline.monospaced())
                    Text(String(format: "0x%04X", c)).font(.caption.monospaced()).foregroundStyle(.secondary)
                } else {
                    Text(L("Chọn ít nhất một mod")).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button(L("Gán")) { if let c = result { assign(c) } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(result == nil)
            }
            if let c = result { Text(Keycodes.title(c)).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(14)
        .frame(width: 380)
    }
}
