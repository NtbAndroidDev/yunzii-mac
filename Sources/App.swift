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
                .frame(minWidth: 980, minHeight: 680)
        }
        .windowResizability(.contentMinSize)
        .commands { AppCommands(model: model, watcher: watcher) }

        Window(L("Nhật ký thiết bị"), id: "log") {
            LogView().environmentObject(model)
        }
        .defaultSize(width: 640, height: 360)

        Settings {
            SettingsView()
                .environmentObject(model)
                .environmentObject(scheduler)
        }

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
                // `Window` is a single-instance scene, so this only brings the existing window forward.
                // (Its title follows the selected page, so it cannot be found by title.)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .showMainWindow)) { _ in
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }
    }
}

// MARK: navigation

// MARK: menus & shortcuts

struct AppCommands: Commands {
    @ObservedObject var model: AppModel
    @ObservedObject var watcher: HIDWatcher
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(L("Mở ảnh / GIF / video…")) { model.tab = .send; model.openPanel(append: false, device: watcher.device) }
                .keyboardShortcut("o")
            Button(L("Tạo chữ / sticker…")) { model.tab = .send; model.showTextGen = true }
                .keyboardShortcut("t")
            Button(L("Dán ảnh từ clipboard")) { model.tab = .send; model.pasteFromClipboard(device: watcher.device) }
                .keyboardShortcut("v", modifiers: [.command, .shift])
            Divider()
            Button(L("Đóng ảnh đang sửa")) { model.clearMedia() }
                .keyboardShortcut("w", modifiers: [.command, .shift])
                .disabled(model.media == nil)
        }
        CommandMenu(L("Bàn phím")) {
            Button(L("Gửi lên bàn phím")) { model.upload(device: watcher.device) }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(model.busy || model.preview.isEmpty || watcher.device == nil)
            Divider()
            Button(L("Đồng bộ giờ")) { model.syncTime(device: watcher.device) }
                .disabled(watcher.device == nil || model.busy)
            ForEach(LCDDevice.Page.allCases, id: \.self) { p in
                Button(L("Chuyển sang \(p.title)")) { model.switchPage(p, device: watcher.device) }
                    .disabled(watcher.device == nil || model.busy)
            }
            Divider()
            Button(L("Nhật ký thiết bị")) { openWindow(id: "log") }
                .keyboardShortcut("l", modifiers: [.command, .option])
        }
        CommandGroup(before: .toolbar) {
            ForEach(Array(AppTab.allCases.enumerated()), id: \.offset) { i, t in
                Button(t.title) { model.tab = t }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
            }
            Divider()
        }
    }
}

// MARK: main window

struct ContentView: View {
    @EnvironmentObject var watcher: HIDWatcher
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var store: Store
    @State private var confirmClear: ClearKind?

    enum ClearKind: Identifiable { case pictures, gif; var id: Int { self == .pictures ? 0 : 1 } }

    var body: some View {
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 280)
        } detail: {
            detail
                .navigationTitle(model.tab.title)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) { keyboardMenu }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if model.uploading { UploadHUD().transition(.move(edge: .bottom).combined(with: .opacity)) }
                }
                .animation(.spring(duration: 0.3), value: model.uploading)
        }
        .overlay(alignment: .top) { toastView }
        .animation(.spring(duration: 0.35), value: model.toast)
        .sheet(isPresented: $model.showTextGen) {
            TextGeneratorView().environmentObject(model).environmentObject(watcher)
        }
        .confirmationDialog(confirmClear == .gif ? L("Xoá ảnh động trên trang GIF?") : L("Xoá tất cả ảnh tĩnh trên bàn phím?"),
                            isPresented: Binding(get: { confirmClear != nil }, set: { if !$0 { confirmClear = nil } })) {
            Button(L("Xoá"), role: .destructive) {
                if confirmClear == .gif {
                    model.run(L("Xoá GIF"), on: watcher.device, toast: true) { d, _ in try d.clearAnimation(); return L("Đã xoá GIF") }
                } else {
                    model.run(L("Xoá ảnh"), on: watcher.device, toast: true) { d, _ in try d.clearPicture(times: 16); return L("Đã xoá ảnh tĩnh") }
                }
                confirmClear = nil
            }
        } message: { Text(L("Không hoàn tác được trên bàn phím. Ảnh đã gửi vẫn còn trong Thư viện để gửi lại.")) }
        .onChange(of: model.kind) { _ in model.rerender(device: watcher.device) }
        .onChange(of: model.target) { _ in model.rerender(device: watcher.device) }
        .onChange(of: model.fit) { _ in model.rerender(device: watcher.device) }
        .onChange(of: model.rotation) { _ in model.rerender(device: watcher.device) }
        .onChange(of: watcher.device?.pid) { _ in model.rerender(device: watcher.device) }
        .onAppear { DemoMode.apply(model: model, watcher: watcher) }
    }

    @ViewBuilder private var detail: some View {
        switch model.tab {
        case .send: SendView()
        case .library: LibraryView()
        case .schedule: ScheduleView()
        case .lighting: LightingView()
        case .keymap: KeymapView()
        case .macros: MacroView()
        case .device: DeviceInfoView()
        }
    }

    /// Actions on the keyboard screen itself; kept away from the Send button, destructive ones last.
    private var keyboardMenu: some View {
        Menu {
            Section(L("Chuyển trang trên màn")) {
                ForEach(LCDDevice.Page.allCases, id: \.self) { p in
                    Button(p.title.prefix(1).uppercased() + p.title.dropFirst()) { model.switchPage(p, device: watcher.device) }
                }
            }
            Button { model.syncTime(device: watcher.device) } label: { Label(L("Đồng bộ giờ"), systemImage: "clock") }
            Divider()
            Button(L("Xoá tất cả ảnh tĩnh…"), role: .destructive) { confirmClear = .pictures }
            Button(L("Xoá ảnh động trang GIF…"), role: .destructive) { confirmClear = .gif }
        } label: {
            Label(L("Màn bàn phím"), systemImage: "rectangle.portrait.on.rectangle.portrait")
                .labelStyle(.titleAndIcon)
        }
        .help(watcher.device == nil ? L("Cắm bàn phím bằng cáp USB") : L("Chuyển trang, đồng bộ giờ, xoá ảnh trên bàn phím"))
        .disabled(watcher.device == nil || model.busy)
    }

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
            .padding(.top, 8)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

// MARK: sidebar

struct Sidebar: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var store: Store
    @EnvironmentObject var scheduler: Scheduler

    var body: some View {
        List(selection: Binding<AppTab?>(get: { model.tab }, set: { if let t = $0 { model.tab = t } })) {
            Section(L("Màn hình LCD")) {
                ForEach(AppTab.screenGroup) { row($0) }
            }
            Section(L("Bàn phím")) {
                ForEach(AppTab.keyboardGroup) { row($0) }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) { DeviceCard() }
    }

    private func row(_ t: AppTab) -> some View {
        Label(t.title, systemImage: t.icon)
            .badge(badge(t))
            .tag(t)
    }

    private func badge(_ t: AppTab) -> Int {
        switch t {
        case .library: return store.items.count
        case .schedule: return store.schedules.filter(\.enabled).count
        default: return 0
        }
    }
}

/// Connection status at the bottom of the sidebar: which keyboard, or how to connect one.
struct DeviceCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher

    var body: some View {
        let dev = watcher.device
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle()
                    .fill(dev == nil ? Color.orange : Color.green)
                    .frame(width: 8, height: 8)
                    .shadow(color: dev == nil ? .orange : .green, radius: 3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(dev?.name ?? L("Chưa kết nối")).font(.callout.weight(.semibold)).lineLimit(1)
                    Text(dev.map { L("Màn \($0.size.w)×\($0.size.h) · USB") } ?? L("Cắm cáp USB (chế độ dây)"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if watcher.devices.count > 1 {
                Picker("", selection: Binding(get: { watcher.device?.locationID }, set: { watcher.selectedLocation = $0 })) {
                    ForEach(watcher.devices, id: \.locationID) { Text(watcher.displayName($0)).tag(Optional($0.locationID)) }
                }
                .labelsHidden()
                .controlSize(.small)
            }
            if dev == nil {
                Text(L("Bluetooth và 2.4G không điều khiển được màn hình."))
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if model.busy && !model.uploading {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(model.status).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.1)))
        .padding(10)
        .contentShape(Rectangle())
        .onTapGesture { if dev != nil { model.tab = .device } }
        .help(dev == nil ? "" : L("Xem thông tin bàn phím"))
    }
}

// MARK: upload progress (visible on every page; uploads can start from Library, schedule or menu bar)

struct UploadHUD: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "arrow.up.circle.fill").font(.title2).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(L("Đang gửi lên bàn phím")).font(.callout.weight(.semibold))
                    Text("· \(model.status)").font(.callout).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                    Spacer()
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        if let r = model.remainingSeconds() {
                            Text(L("còn ≈ \(formatDuration(r))")).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
                if let p = model.progress { ProgressView(value: p) } else { ProgressView().progressViewStyle(.linear) }
                Label(L("Đừng rút cáp trong lúc gửi"), systemImage: "cable.connector")
                    .font(.caption2).foregroundStyle(.orange)
            }
            Button(L("Huỷ")) { model.cancel() }.keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

// MARK: log window

struct LogView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(model.logLines.enumerated()), id: \.offset) { i, line in
                            Text(line).font(.system(.caption, design: .monospaced)).textSelection(.enabled).id(i)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }
                .onChange(of: model.logLines.count) { n in proxy.scrollTo(n - 1, anchor: .bottom) }
            }
            Divider()
            HStack {
                Toggle(L("Ghi chi tiết gói HID"), isOn: $model.verbose).toggleStyle(.checkbox)
                Spacer()
                Button(L("Sao chép")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.logLines.joined(separator: "\n"), forType: .string)
                }
                Button(L("Xoá")) { model.logLines = [] }
            }
            .controlSize(.small)
            .padding(8)
        }
    }
}

// MARK: demo mode (used for screenshots / UI tests)
// AL80_DEMO_TAB=<0-5>  AL80_DEMO_FILES=<path[:path...]>  AL80_DEMO_SHEET=text  AL80_DEMO_SELECT=<n>

enum DemoMode {
    @MainActor static func apply(model: AppModel, watcher: HIDWatcher) {
        let env = ProcessInfo.processInfo.environment
        if let t = env["AL80_DEMO_TAB"], let i = Int(t), AppTab.allCases.indices.contains(i) { model.tab = AppTab.allCases[i] }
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
