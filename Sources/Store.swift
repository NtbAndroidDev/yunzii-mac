import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

struct LibraryItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var created = Date()
    var kind: String              // "picture" | "animation"
    var target: Int               // AnimationTarget raw value (animation only)
    var fps: Int
    var width: Int
    var height: Int
    var frameCount: Int
    var favorite = false
    var uploads = 0
    var lastUploaded: Date?

    var isAnimation: Bool { kind == "animation" }
    /// Frame used as the still thumbnail (middle frame for animations, so scrolling text is visible).
    var posterIndex: Int { isAnimation && frameCount > 2 ? frameCount / 2 : 0 }
    var targetTitle: String {
        isAnimation ? (AnimationTarget(rawValue: target)?.title ?? "Ảnh động") : "Ảnh tĩnh"
    }
}

struct HistoryEntry: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var action: String
    var detail: String
    var itemID: UUID?
    var success: Bool
    var device: String?
}

struct Profile: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var kind: String
    var target: Int
    var fit: String
    var rotation: Int
    var fps: Int
    var replacePicture: Bool
    var stillDelay: Double
}

struct KeymapBackup: Codable {
    var date = Date()
    var device: String
    var layers: [[String: UInt16]]     // "row,col" -> keycode, one dictionary per layer
}

/// Persistent storage in ~/Library/Application Support/AL80Screen.
@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published private(set) var items: [LibraryItem] = []
    @Published private(set) var history: [HistoryEntry] = []
    @Published private(set) var profiles: [Profile] = []
    @Published private(set) var schedules: [ScheduleRule] = []

    let root: URL
    private var cache: [UUID: [CGImage]] = [:]
    private var cacheOrder: [UUID] = []

    private init() {
        // AL80_DATA_DIR lets tests/demo mode use a scratch folder instead of the real library.
        if let dir = ProcessInfo.processInfo.environment["AL80_DATA_DIR"], !dir.isEmpty {
            root = URL(fileURLWithPath: dir, isDirectory: true)
        } else {
            root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("AL80Screen", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: root.appendingPathComponent("items"), withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: root.appendingPathComponent("keymap-backups"), withIntermediateDirectories: true)
        items = read("items.json") ?? []
        history = read("history.json") ?? []
        profiles = read("profiles.json") ?? []
        schedules = read("schedules.json") ?? []
    }

    // MARK: JSON helpers

    private func read<T: Decodable>(_ name: String) -> T? {
        guard let data = try? Data(contentsOf: root.appendingPathComponent(name)) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(T.self, from: data)
    }

    private func write<T: Encodable>(_ value: T, _ name: String) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(value) {
            try? data.write(to: root.appendingPathComponent(name), options: .atomic)
        }
    }

    private func itemDir(_ id: UUID) -> URL { root.appendingPathComponent("items/\(id.uuidString)", isDirectory: true) }

    // MARK: library

    @discardableResult
    func addItem(frames: [CGImage], name: String, kind: String, target: Int, fps: Int, uploaded: Bool) -> LibraryItem? {
        guard let first = frames.first else { return nil }
        var item = LibraryItem(name: name, kind: kind, target: target, fps: fps,
                               width: first.width, height: first.height, frameCount: frames.count)
        if uploaded { item.uploads = 1; item.lastUploaded = Date() }
        let dir = itemDir(item.id)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for (i, f) in frames.enumerated() {
                let url = dir.appendingPathComponent(String(format: "%04d.png", i))
                guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
                else { throw LCDError(message: "Không ghi được file") }
                CGImageDestinationAddImage(dest, f, nil)
                if !CGImageDestinationFinalize(dest) { throw LCDError(message: "Không ghi được file") }
            }
        } catch {
            try? FileManager.default.removeItem(at: dir)
            return nil
        }
        items.insert(item, at: 0)
        remember(item.id, frames)
        write(items, "items.json")
        return item
    }

    func frames(for item: LibraryItem) -> [CGImage] {
        if let c = cache[item.id] { return c }
        let dir = itemDir(item.id)
        let files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "png" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let imgs = files.compactMap { url -> CGImage? in
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(src, 0, nil)
        }
        remember(item.id, imgs)
        return imgs
    }

    private func remember(_ id: UUID, _ imgs: [CGImage]) {
        cache[id] = imgs
        cacheOrder.removeAll { $0 == id }
        cacheOrder.append(id)
        while cacheOrder.count > 60 { cache[cacheOrder.removeFirst()] = nil }
    }

    func update(_ id: UUID, _ change: (inout LibraryItem) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[i])
        write(items, "items.json")
    }

    func markUploaded(_ id: UUID) {
        update(id) { $0.uploads += 1; $0.lastUploaded = Date() }
        if let i = items.firstIndex(where: { $0.id == id }) {
            let it = items.remove(at: i)
            items.insert(it, at: 0)
            write(items, "items.json")
        }
    }

    func delete(_ id: UUID) {
        items.removeAll { $0.id == id }
        if schedules.contains(where: { $0.itemID == id }) {
            for i in schedules.indices where schedules[i].itemID == id { schedules[i].enabled = false }
            write(schedules, "schedules.json")
        }
        cache[id] = nil
        try? FileManager.default.removeItem(at: itemDir(id))
        write(items, "items.json")
    }

    func item(_ id: UUID?) -> LibraryItem? {
        guard let id else { return nil }
        return items.first { $0.id == id }
    }

    func reveal(_ item: LibraryItem) {
        NSWorkspace.shared.activateFileViewerSelecting([itemDir(item.id)])
    }

    func exportGIF(_ item: LibraryItem, to url: URL) throws {
        let imgs = frames(for: item)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, imgs.count, nil) else {
            throw LCDError(message: "Không tạo được GIF")
        }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let delay = 1.0 / Double(max(1, item.fps))
        for img in imgs {
            CGImageDestinationAddImage(dest, img, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
        }
        if !CGImageDestinationFinalize(dest) { throw LCDError(message: "Không ghi được GIF") }
    }

    // MARK: history

    func log(_ action: String, _ detail: String, item: UUID? = nil, success: Bool, device: String?) {
        history.insert(HistoryEntry(action: action, detail: detail, itemID: item, success: success, device: device), at: 0)
        if history.count > 2000 { history.removeLast(history.count - 2000) }
        write(history, "history.json")
    }

    func clearHistory() {
        history = []
        write(history, "history.json")
    }

    // MARK: profiles

    func saveProfile(_ p: Profile) {
        if let i = profiles.firstIndex(where: { $0.name == p.name }) {
            var q = p; q.id = profiles[i].id; profiles[i] = q
        } else {
            profiles.append(p)
        }
        write(profiles, "profiles.json")
    }

    func deleteProfile(_ id: UUID) {
        profiles.removeAll { $0.id == id }
        write(profiles, "profiles.json")
    }

    // MARK: schedules

    func addSchedule(_ r: ScheduleRule) { schedules.append(r); write(schedules, "schedules.json") }

    func updateSchedule(_ id: UUID, _ change: (inout ScheduleRule) -> Void) {
        guard let i = schedules.firstIndex(where: { $0.id == id }) else { return }
        change(&schedules[i])
        write(schedules, "schedules.json")
    }

    func deleteSchedule(_ id: UUID) {
        schedules.removeAll { $0.id == id }
        write(schedules, "schedules.json")
    }

    // MARK: keymap backups

    @discardableResult
    func saveKeymapBackup(_ b: KeymapBackup) -> URL {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let url = root.appendingPathComponent("keymap-backups/keymap_\(f.string(from: b.date)).json")
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? enc.encode(b).write(to: url, options: .atomic)
        return url
    }

    func keymapBackups() -> [URL] {
        let dir = root.appendingPathComponent("keymap-backups")
        return ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    func loadKeymapBackup(_ url: URL) -> KeymapBackup? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(KeymapBackup.self, from: data)
    }
}

/// Dates in Vietnamese, e.g. "28 thg 11, 14:35".
func viDate(_ d: Date, seconds: Bool = false) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "vi_VN")
    f.setLocalizedDateFormatFromTemplate(seconds ? "dMMMyyyy HH:mm:ss" : "dMMM HH:mm")
    return f.string(from: d)
}
