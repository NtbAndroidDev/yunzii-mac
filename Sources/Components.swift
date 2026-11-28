import AppKit
import SwiftUI

/// Plays frames in a loop at `fps`; nearest-neighbour scaling so pixels stay crisp.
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

// MARK: navigation

enum AppTab: String, CaseIterable, Identifiable {
    case send, library, schedule, lighting, keymap, macros, device
    var id: String { rawValue }

    var title: String {
        switch self {
        case .send: return L("Gửi ảnh")
        case .library: return L("Thư viện")
        case .schedule: return L("Lịch đổi ảnh")
        case .lighting: return L("Đèn RGB")
        case .keymap: return L("Keymap")
        case .macros: return L("Macro")
        case .device: return L("Thiết bị")
        }
    }

    var icon: String {
        switch self {
        case .send: return "photo.on.rectangle.angled"
        case .library: return "square.grid.2x2"
        case .schedule: return "calendar.badge.clock"
        case .lighting: return "lightbulb"
        case .keymap: return "keyboard"
        case .macros: return "command.square"
        case .device: return "info.circle"
        }
    }

    static let screenGroup: [AppTab] = [.send, .library, .schedule]
    static let keyboardGroup: [AppTab] = [.lighting, .keymap, .macros, .device]
}

/// Opens the Settings window (SettingsLink needs macOS 14).
func openSettings() {
    NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    NSApp.activate(ignoringOtherApps: true)
}


/// Centered placeholder for pages that need a connected keyboard, are empty, or are loading.
struct EmptyState<Actions: View>: View {
    let icon: String
    let title: String
    let message: String
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 40, weight: .light)).foregroundStyle(.secondary)
            Text(title).font(.title3.weight(.semibold))
            Text(message).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            actions().padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension EmptyState where Actions == EmptyView {
    init(icon: String, title: String, message: String) {
        self.init(icon: icon, title: title, message: message) { EmptyView() }
    }
}

/// The common "plug the keyboard in" placeholder.
struct ConnectPrompt: View {
    let what: String
    var body: some View {
        EmptyState(icon: "cable.connector", title: L("Chưa kết nối bàn phím"),
                   message: L("Cắm bàn phím bằng cáp USB (chế độ dây) để \(what). Bluetooth và 2.4G không dùng được."))
    }
}
