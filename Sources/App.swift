import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct AL80ScreenApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var watcher: HIDWatcher
    @StateObject private var model: AppModel
    @StateObject private var scheduler: Scheduler

    init() {
        let w = HIDWatcher(), m = AppModel()
        _watcher = StateObject(wrappedValue: w)
        _model = StateObject(wrappedValue: m)
        _scheduler = StateObject(wrappedValue: Scheduler(model: m, watcher: w))
    }

    var body: some Scene {
        // Single main window; closing it keeps the app (and its schedule) running in the menu bar.
        Window("Yunzii for Mac", id: "main") {
            ContentView()
                .environmentObject(watcher)
                .environmentObject(model)
                .environmentObject(Store.shared)
                .environmentObject(scheduler)
                .frame(minWidth: 960, minHeight: 760)
        }
        .windowResizability(.contentMinSize)
        .commands { AppCommands(model: model, watcher: watcher) }

        MenuBarExtra {
            MenuBarContent()
                .environmentObject(watcher)
                .environmentObject(model)
                .environmentObject(Store.shared)
                .environmentObject(scheduler)
        } label: {
            MenuBarLabel(connected: watcher.device != nil)
        }
    }
}

extension Notification.Name { static let showMainWindow = Notification.Name("AL80ShowMainWindow") }

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Clicking the Dock icon with no window open brings the main window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { NotificationCenter.default.post(name: .showMainWindow, object: nil) }
        return true
    }
}

/// Menu bar icon. It always exists, so it also owns "open the main window" (launch, Dock click).
struct MenuBarLabel: View {
    let connected: Bool
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: connected ? "keyboard.fill" : "keyboard")
            .onAppear {
                // Window scenes may restore as closed; make sure a fresh launch shows the window.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    if !NSApp.windows.contains(where: { $0.isVisible && $0.title == "Yunzii for Mac" }) {
                        openWindow(id: "main")
                        NSApp.activate(ignoringOtherApps: true)
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .showMainWindow)) { _ in
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }
    }
}

// MARK: menus & shortcuts

struct AppCommands: Commands {
    @ObservedObject var model: AppModel
    @ObservedObject var watcher: HIDWatcher

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Mở ảnh / GIF / video…") { model.tab = 0; model.openPanel(append: false, device: watcher.device) }
                .keyboardShortcut("o")
            Button("Tạo chữ / sticker…") { model.tab = 0; model.showTextGen = true }
                .keyboardShortcut("t")
            Button("Dán ảnh từ clipboard") { model.tab = 0; model.pasteFromClipboard(device: watcher.device) }
                .keyboardShortcut("v", modifiers: [.command, .shift])
        }
        CommandMenu("Bàn phím") {
            Button("Gửi lên bàn phím") { model.upload(device: watcher.device) }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(model.busy || model.preview.isEmpty || watcher.device == nil)
            Button("Lưu vào thư viện") { model.saveToLibrary() }
                .keyboardShortcut("s")
                .disabled(model.preview.isEmpty)
            Divider()
            Button("Đồng bộ giờ") {
                model.run("Đồng bộ giờ", on: watcher.device, history: "Đồng bộ giờ") { d, _ in try d.syncTime(); return "Đã đồng bộ giờ" }
            }
            .disabled(watcher.device == nil || model.busy)
            ForEach(LCDDevice.Page.allCases, id: \.self) { p in
                Button("Chuyển sang \(p.title)") { model.switchPage(p, device: watcher.device) }
                    .disabled(watcher.device == nil || model.busy)
            }
        }
        CommandGroup(before: .toolbar) {
            ForEach(Array(AppTab.allCases.enumerated()), id: \.offset) { i, t in
                Button(t.title) { model.tab = i }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
            }
            Divider()
        }
    }
}

enum AppTab: CaseIterable {
    case send, library, history, lighting, keymap, device, schedule
    var title: String { ["Gửi ảnh", "Thư viện", "Lịch sử", "Đèn RGB", "Keymap", "Thiết bị", "Lịch tự động"][AppTab.allCases.firstIndex(of: self)!] }
    var icon: String { ["photo", "square.grid.2x2", "clock.arrow.circlepath", "lightbulb", "keyboard", "info.circle", "calendar.badge.clock"][AppTab.allCases.firstIndex(of: self)!] }
}


// MARK: main window

struct ContentView: View {
    @EnvironmentObject var watcher: HIDWatcher
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var store: Store
    @State private var dropHover = false
    @State private var showLog = false
    @State private var newProfileName = ""
    @State private var askProfileName = false
    @State private var confirmClear: ClearKind?

    enum ClearKind: Identifiable { case pictures, gif; var id: Int { self == .pictures ? 0 : 1 } }

    var body: some View {
        VStack(spacing: 0) {
            header
            if watcher.device == nil { disconnectedBanner }
            Divider()
            TabView(selection: $model.tab) {
                sendTab.tabItem { Label(AppTab.send.title, systemImage: AppTab.send.icon) }.tag(0)
                LibraryView(openEditor: { model.tab = 0 })
                    .tabItem { Label(AppTab.library.title, systemImage: AppTab.library.icon) }.tag(1)
                HistoryView().tabItem { Label(AppTab.history.title, systemImage: AppTab.history.icon) }.tag(2)
                LightingView().tabItem { Label(AppTab.lighting.title, systemImage: AppTab.lighting.icon) }.tag(3)
                KeymapView().tabItem { Label(AppTab.keymap.title, systemImage: AppTab.keymap.icon) }.tag(4)
                DeviceInfoView().tabItem { Label(AppTab.device.title, systemImage: AppTab.device.icon) }.tag(5)
                ScheduleView().tabItem { Label(AppTab.schedule.title, systemImage: AppTab.schedule.icon) }.tag(6)
            }
            .padding(.top, 6)
            Divider()
            footer
        }
        .overlay(alignment: .top) { toastView }
        .animation(.spring(duration: 0.35), value: model.toast)
        .sheet(isPresented: $model.showTextGen) {
            TextGeneratorView().environmentObject(model).environmentObject(watcher)
        }
        .alert("Lưu profile", isPresented: $askProfileName) {
            TextField("Tên profile", text: $newProfileName)
            Button("Lưu") {
                let n = newProfileName.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { store.saveProfile(model.currentProfile(named: n)); model.notify("Đã lưu profile \"\(n)\"") }
            }
            Button("Huỷ", role: .cancel) {}
        } message: { Text("Lưu loại, đích gửi, căn chỉnh, xoay, tốc độ hiện tại để dùng lại.") }
        .confirmationDialog(confirmClear == .gif ? "Xoá ảnh động trên trang GIF?" : "Xoá tất cả ảnh tĩnh trên bàn phím?",
                            isPresented: Binding(get: { confirmClear != nil }, set: { if !$0 { confirmClear = nil } })) {
            Button("Xoá", role: .destructive) {
                if confirmClear == .gif {
                    model.run("Xoá GIF", on: watcher.device, history: "Xoá GIF") { d, _ in try d.clearAnimation(); return "Đã xoá GIF" }
                } else {
                    model.run("Xoá ảnh", on: watcher.device, history: "Xoá ảnh tĩnh") { d, _ in try d.clearPicture(times: 16); return "Đã xoá ảnh tĩnh" }
                }
                confirmClear = nil
            }
        } message: { Text("Không hoàn tác được trên bàn phím. Ảnh đã gửi vẫn còn trong Thư viện để gửi lại.") }
        .onChange(of: model.kind) { _ in model.rerender(device: watcher.device) }
        .onChange(of: model.target) { _ in model.rerender(device: watcher.device) }
        .onChange(of: model.fit) { _ in model.rerender(device: watcher.device) }
        .onChange(of: model.rotation) { _ in model.rerender(device: watcher.device) }
        .onChange(of: watcher.device?.pid) { _ in model.rerender(device: watcher.device) }
        .onAppear { DemoMode.apply(model: model, watcher: watcher) }
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(watcher.device == nil ? Color.red : Color.green)
                    .frame(width: 9, height: 9)
                    .shadow(color: watcher.device == nil ? .red : .green, radius: 3)
                if let d = watcher.device {
                    if watcher.devices.count > 1 {
                        Picker("", selection: Binding(get: { watcher.device?.locationID }, set: { watcher.selectedLocation = $0 })) {
                            ForEach(watcher.devices, id: \.locationID) { Text(watcher.displayName($0)).tag(Optional($0.locationID)) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    } else {
                        Button { model.tab = 5 } label: { Text(d.name).font(.headline) }
                            .buttonStyle(.plain)
                            .help("Xem thông tin bàn phím (⌘6)")
                    }
                    Text("màn \(d.size.w)×\(d.size.h)")
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.15)))
                } else {
                    Text("Chưa kết nối").font(.headline).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Menu {
                ForEach(LCDDevice.Page.allCases, id: \.self) { p in
                    Button(p.title.prefix(1).uppercased() + p.title.dropFirst()) { model.switchPage(p, device: watcher.device) }
                }
            } label: { Label("Chuyển trang", systemImage: "rectangle.stack") }
                .fixedSize()
            Button { model.run("Đồng bộ giờ", on: watcher.device, history: "Đồng bộ giờ") { d, _ in try d.syncTime(); return "Đã đồng bộ giờ" } }
                label: { Label("Đồng bộ giờ", systemImage: "clock") }
        }
        .disabled(model.busy)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    private var disconnectedBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "cable.connector").foregroundStyle(.orange)
            Text("Chưa thấy bàn phím. Cắm cáp USB (chế độ dây) — Bluetooth và 2.4G không điều khiển được màn hình.")
                .font(.callout)
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 7)
        .background(Color.orange.opacity(0.12))
    }

    // MARK: send tab

    private var sendTab: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 18) {
                VStack(spacing: 10) {
                    ScreenMockup(dropHover: dropHover)
                        .onTapGesture { model.openPanel(append: false, device: watcher.device) }
                    HStack(spacing: 8) {
                        Button { model.openPanel(append: false, device: watcher.device) } label: { Label("Chọn file", systemImage: "folder") }
                        Button { model.showTextGen = true } label: { Label("Tạo chữ", systemImage: "textformat") }
                        Button { model.pasteFromClipboard(device: watcher.device) } label: { Image(systemName: "doc.on.clipboard") }
                            .help("Dán ảnh từ clipboard (⌘⇧V)")
                    }
                    if let m = model.media {
                        Text("\(m.name) · \(m.frames.count) khung")
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle).frame(width: 290)
                    }
                }
                controls
            }
            .padding([.horizontal, .top], 16)
            .padding(.bottom, 8)

            if model.media != nil {
                FrameStrip().padding(.horizontal, 16).padding(.bottom, 10)
            } else {
                QuickStartView().padding(.horizontal, 16).padding(.bottom, 12)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropHover) { providers in
            model.loadDropped(providers, append: false, device: watcher.device)
            return true
        }
        .overlay { if model.uploading { UploadOverlay() } }
    }

    // MARK: controls

    private var controls: some View {
        Form {
            Section {
                LabeledContent("Profile") {
                    Menu {
                        if store.profiles.isEmpty { Text("Chưa có profile") }
                        ForEach(store.profiles) { p in Button(p.name) { model.apply(p, device: watcher.device) } }
                        Divider()
                        Button("Lưu cài đặt hiện tại…") { newProfileName = ""; askProfileName = true }
                        if !store.profiles.isEmpty {
                            Menu("Xoá profile") {
                                ForEach(store.profiles) { p in Button(p.name, role: .destructive) { store.deleteProfile(p.id) } }
                            }
                        }
                    } label: { Label("Chọn", systemImage: "slider.horizontal.3") }
                    .fixedSize()
                }
                Picker("Loại", selection: $model.kind) {
                    ForEach(UploadKind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                if model.kind == .animation {
                    Picker("Gửi tới", selection: $model.target) {
                        ForEach(AnimationTarget.allCases) { t in Text("\(t.title) (≤\(t.frameLimit) khung)").tag(t) }
                    }
                    LabeledContent("Tốc độ") {
                        HStack {
                            Slider(value: Binding(get: { Double(model.fps) }, set: { model.fps = Int($0) }), in: 1...60, step: 1)
                            Text("\(model.fps) fps").monospacedDigit().frame(width: 50, alignment: .trailing)
                        }
                    }
                } else {
                    Toggle("Thay ảnh hiện tại", isOn: $model.replacePicture)
                        .help("Tắt = thêm vào danh sách ảnh để chuyển qua lại bằng phím tắt trên bàn phím")
                    if let m = model.media, m.frames.count > 1 {
                        Label("Ảnh tĩnh chỉ gửi khung đầu tiên", systemImage: "info.circle").font(.caption).foregroundStyle(.orange)
                    }
                }
            }

            Section("Khung hình") {
                Picker("Căn chỉnh", selection: $model.fit) {
                    ForEach(Fit.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Xoay", selection: $model.rotation) {
                    Text("0°").tag(0); Text("90°").tag(1); Text("180°").tag(2); Text("270°").tag(3)
                }
                .pickerStyle(.segmented)
                LabeledContent("Ghép ảnh tĩnh") {
                    Stepper(value: $model.stillDelay, in: 0.1...10, step: 0.1) {
                        Text(String(format: "%.1f giây / ảnh", model.stillDelay)).monospacedDigit()
                    }
                }
                .help("Thời gian mỗi ảnh khi thả nhiều ảnh tĩnh để ghép thành GIF")
            }

            Section {
                HStack(spacing: 8) {
                    Button {
                        model.upload(device: watcher.device)
                    } label: {
                        VStack(spacing: 1) {
                            Label("Gửi lên bàn phím", systemImage: "arrow.up.circle.fill").font(.headline)
                            if !model.preview.isEmpty {
                                Text("≈ \(formatDuration(model.estimatedSeconds(device: watcher.device))) · ⌘↩")
                                    .font(.caption2).opacity(0.85)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(model.busy || model.preview.isEmpty || watcher.device == nil)
                    .help(watcher.device == nil ? "Chưa thấy bàn phím" : model.preview.isEmpty ? "Chưa có ảnh" : "Gửi (⌘↩)")

                    Button { model.saveToLibrary() } label: {
                        Image(systemName: "tray.and.arrow.down").frame(minHeight: 34)
                    }
                    .controlSize(.large)
                    .help("Lưu vào thư viện, không gửi (⌘S)")
                    .disabled(model.preview.isEmpty)
                }
                HStack {
                    Button("Xoá ảnh tĩnh…") { confirmClear = .pictures }
                    Button("Xoá GIF…") { confirmClear = .gif }
                    Spacer()
                    Label("Lưu vào flash — đừng gửi liên tục", systemImage: "exclamationmark.triangle")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .disabled(model.busy || watcher.device == nil)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 440)
    }

    // MARK: toast & footer

    @ViewBuilder private var toastView: some View {
        if let t = model.toast {
            HStack(spacing: 8) {
                Image(systemName: t.isError ? "exclamationmark.octagon.fill" : "checkmark.circle.fill")
                    .foregroundStyle(t.isError ? .red : .green)
                Text(t.text).font(.callout.weight(.medium)).lineLimit(2)
                Button { model.toast = nil } label: { Image(systemName: "xmark").font(.caption) }.buttonStyle(.plain)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(t.isError ? Color.red.opacity(0.5) : Color.secondary.opacity(0.2)))
            .shadow(radius: 8, y: 3)
            .padding(.top, 56)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(model.status).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                Spacer()
                Toggle("Log HID", isOn: $model.verbose).toggleStyle(.checkbox).font(.caption)
                Button(showLog ? "Ẩn log" : "Hiện log") { showLog.toggle() }.buttonStyle(.link)
            }
            if showLog {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            ForEach(Array(model.logLines.enumerated()), id: \.offset) { i, line in
                                Text(line).font(.system(.caption, design: .monospaced)).textSelection(.enabled).id(i)
                            }
                        }
                    }
                    .frame(height: 100)
                    .onChange(of: model.logLines.count) { n in proxy.scrollTo(n - 1, anchor: .bottom) }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
    }
}

// MARK: screen mockup (preview inside a keyboard-screen bezel)

struct ScreenMockup: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    let dropHover: Bool

    var body: some View {
        let size = model.targetSize(for: watcher.device)
        let scale = min(250.0 / Double(size.h), 230.0 / Double(size.w), 3.0)
        let w = Double(size.w) * scale, h = Double(size.h) * scale
        VStack(spacing: 8) {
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
                        VStack(spacing: 6) {
                            Image(systemName: dropHover ? "arrow.down.circle.fill" : "photo.on.rectangle.angled")
                                .font(.system(size: 30))
                            Text(dropHover ? "Thả vào đây" : "Thả ảnh, GIF\nhoặc video")
                                .font(.caption.weight(.semibold))
                                .multilineTextAlignment(.center)
                        }
                        .foregroundStyle(.white.opacity(0.55))
                    } else {
                        PreviewPlayer(frames: model.preview.map(\.image), fps: model.kind == .animation ? model.fps : 1)
                    }
                }
                .frame(width: w, height: h)
                .clipShape(RoundedRectangle(cornerRadius: 3))
            }
            .frame(width: 290, height: 290)
            .contentShape(Rectangle())
            Text("Xem trước \(size.w)×\(size.h)\(model.kind == .animation && model.preview.count > 1 ? " · \(model.preview.count) khung" : "")")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

// MARK: quick start + recent uploads (shown when nothing is loaded)

struct QuickStartView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                card("folder.fill", "Mở ảnh / GIF / video", "Hoặc kéo thả vào cửa sổ · ⌘O", .blue) {
                    model.openPanel(append: false, device: watcher.device)
                }
                card("square.stack.3d.up.fill", "Ghép nhiều ảnh", "Chọn nhiều ảnh → thành GIF", .purple) {
                    model.openPanel(append: false, device: watcher.device)
                }
                card("textformat", "Tạo chữ / sticker", "Chữ chạy, emoji, gradient · ⌘T", .pink) {
                    model.showTextGen = true
                }
            }
            if !store.items.isEmpty {
                HStack {
                    Text("Gần đây").font(.headline)
                    Spacer()
                    Button("Xem thư viện") { model.tab = 1 }.buttonStyle(.link)
                }
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(store.items.prefix(10)) { it in RecentTile(item: it) }
                    }
                }
            }
        }
    }

    private func card(_ icon: String, _ title: String, _ sub: String, _ tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.title2).foregroundStyle(tint).frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.callout.weight(.semibold))
                    Text(sub).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(tint.opacity(0.10)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(tint.opacity(0.25)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        VStack(spacing: 4) {
            ZStack {
                Color.black
                if let thumb { Image(decorative: thumb, scale: 1).resizable().interpolation(.none).aspectRatio(contentMode: .fit) }
                if hover {
                    Color.black.opacity(0.45)
                    Image(systemName: "arrow.up.circle.fill").font(.title).foregroundStyle(.white)
                }
            }
            .frame(width: 54, height: 80)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            Text(item.name).font(.caption2).lineLimit(1).frame(width: 70)
        }
        .onHover { hover = $0 }
        .onTapGesture { model.resend(item, device: watcher.device) }
        .help("Bấm để gửi lại \"\(item.name)\"")
        .contextMenu {
            Button("Gửi lại") { model.resend(item, device: watcher.device) }
            Button("Mở để sửa") { model.openForEditing(item, device: watcher.device) }
        }
        .onAppear {
            if thumb == nil {
                let f = store.frames(for: item)
                thumb = f.isEmpty ? nil : f[min(item.posterIndex, f.count - 1)]
            }
        }
    }
}

// MARK: upload overlay

struct UploadOverlay: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Đang gửi lên bàn phím").font(.headline)
                }
                if let p = model.progress {
                    ProgressView(value: p).frame(width: 300)
                    HStack {
                        Text(model.status).monospacedDigit()
                        Spacer()
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            if let r = model.remainingSeconds() { Text("còn ≈ \(formatDuration(r))").monospacedDigit() }
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary).frame(width: 300)
                } else {
                    ProgressView().progressViewStyle(.linear).frame(width: 300)
                    Text(model.status).font(.caption).foregroundStyle(.secondary)
                }
                Label("Đừng rút cáp trong lúc gửi", systemImage: "cable.connector").font(.caption).foregroundStyle(.orange)
                Button("Huỷ") { model.cancel() }.keyboardShortcut(.cancelAction)
            }
            .padding(22)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .shadow(radius: 20)
        }
        .transition(.opacity)
    }
}

// MARK: demo mode (used for screenshots / UI tests)
// AL80_DEMO_TAB=<0-4>  AL80_DEMO_FILES=<path[:path...]>  AL80_DEMO_SHEET=text  AL80_DEMO_SELECT=<n>

enum DemoMode {
    @MainActor static func apply(model: AppModel, watcher: HIDWatcher) {
        let env = ProcessInfo.processInfo.environment
        if let t = env["AL80_DEMO_TAB"], let i = Int(t) { model.tab = i }
        if let f = env["AL80_DEMO_FILES"], !f.isEmpty {
            model.load(f.split(separator: ":").map { URL(fileURLWithPath: String($0)) }, device: watcher.device)
            if let s = env["AL80_DEMO_SELECT"], let n = Int(s) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    if let fr = model.media?.frames { model.selection = Set(fr.prefix(n).map(\.id)) }
                }
            }
        }
        if env["AL80_DEMO_SHEET"] == "text" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { model.showTextGen = true }
        }
        if env["AL80_DEMO_UPLOADING"] == "1" {
            model.uploading = true
            model.busy = true
            model.progress = 0.42
            model.status = "Khung 17/40"
            model.uploadStart = Date().addingTimeInterval(-30)
        }
        if let toast = env["AL80_DEMO_TOAST"] { model.notify(toast) }
    }
}
