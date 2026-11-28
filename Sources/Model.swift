import AppKit
import SwiftUI

enum UploadKind: String, CaseIterable, Identifiable {
    case picture = "Ảnh tĩnh", animation = "Ảnh động"
    var id: String { rawValue }
}

/// Where the image ends up on the keyboard screen. Replaces the separate kind + target choice in the UI.
enum Destination: CaseIterable, Identifiable {
    case picture, gif, boot, home
    var id: Self { self }

    var title: String {
        switch self {
        case .picture: return L("Trang ảnh")
        case .gif: return L("Trang GIF")
        case .boot: return L("Khởi động")
        case .home: return L("Góc Home")
        }
    }

    var icon: String {
        switch self {
        case .picture: return "photo"
        case .gif: return "play.rectangle.fill"
        case .boot: return "power"
        case .home: return "house.fill"
        }
    }

    func subtitle(screen: (w: Int, h: Int)) -> String {
        switch self {
        case .picture: return L("Ảnh tĩnh \(screen.w)×\(screen.h)")
        case .gif: return L("Ảnh động · tối đa \(AnimationTarget.gif.frameLimit) khung")
        case .boot: return L("Hoạt ảnh khi bật · \(AnimationTarget.boot.frameLimit) khung")
        case .home: return L("Góc nhỏ 96×64 · \(AnimationTarget.home.frameLimit) khung")
        }
    }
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
    @Published var status = L("Kéo thả ảnh / GIF / video vào khung bên trái (thả nhiều file để ghép thành GIF)")
    @Published var logLines: [String] = []
    @Published var verbose = false
    @Published var tab: AppTab = .send
    @Published var showTextGen = false
    @Published var toast: Toast?
    @Published var uploading = false
    @Published var uploadStart: Date?
    /// Seconds per still image when several stills are combined into an animation (Settings).
    @Published var stillDelay = UserDefaults.standard.object(forKey: "stillDelay") as? Double ?? 1.0 {
        didSet { UserDefaults.standard.set(stillDelay, forKey: "stillDelay") }
    }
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

    var destination: Destination {
        get {
            guard kind == .animation else { return .picture }
            switch target { case .gif: return .gif; case .boot: return .boot; case .home: return .home }
        }
        set {
            switch newValue {
            case .picture: kind = .picture
            case .gif: kind = .animation; target = .gif
            case .boot: kind = .animation; target = .boot
            case .home: kind = .animation; target = .home
            }
        }
    }

    /// Closes the image being edited and returns to the start screen.
    func clearMedia() {
        undoStack = []
        selection = []
        media = nil
        preview = []
        keptIndices = []
    }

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
        status = L("Đang đọc file…")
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
                    self.log(L("Đã mở \(m.name): \(m.frames.count) khung"))
                    self.status = m.name
                    self.rerender(device: device)
                case .failure(let e):
                    self.log(L("Lỗi: \(e.localizedDescription)"))
                    self.status = e.localizedDescription
                    self.notify(e.localizedDescription, error: true)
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
                    if var m = self.media, !m.name.hasSuffix(L("(đã sửa)")) { m.name += L(" (đã sửa)"); self.media = m }
                    self.kind = .animation
                    self.fps = self.media?.suggestedFPS ?? self.fps
                    self.log(L("Đã thêm \(f.count) khung"))
                case .failure(let e):
                    self.status = e.localizedDescription
                    self.notify(e.localizedDescription, error: true)
                }
            }
        }
    }

    func openPanel(append: Bool, device: LCDDevice?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .gif, .png, .jpeg, .webP, .movie, .mpeg4Movie, .quickTimeMovie]
        panel.allowsMultipleSelection = true
        panel.message = append ? L("Chọn file để thêm vào cuối / sau khung đang chọn")
                               : L("Chọn 1 file, hoặc nhiều file để ghép thành ảnh động")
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
        if m.frames.isEmpty { m.frames = undoStack.removeLast(); notify(L("Không thể xoá hết khung"), error: true); return }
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

    /// Runs a blocking device job on the device's I/O queue. `toast`: show the result message on success
    /// (errors and uploads always show one). `onSuccess` runs on the main actor.
    func run(_ title: String, on dev: LCDDevice?, toast: Bool = false, isUpload: Bool = false,
             onSuccess: (@MainActor () -> Void)? = nil,
             _ job: @escaping @Sendable (LCDDevice, @escaping @Sendable (Double?, String?) -> Void) throws -> String) {
        guard let dev else { status = L("Chưa thấy bàn phím"); notify(L("Chưa thấy bàn phím. Cắm cáp USB (chế độ dây)."), error: true); return }
        guard !busy else { return }
        busy = true
        uploading = isUpload
        uploadStart = isUpload ? Date() : nil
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
        dev.io.async {
            let result: Result<String, Error> = Result { try job(dev, report) }
            Task { @MainActor in
                self.busy = false
                self.uploading = false
                self.uploadStart = nil
                self.progress = nil
                switch result {
                case .success(let msg):
                    self.status = msg
                    self.log(msg)
                    if isUpload || toast { self.notify(msg) }
                    onSuccess?()
                case .failure(let e):
                    self.status = L("Lỗi: \(e.localizedDescription)")
                    self.log(self.status)
                    self.notify(e.localizedDescription, error: true)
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
        guard !preview.isEmpty else { status = L("Chưa có ảnh"); return }
        let images = preview.map(\.image)
        let name = media?.name ?? L("Không tên")
        let kindStr = kind == .picture ? "picture" : "animation"
        let targetRaw = target.rawValue
        let fps = self.fps
        sendFrames(preview.map(\.rgb565), kind: kind, target: target, fps: fps, device: device) {
            _ = Store.shared.addItem(frames: kindStr == "picture" ? [images[0]] : images, name: name,
                                     kind: kindStr, target: targetRaw, fps: fps, uploaded: true)
        }
    }

    /// Re-sends a library item exactly as it was stored.
    func resend(_ item: LibraryItem, device: LCDDevice?) {
        let imgs = Store.shared.frames(for: item)
        guard !imgs.isEmpty else { notify(L("Không đọc được ảnh trong thư viện"), error: true); return }
        let opts = RenderOptions(width: item.width, height: item.height, fit: .stretch, rotation: 0)
        let data = imgs.map { Renderer.render($0, opts).rgb565 }
        let k: UploadKind = item.isAnimation ? .animation : .picture
        let t = AnimationTarget(rawValue: item.target) ?? .gif
        if let d = device {
            let expected = (k == .animation && t == .home) ? (w: 96, h: 64) : d.size
            if expected.w != item.width || expected.h != item.height {
                notify(L("Ảnh \(item.width)×\(item.height) không khớp màn \(expected.w)×\(expected.h)"), error: true); return
            }
        }
        sendFrames(data, kind: k, target: t, fps: item.fps, device: device, replace: true) {
            Store.shared.markUploaded(item.id)
        }
    }

    private func sendFrames(_ frames: [[UInt8]], kind: UploadKind, target: AnimationTarget, fps: Int,
                            device: LCDDevice?, replace: Bool? = nil, onSuccess: @escaping @MainActor () -> Void) {
        let size = frames.isEmpty ? (0, 0) : (kind == .animation && target == .home ? (96, 64) : (device?.size ?? (96, 160)))
        if kind == .picture {
            let replace = replace ?? replacePicture
            run(L("Đang gửi ảnh \(size.0)x\(size.1)"), on: device, isUpload: true, onSuccess: onSuccess) { dev, _ in
                if replace { try dev.clearPicture(times: 1) }
                try dev.uploadPicture(frames[0])
                // No trailing picture-view command: 0x0D is PK_TOGGLE_PIC, which skips to the next stored
                // slot. The upload itself (PK_ADD_PIC) already shows the new picture.
                return L("Đã gửi ảnh lên bàn phím")
            }
        } else {
            if target == .home, let d = device, d.pid != LCD.al80PID {
                notify(L("Góc màn Home chỉ có trên AL80"), error: true); return
            }
            run(L("Đang gửi \(frames.count) khung \(size.0)x\(size.1) @ \(fps) fps"), on: device,
                isUpload: true, onSuccess: onSuccess) { dev, report in
                try dev.uploadAnimation(frames, target: target, fps: fps) { i, n in
                    report(Double(i) / Double(n), L("Khung \(min(i + 1, n))/\(n)"))
                }
                if target == .gif { try dev.switchPage(.gif) }
                return L("Đã gửi ảnh động (\(target.title))")
            }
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
        status = L("Đang sửa \"\(item.name)\"")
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
        status = L("Đã áp dụng profile \"\(p.name)\"")
        rerender(device: device)
    }

    // MARK: UX helpers

    func notify(_ text: String, error: Bool = false) {
        let t = Toast(text: text, isError: error)
        toast = t
        DispatchQueue.main.asyncAfter(deadline: .now() + (error ? 6 : 3)) { [weak self] in
            if self?.toast?.id == t.id { self?.toast = nil }
        }
    }

    /// Upload duration on an AL80: pictures are ack-gated (~2.5 ms per 56-byte packet); animation
    /// banks go back-to-back (~1 ms per packet) with the vendor pacing (30 ms per 1 KB bank,
    /// 3 s every 16 frames).
    func estimatedSeconds(device: LCDDevice?) -> Double {
        guard let first = preview.first else { return 0 }
        let packets = Double(first.rgb565.count) / Double(LCD.chunk)
        if kind == .picture { return packets * 0.0025 + 0.4 }
        let n = Double(preview.count)
        let banks = (Double(first.rgb565.count) / 1024).rounded(.up)
        return n * (packets * 0.001 + banks * 0.03 + 0.08) + (n / 16).rounded(.up) * 3.0
    }

    /// Remaining time during an upload, extrapolated from progress so far.
    func remainingSeconds() -> Double? {
        guard let start = uploadStart, let p = progress, p > 0.02 else { return nil }
        let elapsed = Date().timeIntervalSince(start)
        return elapsed / p * (1 - p)
    }

    /// Pastes an image (or image file) from the clipboard.
    func pasteFromClipboard(device: LCDDevice?) {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            load(urls, device: device)
            return
        }
        guard let img = NSImage(pasteboard: pb),
              let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            notify(L("Clipboard không có ảnh"), error: true)
            return
        }
        undoStack = []
        selection = []
        media = Media(name: L("Ảnh dán"), frames: [Frame(cg, delay: 0.1)])
        kind = .picture
        status = L("Đã dán ảnh từ clipboard")
        rerender(device: device)
    }
}

struct Toast: Equatable {
    let id = UUID()
    let text: String
    let isError: Bool
}

func formatDuration(_ s: Double) -> String {
    let t = Int(s.rounded())
    if t < 60 { return L("\(max(1, t)) giây") }
    return t % 60 == 0 ? L("\(t / 60) phút") : L("\(t / 60) phút \(t % 60) giây")
}

extension LCDDevice.Page {
    var title: String { [.home: L("trang Home"), .picture: L("trang ảnh"), .gif: L("trang GIF")][self]! }
}

extension AppModel {
    func syncTime(device: LCDDevice?) {
        run(L("Đồng bộ giờ"), on: device, toast: true) { d, _ in try d.syncTime(); return L("Đã đồng bộ giờ") }
    }

    func switchPage(_ p: LCDDevice.Page, device: LCDDevice?) {
        run(L("Chuyển \(p.title)"), on: device, toast: true) { d, _ in try d.switchPage(p); return L("Đã chuyển \(p.title)") }
    }
}
