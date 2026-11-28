import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Horizontal filmstrip for editing frames: select (click, ⌘-click, ⇧-click), drag to reorder,
/// delete, trim, duplicate, reverse, halve; drop files here to append them.
struct FrameStrip: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    @State private var anchor: Int?
    @State private var dropHover = false

    var body: some View {
        let frames = model.media?.frames ?? []
        VStack(alignment: .leading, spacing: 6) {
            toolbar(count: frames.count)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 4) {
                        ForEach(Array(frames.enumerated()), id: \.element.id) { i, f in
                            cell(i, f)
                                .id(f.id)
                                .onTapGesture { tap(i, frames) }
                                .onDrag {
                                    model.beginDrag(f.id)
                                    return NSItemProvider(object: f.id.uuidString as NSString)
                                }
                                .onDrop(of: [.text], delegate: ReorderDrop(target: f.id, model: model, device: watcher.device))
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 4)
                }
                .frame(height: 98)
                .background(RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(dropHover ? 0.18 : 0.07)))
                .overlay(RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(dropHover ? Color.accentColor : .clear, lineWidth: 2))
                .onDrop(of: [.fileURL], isTargeted: $dropHover) { providers in
                    model.loadDropped(providers, append: true, device: watcher.device)
                    return true
                }
                .onChange(of: model.media?.frames.count ?? 0) { _ in
                    if let last = model.selection.first, model.selection.count == 1 { proxy.scrollTo(last) }
                }
            }
        }
    }

    private func cell(_ i: Int, _ f: Frame) -> some View {
        let selected = model.selection.contains(f.id)
        let dropped = !model.keptIndices.contains(i)
        return VStack(spacing: 2) {
            Image(decorative: f.thumb, scale: 1)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 56, height: 64)
                .background(Color.black)
                .opacity(dropped ? 0.35 : 1)
                .overlay(RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: selected ? 3 : 1))
            Text("\(i + 1)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(selected ? Color.accentColor : .secondary)
        }
        .help(dropped ? L("Khung \(i + 1) — sẽ bị bỏ khi lấy mẫu (vượt giới hạn khung)") : L("Khung \(i + 1) · \(Int(f.delay * 1000)) ms"))
    }

    private func tap(_ i: Int, _ frames: [Frame]) {
        let mods = NSEvent.modifierFlags
        let id = frames[i].id
        if mods.contains(.shift), let a = anchor, a < frames.count {
            let r = min(a, i)...max(a, i)
            model.selection.formUnion(r.map { frames[$0].id })
        } else if mods.contains(.command) {
            if model.selection.contains(id) { model.selection.remove(id) } else { model.selection.insert(id) }
            anchor = i
        } else {
            model.selection = [id]
            anchor = i
        }
    }

    private func toolbar(count: Int) -> some View {
        let dev = watcher.device
        let hasSel = !model.selection.isEmpty
        return HStack(spacing: 6) {
            Text(L("\(count) khung")).font(.headline)
            if count > model.frameLimit() && model.kind == .animation {
                Text(L("· giới hạn \(model.frameLimit()), khung mờ sẽ bị bỏ")).font(.caption).foregroundStyle(.orange)
            } else if hasSel {
                Text(L("· chọn \(model.selection.count)")).font(.caption).foregroundStyle(.secondary)
            } else {
                Text(L("· bấm để chọn, ⌘/⇧ chọn nhiều, kéo để đổi thứ tự")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Group {
                tool("arrow.uturn.backward", L("Hoàn tác (⌘Z)"), enabled: model.canUndo) { model.undo(device: dev) }
                    .keyboardShortcut("z", modifiers: .command)
                Divider().frame(height: 16)
                tool("chevron.left", L("Dời khung chọn sang trái"), enabled: hasSel) { model.moveSelected(by: -1, device: dev) }
                tool("chevron.right", L("Dời khung chọn sang phải"), enabled: hasSel) { model.moveSelected(by: 1, device: dev) }
                tool("plus.square.on.square", L("Nhân đôi khung chọn"), enabled: hasSel) { model.duplicateSelected(device: dev) }
                tool("trash", L("Xoá khung chọn (⌫)"), enabled: hasSel) { model.deleteSelected(device: dev) }
                    .keyboardShortcut(.delete, modifiers: [])
                Divider().frame(height: 16)
                Menu {
                    Button(L("Chỉ giữ khung đã chọn")) { model.keepSelected(device: dev) }.disabled(!hasSel)
                    Button(L("Cắt bỏ phần trước khung chọn")) { model.trimBefore(device: dev) }.disabled(!hasSel)
                    Button(L("Cắt bỏ phần sau khung chọn")) { model.trimAfter(device: dev) }.disabled(!hasSel)
                    Divider()
                    Button(L("Đảo ngược thứ tự")) { model.reverse(device: dev) }.disabled(count < 2)
                    Button(L("Bỏ bớt một nửa số khung")) { model.halve(device: dev) }.disabled(count < 2)
                    Divider()
                    Button(L("Chọn tất cả")) { model.selectAll() }
                    Button(L("Bỏ chọn")) { model.selection = [] }.disabled(!hasSel)
                } label: { Label(L("Công cụ"), systemImage: "wand.and.stars") }
                .fixedSize()
                .disabled(model.busy)
                Button("") { model.selectAll() }.keyboardShortcut("a", modifiers: .command).hidden().frame(width: 0)
                Button { model.appendWithPanel(device: dev) } label: { Label(L("Thêm file"), systemImage: "plus") }
                    .help(L("Thêm ảnh/GIF vào sau khung đang chọn (hoặc kéo thả file vào dải khung)"))
            }
            .controlSize(.small)
        }
    }

    private func tool(_ icon: String, _ help: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon) }
            .help(help)
            .disabled(!enabled || model.busy)
    }
}

private struct ReorderDrop: DropDelegate {
    let target: UUID
    let model: AppModel
    let device: LCDDevice?

    func dropEntered(info: DropInfo) {
        MainActor.assumeIsolated { model.dragOver(target) }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        MainActor.assumeIsolated { model.endDrag(device: device) }
        return true
    }
}
