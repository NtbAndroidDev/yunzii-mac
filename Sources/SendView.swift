import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// "Gửi ảnh": an empty start screen until something is loaded, then the editor with a fixed send bar.
struct SendView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    @State private var dropHover = false

    var body: some View {
        Group {
            if model.media == nil { StartView(dropHover: dropHover) } else { EditorView(dropHover: dropHover) }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropHover) { providers in
            model.loadDropped(providers, append: false, device: watcher.device)
            return true
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button { model.openPanel(append: false, device: watcher.device) } label: { Label(L("Mở file"), systemImage: "folder") }
                    .help(L("Mở ảnh / GIF / video (⌘O)"))
                Button { model.showTextGen = true } label: { Label(L("Tạo chữ"), systemImage: "textformat") }
                    .help(L("Tạo chữ / sticker (⌘T)"))
                Button { model.pasteFromClipboard(device: watcher.device) } label: { Label(L("Dán"), systemImage: "doc.on.clipboard") }
                    .help(L("Dán ảnh từ clipboard (⌘⇧V)"))
            }
        }
    }
}

// MARK: start (nothing loaded)

struct StartView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    @EnvironmentObject var store: Store
    let dropHover: Bool

    private var recent: [LibraryItem] {
        store.items.filter { $0.uploads > 0 }
            .sorted { ($0.lastUploaded ?? $0.created) > ($1.lastUploaded ?? $1.created) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                dropZone
                if !recent.isEmpty { recentRow }
            }
            .padding(24)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
    }

    private var dropZone: some View {
        VStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(colors: [Color(white: 0.24), Color(white: 0.10)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 92, height: 132)
                    .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
                RoundedRectangle(cornerRadius: 3).fill(Color.black).frame(width: 72, height: 112)
                Image(systemName: dropHover ? "arrow.down.circle.fill" : "photo.on.rectangle.angled")
                    .font(.system(size: 28)).foregroundStyle(.white.opacity(0.7))
            }
            VStack(spacing: 4) {
                Text(dropHover ? L("Thả để mở") : L("Kéo thả ảnh, GIF hoặc video vào đây"))
                    .font(.title3.weight(.semibold))
                Text(L("Thả nhiều ảnh cùng lúc để ghép thành ảnh động"))
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button { model.openPanel(append: false, device: watcher.device) } label: {
                    Label(L("Chọn file…"), systemImage: "folder")
                }
                .buttonStyle(.borderedProminent)
                Button { model.showTextGen = true } label: { Label(L("Tạo chữ / sticker"), systemImage: "textformat") }
                Button { model.pasteFromClipboard(device: watcher.device) } label: { Label(L("Dán ảnh"), systemImage: "doc.on.clipboard") }
            }
            .controlSize(.large)
        }
        .padding(.vertical, 36)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.accentColor.opacity(dropHover ? 0.12 : 0.04)))
        .overlay(RoundedRectangle(cornerRadius: 16)
            .strokeBorder(dropHover ? Color.accentColor : Color.secondary.opacity(0.35),
                          style: StrokeStyle(lineWidth: dropHover ? 2.5 : 1.5, dash: [7, 5])))
        .animation(.easeOut(duration: 0.15), value: dropHover)
    }

    private var recentRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L("Gửi lại nhanh")).font(.headline)
                Text(L("bấm để gửi, chuột phải để sửa")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(L("Mở Thư viện")) { model.tab = .library }.buttonStyle(.link)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(recent.prefix(12)) { it in RecentTile(item: it) }
                }
                .padding(.bottom, 4)
            }
        }
    }
}

struct RecentTile: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    @EnvironmentObject var store: Store
    let item: LibraryItem
    @State private var thumb: CGImage?
    @State private var hover = false

    var body: some View {
        let canSend = watcher.device != nil && !model.busy
        VStack(spacing: 5) {
            ZStack {
                Color.black
                if let thumb { Image(decorative: thumb, scale: 1).resizable().interpolation(.none).aspectRatio(contentMode: .fit) }
                if hover {
                    Color.black.opacity(0.5)
                    Image(systemName: canSend ? "arrow.up.circle.fill" : "cable.connector").font(.title2).foregroundStyle(.white)
                }
            }
            .frame(width: 60, height: 90)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(hover ? 0.6 : 0.2)))
            Text(item.name).font(.caption2).lineLimit(1).frame(width: 76)
        }
        .onHover { hover = $0 }
        .onTapGesture { if canSend { model.resend(item, device: watcher.device) } }
        .help(watcher.device == nil ? L("Cắm bàn phím để gửi") : L("Gửi \"\(item.name)\""))
        .contextMenu {
            Button(L("Gửi lên bàn phím")) { model.resend(item, device: watcher.device) }.disabled(!canSend)
            Button(L("Mở để sửa")) { model.openForEditing(item, device: watcher.device) }
        }
        .onAppear {
            if thumb == nil {
                let f = store.frames(for: item)
                thumb = f.isEmpty ? nil : f[min(item.posterIndex, f.count - 1)]
            }
        }
    }
}

// MARK: editor (something loaded)

struct EditorView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    let dropHover: Bool

    private var showStrip: Bool { (model.media?.frames.count ?? 0) > 1 || model.kind == .animation }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                previewColumn
                    .frame(width: 320)
                    .padding(.vertical, 16)
                Divider()
                SendSettings()
            }
            if showStrip {
                Divider()
                FrameStrip().padding(.horizontal, 16).padding(.vertical, 10)
            }
            SendBar()
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button { model.clearMedia() } label: { Label(L("Đóng ảnh"), systemImage: "xmark.circle") }
                    .help(L("Đóng ảnh đang sửa, quay lại màn bắt đầu (⌘⇧W)"))
            }
        }
    }

    private var previewColumn: some View {
        VStack(spacing: 10) {
            ScreenMockup(dropHover: dropHover)
            if let m = model.media {
                VStack(spacing: 2) {
                    Text(m.name).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                    Text(previewCaption).font(.caption).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
            }
            Text(L("Thả file khác vào để thay ảnh"))
                .font(.caption2).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
    }

    private var previewCaption: String {
        let s = model.targetSize(for: watcher.device)
        let n = model.preview.count
        return "\(s.w)×\(s.h)" + (model.kind == .animation && n > 1 ? L(" · \(n) khung · \(model.fps) fps") : "")
    }
}

/// Settings column: where on the keyboard, then framing. Nothing here is needed before an image is loaded.
struct SendSettings: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    @EnvironmentObject var store: Store
    @State private var askProfileName = false
    @State private var newProfileName = ""

    var body: some View {
        Form {
            Section {
                DestinationPicker()
                destinationNotes
            } header: {
                Text(L("Hiển thị ở đâu trên bàn phím"))
            }

            if model.kind == .animation {
                Section(L("Ảnh động")) {
                    LabeledContent(L("Tốc độ")) {
                        HStack {
                            Slider(value: Binding(get: { Double(model.fps) }, set: { model.fps = Int($0) }), in: 1...60, step: 1)
                            Text("\(model.fps) fps").monospacedDigit().frame(width: 50, alignment: .trailing)
                        }
                    }
                }
            } else {
                Section {
                    Toggle(isOn: $model.replacePicture) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("Thay ảnh đang hiển thị"))
                            Text(model.replacePicture
                                 ? L("Ảnh cũ trên trang ảnh sẽ bị thay.")
                                 : L("Thêm vào danh sách ảnh; chuyển qua lại bằng phím tắt trên bàn phím."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section {
                Picker(L("Căn chỉnh"), selection: $model.fit) {
                    ForEach(Fit.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker(L("Xoay"), selection: $model.rotation) {
                    Text("0°").tag(0); Text("90°").tag(1); Text("180°").tag(2); Text("270°").tag(3)
                }
                .pickerStyle(.segmented)
            } header: {
                HStack {
                    Text(L("Khung hình"))
                    Spacer()
                    presetMenu
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 420, maxWidth: .infinity)
        .alert(L("Lưu preset"), isPresented: $askProfileName) {
            TextField(L("Tên preset"), text: $newProfileName)
            Button(L("Lưu")) {
                let n = newProfileName.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { store.saveProfile(model.currentProfile(named: n)); model.notify(L("Đã lưu preset \"\(n)\"")) }
            }
            Button(L("Huỷ"), role: .cancel) {}
        } message: { Text(L("Lưu vị trí hiển thị, căn chỉnh, xoay và tốc độ hiện tại để dùng lại.")) }
    }

    @ViewBuilder private var destinationNotes: some View {
        let frames = model.media?.frames.count ?? 0
        if model.kind == .picture && frames > 1 {
            note(L("Trang ảnh chỉ hiện ảnh tĩnh: chỉ khung đầu tiên được gửi. Chọn Trang GIF để giữ chuyển động."), "info.circle", .orange)
        } else if model.kind == .animation && frames > model.frameLimit() {
            note(L("\(frames) khung vượt giới hạn \(model.frameLimit()): app sẽ lấy đều \(model.frameLimit()) khung (khung mờ ở dải bên dưới bị bỏ)."),
                 "scissors", .orange)
        } else if model.destination == .home, let d = watcher.device, d.pid != LCD.al80PID {
            note(L("Góc Home chỉ có trên AL80."), "exclamationmark.triangle", .red)
        }
    }

    private func note(_ s: String, _ icon: String, _ c: Color) -> some View {
        Label { Text(s).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: icon).foregroundStyle(c) }
            .font(.caption)
    }

    private var presetMenu: some View {
        Menu {
            if store.profiles.isEmpty { Text(L("Chưa có preset")) }
            ForEach(store.profiles) { p in Button(p.name) { model.apply(p, device: watcher.device) } }
            Divider()
            Button(L("Lưu cài đặt hiện tại…")) { newProfileName = ""; askProfileName = true }
            if !store.profiles.isEmpty {
                Menu(L("Xoá preset")) {
                    ForEach(store.profiles) { p in Button(p.name, role: .destructive) { store.deleteProfile(p.id) } }
                }
            }
        } label: { Label(L("Preset"), systemImage: "slider.horizontal.3").font(.caption) }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .textCase(nil)
    }
}

/// One choice instead of "kind" + "target": each card is a real place on the keyboard screen.
struct DestinationPicker: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(Destination.allCases) { d in card(d) }
        }
        .padding(.vertical, 2)
    }

    private func card(_ d: Destination) -> some View {
        let on = model.destination == d
        let screen = watcher.device?.size ?? LCD.screens[LCD.al80PID]!
        return Button { model.destination = d } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: d.icon)
                    .font(.title3)
                    .foregroundStyle(on ? Color.white : Color.accentColor)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 7).fill(on ? Color.accentColor : Color.accentColor.opacity(0.12)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.title).font(.callout.weight(.semibold))
                    Text(d.subtitle(screen: screen)).font(.caption2).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 9).fill(on ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: on ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Fixed bottom bar: what will be sent, how long it takes, and the one primary action.
struct SendBar: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher

    var body: some View {
        HStack(spacing: 12) {
            if watcher.device == nil {
                Label(L("Cắm bàn phím bằng cáp USB để gửi"), systemImage: "cable.connector")
                    .foregroundStyle(.orange)
            } else if !model.preview.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    Text(summary).font(.callout.weight(.medium))
                    Text(L("Ghi vào bộ nhớ flash của bàn phím, đừng gửi liên tục"))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                ProgressView().controlSize(.small)
                Text(L("Đang chuẩn bị ảnh…")).foregroundStyle(.secondary)
            }
            Spacer()
            Button { model.upload(device: watcher.device) } label: {
                Label(L("Gửi lên bàn phím"), systemImage: "arrow.up.circle.fill")
                    .font(.headline)
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(model.busy || model.preview.isEmpty || watcher.device == nil)
            .help(L("Gửi (⌘↩)"))
        }
        .font(.callout)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private var summary: String {
        var parts = [model.destination.title]
        if model.kind == .animation { parts.append(L("\(model.preview.count) khung")) }
        parts.append("≈ \(formatDuration(model.estimatedSeconds(device: watcher.device)))")
        return parts.joined(separator: " · ")
    }
}

// MARK: screen mockup (preview inside a keyboard-screen bezel)

struct ScreenMockup: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    let dropHover: Bool

    var body: some View {
        let size = model.targetSize(for: watcher.device)
        let scale = min(300.0 / Double(size.h), 250.0 / Double(size.w), 3.0)
        let w = Double(size.w) * scale, h = Double(size.h) * scale
        ZStack {
            RoundedRectangle(cornerRadius: 18)
                .fill(LinearGradient(colors: [Color(white: 0.22), Color(white: 0.10)], startPoint: .top, endPoint: .bottom))
                .frame(width: w + 34, height: h + 34)
                .shadow(color: .black.opacity(0.35), radius: 10, y: 5)
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(dropHover ? Color.accentColor : Color.white.opacity(0.08), lineWidth: dropHover ? 3 : 1)
                .frame(width: w + 34, height: h + 34)
            ZStack {
                Color.black
                if model.preview.isEmpty {
                    ProgressView().controlSize(.small).colorScheme(.dark)
                } else {
                    PreviewPlayer(frames: model.preview.map(\.image), fps: model.kind == .animation ? model.fps : 1)
                }
            }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 3))
        }
        .frame(height: 340)
    }
}
