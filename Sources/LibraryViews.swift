import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: library

struct LibraryView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    let openEditor: () -> Void

    enum Filter: String, CaseIterable, Identifiable {
        case all = "Tất cả", uploaded = "Đã gửi lên", favorite = "Yêu thích", animation = "Ảnh động", picture = "Ảnh tĩnh"
        var id: String { rawValue }
    }

    @State private var filter: Filter = .all
    @State private var search = ""
    @State private var renaming: LibraryItem?
    @State private var newName = ""
    @State private var confirmDelete: LibraryItem?

    private var shown: [LibraryItem] {
        store.items.filter { it in
            switch filter {
            case .all: return true
            case .uploaded: return it.uploads > 0
            case .favorite: return it.favorite
            case .animation: return it.isAnimation
            case .picture: return !it.isAnimation
            }
        }
        .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Picker("", selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 460)
                Spacer()
                TextField("Tìm theo tên", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
                Button { NSWorkspace.shared.open(store.root.appendingPathComponent("items")) } label: {
                    Image(systemName: "folder")
                }
                .help("Mở thư mục thư viện")
            }
            if shown.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "square.grid.2x2").font(.system(size: 36))
                    Text(store.items.isEmpty ? "Thư viện trống" : "Không có mục nào khớp")
                        .font(.headline)
                    Text("Mỗi ảnh/GIF gửi lên bàn phím sẽ tự được lưu ở đây.\nBấm nút khay ở tab Gửi ảnh để lưu mà không gửi.")
                        .font(.caption).multilineTextAlignment(.center)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        ForEach(shown) { item in
                            LibraryCard(item: item,
                                        onSend: { model.resend(item, device: watcher.device) },
                                        onEdit: { model.openForEditing(item, device: watcher.device); openEditor() },
                                        onRename: { newName = item.name; renaming = item },
                                        onDelete: { confirmDelete = item })
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(16)
        .alert("Đổi tên", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Tên", text: $newName)
            Button("Lưu") {
                if let r = renaming, !newName.trimmingCharacters(in: .whitespaces).isEmpty {
                    store.update(r.id) { $0.name = newName }
                }
                renaming = nil
            }
            Button("Huỷ", role: .cancel) { renaming = nil }
        }
        .confirmationDialog("Xoá \"\(confirmDelete?.name ?? "")\" khỏi thư viện?",
                            isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("Xoá", role: .destructive) {
                if let d = confirmDelete { store.delete(d.id) }
                confirmDelete = nil
            }
        } message: { Text("Chỉ xoá bản lưu trong app, không ảnh hưởng ảnh đang hiển thị trên bàn phím.") }
    }
}

struct LibraryCard: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    let item: LibraryItem
    let onSend: () -> Void
    let onEdit: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void
    @State private var hover = false
    @State private var frames: [CGImage] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if frames.isEmpty {
                        Color.black
                    } else if hover && frames.count > 1 {
                        PreviewPlayer(frames: frames, fps: item.fps)
                    } else {
                        Image(decorative: frames[min(item.posterIndex, frames.count - 1)], scale: 1).resizable().interpolation(.none)
                    }
                }
                .aspectRatio(CGFloat(item.width) / CGFloat(item.height), contentMode: .fit)
                .frame(height: 120)
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.85))
                .clipShape(RoundedRectangle(cornerRadius: 6))

                Button { store.update(item.id) { $0.favorite.toggle() } } label: {
                    Image(systemName: item.favorite ? "star.fill" : "star")
                        .foregroundStyle(item.favorite ? .yellow : .white)
                        .padding(5)
                }
                .buttonStyle(.plain)
                .help(item.favorite ? "Bỏ yêu thích" : "Yêu thích")
            }
            Text(item.name).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
            Text("\(item.targetTitle)\(item.isAnimation ? " · \(item.frameCount) khung · \(item.fps) fps" : "")")
                .font(.caption2).foregroundStyle(.secondary)
            Text(item.uploads > 0
                 ? "Gửi \(item.uploads) lần · \(viDate(item.lastUploaded ?? item.created))"
                 : "Chưa gửi · \(viDate(item.created))")
                .font(.caption2).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Button("Gửi lại", action: onSend)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(model.busy || watcher.device == nil)
                Button("Sửa", action: onEdit).controlSize(.small)
                Spacer()
                Menu {
                    Button("Đổi tên…", action: onRename)
                    Button(item.favorite ? "Bỏ yêu thích" : "Yêu thích") { store.update(item.id) { $0.favorite.toggle() } }
                    Button("Xuất GIF…") { export() }
                    Button("Hiện trong Finder") { store.reveal(item) }
                    Divider()
                    Button("Xoá…", role: .destructive, action: onDelete)
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(hover ? 0.14 : 0.07)))
        .onHover { hover = $0 }
        .onAppear { if frames.isEmpty { frames = store.frames(for: item) } }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.gif]
        panel.nameFieldStringValue = item.name.replacingOccurrences(of: "/", with: "-") + ".gif"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try store.exportGIF(item, to: url); model.status = "Đã xuất \(url.lastPathComponent)" }
        catch { model.status = error.localizedDescription }
    }
}

// MARK: history

struct HistoryView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    @State private var onlyUploads = false
    @State private var confirmClear = false

    private var shown: [HistoryEntry] {
        onlyUploads ? store.history.filter { $0.action.hasPrefix("Gửi") } : store.history
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Toggle("Chỉ hiện lần gửi ảnh", isOn: $onlyUploads)
                Spacer()
                Text("\(store.history.count) mục").foregroundStyle(.secondary)
                Button("Xoá lịch sử…") { confirmClear = true }.disabled(store.history.isEmpty)
            }
            if shown.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath").font(.system(size: 36))
                    Text("Chưa có lịch sử").font(.headline)
                    Text("Mọi lần gửi ảnh, xoá, đồng bộ giờ, chuyển trang đều được ghi lại ở đây.").font(.caption)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(shown) { e in HistoryRow(entry: e) }
                    .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
        .padding(16)
        .confirmationDialog("Xoá toàn bộ lịch sử?", isPresented: $confirmClear) {
            Button("Xoá", role: .destructive) { store.clearHistory() }
        } message: { Text("Thư viện ảnh vẫn được giữ nguyên.") }
    }
}

struct HistoryRow: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    let entry: HistoryEntry
    @State private var thumb: CGImage?

    var body: some View {
        let item = store.item(entry.itemID)
        HStack(spacing: 10) {
            Image(systemName: entry.success ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .foregroundStyle(entry.success ? .green : .red)
            ZStack {
                RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.8))
                if let thumb { Image(decorative: thumb, scale: 1).resizable().interpolation(.none).aspectRatio(contentMode: .fit) }
                else { Image(systemName: icon).foregroundStyle(.secondary) }
            }
            .frame(width: 30, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(entry.action).font(.callout.weight(.medium))
                    if let item { Text("· \(item.name)").font(.callout).foregroundStyle(.secondary).lineLimit(1) }
                }
                Text(entry.detail).font(.caption).foregroundStyle(entry.success ? Color.secondary : Color.red).lineLimit(1)
            }
            Spacer()
            Text(viDate(entry.date, seconds: true)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            if let item {
                Button("Gửi lại") { model.resend(item, device: watcher.device) }
                    .controlSize(.small)
                    .disabled(model.busy || watcher.device == nil)
            }
        }
        .padding(.vertical, 2)
        .onAppear {
            if thumb == nil, let item {
                let f = store.frames(for: item)
                thumb = f.isEmpty ? nil : f[min(item.posterIndex, f.count - 1)]
            }
        }
    }

    private var icon: String {
        switch entry.action {
        case let a where a.hasPrefix("Đồng bộ"): return "clock"
        case let a where a.hasPrefix("Chuyển"): return "rectangle.stack"
        case let a where a.hasPrefix("Xoá"): return "trash"
        case let a where a.hasPrefix("Đèn"): return "lightbulb"
        case let a where a.hasPrefix("Keymap"): return "keyboard"
        default: return "photo"
        }
    }
}
