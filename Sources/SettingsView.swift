import AppKit
import SwiftUI

/// App preferences (⌘,): things set once, kept out of the everyday pages.
struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var scheduler: Scheduler
    @AppStorage(Prefs.autoSyncKey) private var autoSync = true
    @AppStorage(Prefs.maxWritesKey) private var maxWrites = 6
    @State private var loginOn = LoginItem.isEnabled
    @State private var loginError: String?
    @Environment(\.openWindow) private var openWindow
    @State private var language = Lang.override ?? ""
    @State private var askRelaunch = false

    var body: some View {
        Form {
            Section(L("Chung")) {
                Picker(L("Ngôn ngữ"), selection: $language) {
                    Text(L("Theo hệ thống")).tag("")
                    Divider()
                    ForEach(Lang.available, id: \.code) { Text($0.name).tag($0.code) }
                }
                .onChange(of: language) { v in
                    Lang.override = v.isEmpty ? nil : v
                    askRelaunch = true
                }
                Toggle(isOn: Binding(get: { loginOn }, set: { on in
                    do { try LoginItem.set(on); loginError = nil } catch { loginError = error.localizedDescription }
                    loginOn = LoginItem.isEnabled
                })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Mở khi đăng nhập macOS"))
                        Text(L("Cần bật để lịch đổi ảnh và tự đồng bộ giờ chạy được. Đóng cửa sổ thì app vẫn chạy ở thanh menu."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
                Toggle(L("Tự đồng bộ giờ mỗi khi cắm bàn phím"), isOn: $autoSync)
            }

            Section {
                LabeledContent(L("Mỗi ảnh tĩnh hiện trong")) {
                    Stepper(value: $model.stillDelay, in: 0.1...10, step: 0.1) {
                        Text(String(format: L("%.1f giây"), model.stillDelay)).monospacedDigit()
                    }
                }
            } header: {
                Text(L("Ghép nhiều ảnh thành ảnh động"))
            } footer: {
                Text(L("Áp dụng khi bạn chọn hoặc thả nhiều ảnh tĩnh cùng lúc.")).font(.caption).foregroundStyle(.secondary)
            }

            Section {
                LabeledContent(L("Tối đa mỗi ngày")) {
                    Stepper(value: $maxWrites, in: 1...48) { Text(L("\(maxWrites) lần ghi")).monospacedDigit() }
                }
                LabeledContent(L("Hôm nay đã ghi"), value: L("\(scheduler.writesToday) lần"))
            } header: {
                Text(L("Lịch đổi ảnh"))
            } footer: {
                Text(L("Màn lưu ảnh vào bộ nhớ flash; giới hạn này tránh ghi quá nhiều nếu đặt lịch dày. Gửi tay không bị tính."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section(L("Nâng cao")) {
                Toggle(L("Ghi chi tiết gói HID vào nhật ký"), isOn: $model.verbose)
                HStack {
                    Button(L("Mở nhật ký thiết bị")) { openWindow(id: "log") }
                    Button(L("Mở thư mục dữ liệu")) { NSWorkspace.shared.open(Store.shared.root) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { loginOn = LoginItem.isEnabled }
        .alert(L("Khởi động lại để đổi ngôn ngữ?"), isPresented: $askRelaunch) {
            Button(L("Khởi động lại")) { Lang.relaunch() }
            Button(L("Để sau"), role: .cancel) {}
        } message: {
            Text(L("Ngôn ngữ mới được áp dụng khi mở lại app. Lịch đổi ảnh vẫn chạy bình thường."))
        }
    }
}
