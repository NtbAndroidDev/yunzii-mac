import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct AL80ScreenApp: App {
    @StateObject private var watcher = HIDWatcher()
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("AL80 Screen") {
            ContentView()
                .environmentObject(watcher)
                .environmentObject(model)
                .environmentObject(Store.shared)
                .frame(minWidth: 860, minHeight: 740)
        }
        .windowResizability(.contentMinSize)
    }
}

enum UploadKind: String, CaseIterable, Identifiable {
    case picture = "Ảnh tĩnh", animation = "Ảnh động"
    var id: String { rawValue }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var media: Media?
    @Published var kind: UploadKind = .picture
    @Published var target: AnimationTarget = .gif
    @Published var fit: Fit = .fit
    @Published var rotation = 0
    @Published var fps = 10
    @Published var replacePicture = true
    @Published var preview: [RenderedFrame] = []
    @Published var keptIndices: Set<Int> = []
    @Published var selection: Set<UUID> = []
    @Published var busy = false
    @Published var progress: Double?
    @Published var status = "Kéo thả ảnh / GIF / video vào khung bên trái (thả nhiều file để ghép thành GIF)"
    @Published var logLines: [String] = []
    @Published var verbose = false
    @Published var stillDelay = 1.0           // seconds per still image when combining files
    @Published private(set) var canUndo = false

    private var undoStack: [[Frame]] = [] { didSet { canUndo = !undoStack.isEmpty } }
    private var cancelFlag: CancelFlag?
    private var renderToken = 0
    private var dragging: UUID?

    func targetSize(for dev: LCDDevice?) -> (w: Int, h: Int) {
        if kind == .animation && target == .home { return (96, 64) }
        return dev?.size ?? LCD.screens[LCD.al80PID]!
    }

    func frameLimit() -> Int { kind == .picture ? 1 : target.frameLimit }

    // MARK: loading

    func loadDropped(_ providers: [NSItemProvider], append: Bool, device: LCDDevice?) {
        let group = DispatchGroup()
        var urls = [URL?](repeating: nil, count: providers.count)
        for (i, p) in providers.enumerated() {
            group.enter()
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                DispatchQueue.main.async { urls[i] = url; group.leave() }
            }
        }
        group.notify(queue: .main) {
            let list = urls.compactMap { $0 }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            guard !list.isEmpty else { return }
            if append { self.append(list, device: device) } else { self.load(list, device: device) }
        }
    }

    func load(_ urls: [URL], device: LCDDevice?) {
        status = "Đang đọc file…"
        let delay = stillDelay
        Task.detached(priority: .userInitiated) {
            let result = Result { try MediaLoader.load(urls, stillDelay: delay) }
            await MainActor.run {
                switch result {
                case .success(let m):
                    self.undoStack = []
                    self.selection = []
                    self.media = m
                    self.kind = m.isAnimated ? .animation : .picture
                    self.fps = m.suggestedFPS
                    self.log("Đã mở \(m.name): \(m.frames.count) khung")
                    self.status = m.name
                    self.rerender(device: device)
                case .failure(let e):
                    self.log("Lỗi: \(e.localizedDescription)")
                    self.status = e.localizedDescription
                }
            }
        }
    }

    func append(_ urls: [URL], device: LCDDevice?) {
        guard media != nil else { load(urls, device: device); return }
        let delay = stillDelay
        Task.detached(priority: .userInitiated) {
            let result = Result { try MediaLoader.load(urls, stillDelay: delay) }
            await MainActor.run {
                switch result {
                case .success(let add):
                    var f = add.frames
                    if f.count == 1 { f[0].delay = delay }
                    self.edit(device: device) { frames in
                        let at = self.lastSelectedIndex(in: frames).map { $0 + 1 } ?? frames.count
                        frames.insert(contentsOf: f, at: at)
                    }
                    self.selection = Set(f.map(\.id))
                    if var m = self.media, !m.name.hasSuffix("(đã sửa)") { m.name += " (đã sửa)"; self.media = m }
                    self.kind = .animation
                    self.fps = self.media?.suggestedFPS ?? self.fps
                    self.log("Đã thêm \(f.count) khung")
                case .failure(let e):
                    self.status = e.localizedDescription
                }
            }
        }
    }

    func openPanel(append: Bool, device: LCDDevice?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .gif, .png, .jpeg, .webP, .movie, .mpeg4Movie, .quickTimeMovie]
        panel.allowsMultipleSelection = true
        panel.message = append ? "Chọn file để thêm vào cuối / sau khung đang chọn"
                               : "Chọn 1 file, hoặc nhiều file để ghép thành ảnh động"
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        let urls = panel.urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        if append { self.append(urls, device: device) } else { load(urls, device: device) }
    }

    func appendWithPanel(device: LCDDevice?) { openPanel(append: true, device: device) }

    func useGenerated(frames: [CGImage], fps: Int, home: Bool, landscape: Bool, name: String, device: LCDDevice?) {
        undoStack = []
        selection = []
        media = Media(name: name, frames: frames.map { Frame($0, delay: 1 / Double(max(1, fps))) })
        kind = frames.count > 1 || home ? .animation : .picture
        if home { target = .home } else if target == .home { target = .gif }
        self.fps = fps
        fit = .fit
        rotation = landscape ? 1 : 0
        status = name
        rerender(device: device)
    }

    // MARK: rendering

    func rerender(device: LCDDevice?) {
        guard let m = media else { preview = []; keptIndices = []; return }
        let size = targetSize(for: device)
        let opts = RenderOptions(width: size.w, height: size.h, fit: fit, rotation: rotation)
        let idx = Renderer.sampleIndices(count: m.frames.count, limit: frameLimit())
        keptIndices = Set(idx)
        renderToken += 1
        let token = renderToken
        let frames = idx.map { m.frames[$0].image }
        Task.detached(priority: .userInitiated) {
            let out = frames.map { Renderer.render($0, opts) }
            await MainActor.run {
                guard token == self.renderToken else { return }
                self.preview = out
            }
        }
    }

    // MARK: frame editing

    private func edit(device: LCDDevice?, _ change: (inout [Frame]) -> Void) {
        guard var m = media else { return }
        undoStack.append(m.frames)
        if undoStack.count > 50 { undoStack.removeFirst() }
        change(&m.frames)
        if m.frames.isEmpty { m.frames = undoStack.removeLast(); status = "Không thể xoá hết khung"; return }
        media = m
        selection = selection.intersection(m.frames.map(\.id))
        rerender(device: device)
    }

    private func selectedIndices(in frames: [Frame]) -> [Int] {
        frames.indices.filter { selection.contains(frames[$0].id) }
    }
    private func lastSelectedIndex(in frames: [Frame]) -> Int? { selectedIndices(in: frames).last }

    func undo(device: LCDDevice?) {
        guard var m = media, let prev = undoStack.popLast() else { return }
        m.frames = prev
        media = m
        rerender(device: device)
    }

    func selectAll() { selection = Set(media?.frames.map(\.id) ?? []) }

    func deleteSelected(device: LCDDevice?) {
        edit(device: device) { f in f.removeAll { selection.contains($0.id) } }
    }

    func keepSelected(device: LCDDevice?) {
        edit(device: device) { f in f.removeAll { !selection.contains($0.id) } }
    }

    func trimBefore(device: LCDDevice?) {
        edit(device: device) { f in
            if let first = selectedIndices(in: f).first { f.removeFirst(first) }
        }
    }

    func trimAfter(device: LCDDevice?) {
        edit(device: device) { f in
            if let last = selectedIndices(in: f).last { f.removeLast(f.count - last - 1) }
        }
    }

    func moveSelected(by delta: Int, device: LCDDevice?) {
        edit(device: device) { f in
            let idx = selectedIndices(in: f)
            guard let first = idx.first, let last = idx.last else { return }
            if delta < 0 && first == 0 { return }
            if delta > 0 && last == f.count - 1 { return }
            let order = delta < 0 ? idx : idx.reversed()
            for i in order { f.swapAt(i, i + delta) }
        }
    }

    func duplicateSelected(device: LCDDevice?) {
        edit(device: device) { f in
            for i in selectedIndices(in: f).reversed() {
                f.insert(Frame(f[i].image, delay: f[i].delay), at: i + 1)
            }
        }
    }

    func reverse(device: LCDDevice?) { edit(device: device) { $0.reverse() } }

    func halve(device: LCDDevice?) {
        edit(device: device) { f in
            f = f.enumerated().filter { $0.offset % 2 == 0 }.map { var x = $0.element; x.delay *= 2; return x }
        }
        fps = max(1, fps / 2)
    }

    // Drag-to-reorder inside the filmstrip.
    func beginDrag(_ id: UUID) {
        dragging = id
        if let m = media { undoStack.append(m.frames) }
    }

    func dragOver(_ target: UUID) {
        guard let d = dragging, d != target, var m = media,
              let from = m.frames.firstIndex(where: { $0.id == d }),
              let to = m.frames.firstIndex(where: { $0.id == target }) else { return }
        withAnimation(.easeInOut(duration: 0.15)) {
            m.frames.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
            media = m
        }
    }

    func endDrag(device: LCDDevice?) {
        dragging = nil
        rerender(device: device)
    }

    // MARK: device jobs

    func log(_ s: String) {
        let t = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        logLines.append("[\(t)] \(s)")
        if logLines.count > 500 { logLines.removeFirst(logLines.count - 500) }
    }

    func cancel() { cancelFlag?.cancel() }

    /// Runs a blocking device job on the device's I/O queue; every job is recorded in the history.
    /// `onSuccess` runs on the main actor and may return a library item id to attach to the history entry.
    func run(_ title: String, on dev: LCDDevice?, history action: String? = nil,
             onSuccess: (@MainActor () -> UUID?)? = nil,
             _ job: @escaping @Sendable (LCDDevice, @escaping @Sendable (Double?, String?) -> Void) throws -> String) {
        guard let dev else { status = "Chưa thấy bàn phím"; return }
        guard !busy else { return }
        busy = true
        progress = nil
        status = title + "…"
        log(title)
        let flag = CancelFlag()
        cancelFlag = flag
        dev.cancel = flag
        dev.verbose = verbose
        dev.log = { [weak self] line in Task { @MainActor in self?.log(line) } }
        let report: @Sendable (Double?, String?) -> Void = { [weak self] p, s in
            Task { @MainActor in
                if let p { self?.progress = p }
                if let s { self?.status = s }
            }
        }
        let deviceName = dev.name
        dev.io.async {
            let result: Result<String, Error> = Result { try job(dev, report) }
            Task { @MainActor in
                self.busy = false
                self.progress = nil
                switch result {
                case .success(let msg):
                    self.status = msg
                    self.log(msg)
                    let item = onSuccess?()
                    if let action { Store.shared.log(action, msg, item: item, success: true, device: deviceName) }
                case .failure(let e):
                    self.status = "Lỗi: \(e.localizedDescription)"
                    self.log(self.status)
                    if let action { Store.shared.log(action, self.status, success: false, device: deviceName) }
                }
            }
        }
    }

    /// Fire-and-forget VIA work (lighting / keymap) on the device queue, without the busy overlay.
    func via<T>(_ dev: LCDDevice?, _ work: @escaping @Sendable (LCDDevice) throws -> T,
                done: @escaping @MainActor (Result<T, Error>) -> Void) {
        guard let dev else { return }
        dev.io.async {
            let r = Result { try work(dev) }
            Task { @MainActor in done(r) }
        }
    }

    func upload(device: LCDDevice?) {
        guard !preview.isEmpty else { status = "Chưa có ảnh"; return }
        let images = preview.map(\.image)
        let name = media?.name ?? "Không tên"
        let kindStr = kind == .picture ? "picture" : "animation"
        let targetRaw = target.rawValue
        let fps = self.fps
        sendFrames(preview.map(\.rgb565), kind: kind, target: target, fps: fps, device: device) {
            Store.shared.addItem(frames: kindStr == "picture" ? [images[0]] : images, name: name,
                                 kind: kindStr, target: targetRaw, fps: fps, uploaded: true)?.id
        }
    }

    /// Re-sends a library item exactly as it was stored.
    func resend(_ item: LibraryItem, device: LCDDevice?) {
        let imgs = Store.shared.frames(for: item)
        guard !imgs.isEmpty else { status = "Không đọc được ảnh trong thư viện"; return }
        let opts = RenderOptions(width: item.width, height: item.height, fit: .stretch, rotation: 0)
        let data = imgs.map { Renderer.render($0, opts).rgb565 }
        let k: UploadKind = item.isAnimation ? .animation : .picture
        let t = AnimationTarget(rawValue: item.target) ?? .gif
        if let d = device {
            let expected = (k == .animation && t == .home) ? (w: 96, h: 64) : d.size
            if expected.w != item.width || expected.h != item.height {
                status = "Ảnh \(item.width)x\(item.height) không khớp màn \(expected.w)x\(expected.h)"; return
            }
        }
        sendFrames(data, kind: k, target: t, fps: item.fps, device: device, replace: true) {
            Store.shared.markUploaded(item.id)
            return item.id
        }
    }

    private func sendFrames(_ frames: [[UInt8]], kind: UploadKind, target: AnimationTarget, fps: Int,
                            device: LCDDevice?, replace: Bool? = nil, onSuccess: @escaping @MainActor () -> UUID?) {
        let size = frames.isEmpty ? (0, 0) : (kind == .animation && target == .home ? (96, 64) : (device?.size ?? (96, 160)))
        if kind == .picture {
            let replace = replace ?? replacePicture
            run("Đang gửi ảnh \(size.0)x\(size.1)", on: device, history: "Gửi ảnh tĩnh", onSuccess: onSuccess) { dev, _ in
                if replace { try dev.clearPicture(times: 1) }
                try dev.uploadPicture(frames[0])
                try dev.switchPage(.picture)
                return "Đã gửi ảnh lên bàn phím"
            }
        } else {
            if target == .home, let d = device, d.pid != LCD.al80PID {
                status = "Góc màn Home chỉ có trên AL80"; return
            }
            run("Đang gửi \(frames.count) khung \(size.0)x\(size.1) @ \(fps) fps", on: device,
                history: "Gửi ảnh động (\(target.title))", onSuccess: onSuccess) { dev, report in
                try dev.uploadAnimation(frames, target: target, fps: fps) { i, n in
                    report(Double(i) / Double(n), "Khung \(min(i + 1, n))/\(n)")
                }
                if target == .gif { try dev.switchPage(.gif) }
                return "Đã gửi ảnh động (\(target.title))"
            }
        }
    }

    /// Saves the current preview to the library without sending it.
    func saveToLibrary() {
        guard !preview.isEmpty else { return }
        let imgs = kind == .picture ? [preview[0].image] : preview.map(\.image)
        if let it = Store.shared.addItem(frames: imgs, name: media?.name ?? "Không tên",
                                         kind: kind == .picture ? "picture" : "animation",
                                         target: target.rawValue, fps: fps, uploaded: false) {
            status = "Đã lưu \"\(it.name)\" vào thư viện"
        }
    }

    /// Loads a library item into the editor (frames are already at screen size).
    func openForEditing(_ item: LibraryItem, device: LCDDevice?) {
        let imgs = Store.shared.frames(for: item)
        guard !imgs.isEmpty else { return }
        undoStack = []
        selection = []
        media = Media(name: item.name, frames: imgs.map { Frame($0, delay: 1 / Double(max(1, item.fps))) })
        kind = item.isAnimation ? .animation : .picture
        target = AnimationTarget(rawValue: item.target) ?? .gif
        fps = item.fps
        fit = .stretch
        rotation = 0
        status = "Đang sửa \"\(item.name)\""
        rerender(device: device)
    }

    // MARK: profiles

    func currentProfile(named name: String) -> Profile {
        Profile(name: name, kind: kind == .picture ? "picture" : "animation", target: target.rawValue,
                fit: fit.rawValue, rotation: rotation, fps: fps, replacePicture: replacePicture, stillDelay: stillDelay)
    }

    func apply(_ p: Profile, device: LCDDevice?) {
        kind = p.kind == "picture" ? .picture : .animation
        target = AnimationTarget(rawValue: p.target) ?? .gif
        fit = Fit(rawValue: p.fit) ?? .fit
        rotation = p.rotation
        fps = p.fps
        replacePicture = p.replacePicture
        stillDelay = p.stillDelay
        status = "Đã áp dụng profile \"\(p.name)\""
        rerender(device: device)
    }
}

struct ContentView: View {
    @EnvironmentObject var watcher: HIDWatcher
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var store: Store
    @State private var dropHover = false
    @State private var showLog = false
    @State private var showTextGen = false
    @State private var tab = 0
    @State private var newProfileName = ""
    @State private var askProfileName = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            TabView(selection: $tab) {
                sendTab
                    .tabItem { Label("Gửi ảnh", systemImage: "photo") }.tag(0)
                LibraryView(openEditor: { tab = 0 })
                    .tabItem { Label("Thư viện", systemImage: "square.grid.2x2") }.tag(1)
                HistoryView()
                    .tabItem { Label("Lịch sử", systemImage: "clock.arrow.circlepath") }.tag(2)
                LightingView()
                    .tabItem { Label("Đèn RGB", systemImage: "lightbulb") }.tag(3)
                KeymapView()
                    .tabItem { Label("Keymap", systemImage: "keyboard") }.tag(4)
            }
            .padding(.top, 8)
            Divider()
            footer
        }
        .alert("Lưu profile", isPresented: $askProfileName) {
            TextField("Tên profile", text: $newProfileName)
            Button("Lưu") {
                let n = newProfileName.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { Store.shared.saveProfile(model.currentProfile(named: n)); model.status = "Đã lưu profile \"\(n)\"" }
            }
            Button("Huỷ", role: .cancel) {}
        } message: { Text("Lưu loại, đích gửi, căn chỉnh, xoay, tốc độ hiện tại để dùng lại.") }
        .sheet(isPresented: $showTextGen) {
            TextGeneratorView().environmentObject(model).environmentObject(watcher)
        }
        .onChange(of: model.kind) { _ in model.rerender(device: watcher.device) }
        .onChange(of: model.target) { _ in model.rerender(device: watcher.device) }
        .onChange(of: model.fit) { _ in model.rerender(device: watcher.device) }
        .onChange(of: model.rotation) { _ in model.rerender(device: watcher.device) }
        .onChange(of: watcher.device?.pid) { _ in model.rerender(device: watcher.device) }
    }

    private var sendTab: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 20) {
                dropZone
                controls
            }
            .padding([.horizontal, .top], 16)
            .padding(.bottom, 8)
            if model.media != nil {
                FrameStrip()
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            }
        }
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(watcher.device == nil ? Color.red : Color.green)
                .frame(width: 10, height: 10)
            if let d = watcher.device {
                if watcher.devices.count > 1 {
                    Picker("", selection: Binding(get: { watcher.device?.locationID }, set: { watcher.selectedLocation = $0 })) {
                        ForEach(watcher.devices, id: \.locationID) { Text(watcher.displayName($0)).tag(Optional($0.locationID)) }
                    }
                    .labelsHidden()
                    .fixedSize()
                } else {
                    Text(d.name).font(.headline)
                }
                Text(String(format: "PID 0x%04X · màn %dx%d", d.pid, d.size.w, d.size.h))
                    .foregroundStyle(.secondary)
                if LCD.screens[d.pid] == nil {
                    Text("(model chưa biết kích thước màn)").foregroundStyle(.orange)
                }
            } else {
                Text("Chưa thấy bàn phím — cắm cáp USB (chế độ dây)").foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                Button("Trang Home") { page(.home) }
                Button("Trang ảnh") { page(.picture) }
                Button("Trang GIF") { page(.gif) }
            } label: { Label("Chuyển trang", systemImage: "rectangle.stack") }
                .fixedSize()
            Button { model.run("Đồng bộ giờ", on: watcher.device, history: "Đồng bộ giờ") { d, _ in try d.syncTime(); return "Đã đồng bộ giờ" } }
                label: { Label("Đồng bộ giờ", systemImage: "clock") }
        }
        .disabled(model.busy)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func page(_ p: LCDDevice.Page) {
        model.run("Chuyển trang \(p.rawValue)", on: watcher.device, history: "Chuyển trang \(p.rawValue)") { d, _ in try d.switchPage(p); return "Đã chuyển trang" }
    }

    // MARK: drop zone

    private var dropZone: some View {
        let size = model.targetSize(for: watcher.device)
        let scale = min(280.0 / Double(size.h), 260.0 / Double(size.w), 3.0)
        return VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(dropHover ? Color.accentColor : Color.secondary.opacity(0.4),
                                  style: StrokeStyle(lineWidth: 2, dash: model.preview.isEmpty ? [8, 6] : []))
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.secondary.opacity(dropHover ? 0.12 : 0.05)))
                if model.preview.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "photo.on.rectangle.angled").font(.system(size: 40))
                        Text("Thả ảnh, GIF hoặc video vào đây").font(.headline)
                        Text("Thả nhiều ảnh cùng lúc để ghép thành GIF").font(.caption)
                        Text("PNG · JPG · GIF · WebP · APNG · MP4 · MOV").font(.caption2).foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                } else {
                    PreviewPlayer(frames: model.preview.map(\.image), fps: model.kind == .animation ? model.fps : 1)
                        .frame(width: Double(size.w) * scale, height: Double(size.h) * scale)
                        .background(Color.black)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .shadow(radius: 4)
                }
            }
            .frame(width: 300, height: 310)
            .contentShape(Rectangle())
            .onDrop(of: [.fileURL], isTargeted: $dropHover) { providers in
                model.loadDropped(providers, append: false, device: watcher.device)
                return true
            }
            .onTapGesture { model.openPanel(append: false, device: watcher.device) }

            HStack {
                Button("Chọn file…") { model.openPanel(append: false, device: watcher.device) }
                Button { showTextGen = true } label: { Label("Tạo chữ / sticker", systemImage: "textformat") }
            }
            if let m = model.media {
                Text("\(m.name) · \(m.frames.count) khung").font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).frame(width: 300)
            }
        }
    }

    // MARK: controls

    private var controls: some View {
        Form {
            Section {
                HStack {
                    Text("Profile")
                    Spacer()
                    Menu {
                        if store.profiles.isEmpty { Text("Chưa có profile") }
                        ForEach(store.profiles) { p in
                            Button(p.name) { model.apply(p, device: watcher.device) }
                        }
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
                        ForEach(AnimationTarget.allCases) { t in
                            Text("\(t.title) (≤\(t.frameLimit) khung)").tag(t)
                        }
                    }
                    HStack {
                        Text("Tốc độ")
                        Slider(value: Binding(get: { Double(model.fps) }, set: { model.fps = Int($0) }), in: 1...60, step: 1)
                        Text("\(model.fps) fps").monospacedDigit().frame(width: 52, alignment: .trailing)
                    }
                } else {
                    Toggle("Thay ảnh hiện tại (bỏ chọn = thêm vào danh sách ảnh)", isOn: $model.replacePicture)
                    if let m = model.media, m.frames.count > 1 {
                        Text("Ảnh tĩnh chỉ gửi khung đầu tiên.").font(.caption).foregroundStyle(.orange)
                    }
                }
                HStack {
                    Text("Ghép ảnh tĩnh: mỗi ảnh")
                    Stepper(value: $model.stillDelay, in: 0.1...10, step: 0.1) {
                        Text(String(format: "%.1f giây", model.stillDelay)).monospacedDigit()
                    }
                }
                .help("Thời gian mỗi ảnh khi ghép nhiều ảnh tĩnh thành GIF (áp dụng cho lần thả file tiếp theo)")
            }

            Section("Khung hình") {
                Picker("Căn chỉnh", selection: $model.fit) {
                    ForEach(Fit.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Xoay", selection: $model.rotation) {
                    Text("0°").tag(0); Text("90°").tag(1); Text("180°").tag(2); Text("270°").tag(3)
                }
                .pickerStyle(.segmented)
            }

            Section {
                HStack {
                    Button {
                        model.upload(device: watcher.device)
                    } label: {
                        Label("Gửi lên bàn phím", systemImage: "arrow.up.circle.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(model.busy || model.preview.isEmpty || watcher.device == nil)

                    if model.busy {
                        Button("Huỷ") { model.cancel() }.controlSize(.large)
                    } else {
                        Button { model.saveToLibrary() } label: { Image(systemName: "tray.and.arrow.down") }
                            .controlSize(.large)
                            .help("Lưu vào thư viện (không gửi)")
                            .disabled(model.preview.isEmpty)
                    }
                }
                if let p = model.progress {
                    ProgressView(value: p)
                } else if model.busy {
                    ProgressView().progressViewStyle(.linear)
                }
                HStack {
                    Button("Xoá ảnh tĩnh") {
                        model.run("Xoá ảnh", on: watcher.device, history: "Xoá ảnh tĩnh") { d, _ in try d.clearPicture(times: 16); return "Đã xoá ảnh" }
                    }
                    Button("Xoá GIF") {
                        model.run("Xoá GIF", on: watcher.device, history: "Xoá GIF") { d, _ in try d.clearAnimation(); return "Đã xoá GIF" }
                    }
                    Spacer()
                    Text("Màn lưu vào flash: đừng gửi liên tục.").font(.caption).foregroundStyle(.secondary)
                }
                .disabled(model.busy || watcher.device == nil)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 420)
    }

    // MARK: footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(model.status).lineLimit(1).truncationMode(.tail)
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
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }
}

struct PreviewPlayer: View {
    let frames: [CGImage]
    let fps: Int

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / Double(max(1, fps)))) { ctx in
            let i = frames.count <= 1 ? 0
                : Int(ctx.date.timeIntervalSinceReferenceDate * Double(fps)) % frames.count
            Image(decorative: frames[min(i, frames.count - 1)], scale: 1)
                .resizable()
                .interpolation(.none)
        }
    }
}
