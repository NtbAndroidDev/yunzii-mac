import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: library: everything that has been sent to the keyboard, ready to send again

struct LibraryView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher

    enum Filter: CaseIterable, Identifiable {
        case all, favorite, animation, picture
        var id: Self { self }
        var title: String {
            switch self {
            case .all: return L("Tất cả")
            case .favorite: return L("Yêu thích")
            case .animation: return L("Ảnh động")
            case .picture: return L("Ảnh tĩnh")
            }
        }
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
            case .favorite: return it.favorite
            case .animation: return it.isAnimation
            case .picture: return !it.isAnimation
            }
        }
        .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
        .sorted { ($0.lastUploaded ?? $0.created) > ($1.lastUploaded ?? $1.created) }
    }

    /// The item most recently sent, i.e. probably what the keyboard is showing.
    private var lastSentID: UUID? {
        store.items.filter { $0.lastUploaded != nil }.max { $0.lastUploaded! < $1.lastUploaded! }?.id
    }

    var body: some View {
        Group {
            if store.items.isEmpty {
                EmptyState(icon: "square.grid.2x2", title: L("Thư viện trống"),
                           message: L("Mỗi ảnh, GIF hoặc video bạn gửi lên bàn phím sẽ được lưu ở đây để gửi lại chỉ với một cú bấm.")) {
                    Button(L("Gửi ảnh đầu tiên")) { model.tab = .send }.buttonStyle(.borderedProminent)
                }
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Picker("", selection: $filter) {
                            ForEach(Filter.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                        Spacer()
                        Text(L("\(shown.count) mục")).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    if shown.isEmpty {
                        EmptyState(icon: "magnifyingglass", title: L("Không có mục nào khớp"),
                                   message: L("Thử bộ lọc khác hoặc xoá từ khoá tìm kiếm."))
                    } else {
                        ScrollView {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 14)], spacing: 14) {
                                ForEach(shown) { item in
                                    LibraryCard(item: item, isCurrent: item.id == lastSentID,
                                                onSend: { model.resend(item, device: watcher.device) },
                                                onEdit: { model.openForEditing(item, device: watcher.device); model.tab = .send },
                                                onRename: { newName = item.name; renaming = item },
                                                onDelete: { confirmDelete = item })
                                }
                            }
                            .padding(16)
                        }
                    }
                }
            }
        }
        .searchable(text: $search, placement: .toolbar, prompt: L("Tìm theo tên"))
        .toolbar {
            ToolbarItem {
                Button { NSWorkspace.shared.open(store.root.appendingPathComponent("items")) } label: {
                    Label(L("Mở thư mục"), systemImage: "folder")
                }
                .help(L("Mở thư mục thư viện trong Finder"))
            }
        }
        .alert(L("Đổi tên"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(L("Tên"), text: $newName)
            Button(L("Lưu")) {
                if let r = renaming, !newName.trimmingCharacters(in: .whitespaces).isEmpty {
                    store.update(r.id) { $0.name = newName }
                }
                renaming = nil
            }
            Button(L("Huỷ"), role: .cancel) { renaming = nil }
        }
        .confirmationDialog(L("Xoá \"\(confirmDelete?.name ?? "")\" khỏi thư viện?"),
                            isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button(L("Xoá"), role: .destructive) {
                if let d = confirmDelete { store.delete(d.id) }
                confirmDelete = nil
            }
        } message: { Text(L("Chỉ xoá bản lưu trong app, không ảnh hưởng ảnh đang hiển thị trên bàn phím. Lịch dùng ảnh này sẽ cần chọn lại.")) }
    }
}

struct LibraryCard: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    let item: LibraryItem
    let isCurrent: Bool
    let onSend: () -> Void
    let onEdit: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void
    @State private var hover = false
    @State private var frames: [CGImage] = []

    private var canSend: Bool { !model.busy && watcher.device != nil }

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
                .frame(height: 130)
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.85))
                .clipShape(RoundedRectangle(cornerRadius: 6))

                Button { store.update(item.id) { $0.favorite.toggle() } } label: {
                    Image(systemName: item.favorite ? "star.fill" : "star")
                        .foregroundStyle(item.favorite ? .yellow : .white)
                        .shadow(radius: 2)
                        .padding(6)
                }
                .buttonStyle(.plain)
                .opacity(item.favorite || hover ? 1 : 0)
                .help(item.favorite ? L("Bỏ yêu thích") : L("Yêu thích (dùng cho lịch ngẫu nhiên)"))
            }
            .overlay(alignment: .topLeading) {
                if isCurrent {
                    Text(L("Gửi gần nhất"))
                        .font(.caption2.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.accentColor))
                        .padding(6)
                }
            }
            Text(item.name).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
            Text("\(item.targetTitle)\(item.isAnimation ? L(" · \(item.frameCount) khung") : "")")
                .font(.caption2).foregroundStyle(.secondary)
            Text(item.uploads > 0
                 ? L("Đã gửi \(item.uploads) lần · \(viDate(item.lastUploaded ?? item.created))")
                 : L("Chưa gửi · \(viDate(item.created))"))
                .font(.caption2).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Button(L("Gửi"), action: onSend)
                    .fixedSize()
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(!canSend)
                    .help(watcher.device == nil ? L("Cắm bàn phím để gửi") : L("Gửi lên bàn phím"))
                Button(L("Sửa"), action: onEdit).controlSize(.small).fixedSize()
                Spacer()
                Menu { menuItems } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(hover ? 0.14 : 0.07)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isCurrent ? Color.accentColor.opacity(0.6) : .clear, lineWidth: 1.5))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(count: 2, perform: onEdit)
        .contextMenu {
            Button(L("Gửi lên bàn phím"), action: onSend).disabled(!canSend)
            Button(L("Mở để sửa"), action: onEdit)
            Divider()
            menuItems
        }
        .onAppear { if frames.isEmpty { frames = store.frames(for: item) } }
    }

    @ViewBuilder private var menuItems: some View {
        Button(L("Đổi tên…"), action: onRename)
        Button(item.favorite ? L("Bỏ yêu thích") : L("Yêu thích")) { store.update(item.id) { $0.favorite.toggle() } }
        Button(L("Xuất GIF…")) { export() }
        Button(L("Hiện trong Finder")) { store.reveal(item) }
        Divider()
        Button(L("Xoá…"), role: .destructive, action: onDelete)
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.gif]
        panel.nameFieldStringValue = item.name.replacingOccurrences(of: "/", with: "-") + ".gif"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try store.exportGIF(item, to: url); model.notify(L("Đã xuất \(url.lastPathComponent)")) }
        catch { model.notify(error.localizedDescription, error: true) }
    }
}
