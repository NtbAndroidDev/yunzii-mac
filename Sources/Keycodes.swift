import Foundation

/// QMK keycodes as used by VIA protocol v12 (QMK >= 0.19 numbering).
enum Keycodes {
    struct Entry: Identifiable, Hashable {
        let code: UInt16
        let label: String       // short, shown on key caps
        let title: String       // longer description
        var id: UInt16 { code }
    }

    struct Category: Identifiable {
        let name: String
        let entries: [Entry]
        var id: String { name }
    }

    /// Codes that must never be written from the UI (bootloader / EEPROM reset / reboot).
    static func isBlocked(_ code: UInt16) -> Bool { (0x7C00...0x7C7F).contains(code) }

    private static let basic: [UInt16: (String, String)] = {
        var m: [UInt16: (String, String)] = [:]
        m[0x00] = ("", "Không làm gì (KC_NO)")
        m[0x01] = ("▽", "Trong suốt — dùng phím của layer dưới (KC_TRNS)")
        for (i, c) in "ABCDEFGHIJKLMNOPQRSTUVWXYZ".enumerated() { m[0x04 + UInt16(i)] = (String(c), "Phím \(c)") }
        for (i, c) in "1234567890".enumerated() { m[0x1E + UInt16(i)] = (String(c), "Phím \(c)") }
        let misc: [(UInt16, String, String)] = [
            (0x28, "Enter", "Enter"), (0x29, "Esc", "Escape"), (0x2A, "⌫", "Backspace"), (0x2B, "Tab", "Tab"),
            (0x2C, "Space", "Phím cách"), (0x2D, "-", "Gạch ngang"), (0x2E, "=", "Bằng"), (0x2F, "[", "Ngoặc vuông mở"),
            (0x30, "]", "Ngoặc vuông đóng"), (0x31, "\\", "Gạch chéo ngược"), (0x32, "#", "Non-US #"), (0x33, ";", "Chấm phẩy"),
            (0x34, "'", "Nháy đơn"), (0x35, "`", "Grave / ~"), (0x36, ",", "Phẩy"), (0x37, ".", "Chấm"), (0x38, "/", "Gạch chéo"),
            (0x39, "Caps", "Caps Lock"), (0x46, "PrtSc", "Print Screen"), (0x47, "ScrLk", "Scroll Lock"), (0x48, "Pause", "Pause"),
            (0x49, "Ins", "Insert"), (0x4A, "Home", "Home"), (0x4B, "PgUp", "Page Up"), (0x4C, "Del", "Delete"), (0x4D, "End", "End"),
            (0x4E, "PgDn", "Page Down"), (0x4F, "→", "Mũi tên phải"), (0x50, "←", "Mũi tên trái"), (0x51, "↓", "Mũi tên xuống"),
            (0x52, "↑", "Mũi tên lên"), (0x53, "NumLk", "Num Lock"), (0x54, "N/", "Numpad /"), (0x55, "N*", "Numpad *"),
            (0x56, "N-", "Numpad -"), (0x57, "N+", "Numpad +"), (0x58, "NEnt", "Numpad Enter"), (0x62, "N0", "Numpad 0"),
            (0x63, "N.", "Numpad ."), (0x64, "ISO\\", "Non-US \\"), (0x65, "Menu", "Application / Menu"), (0x67, "N=", "Numpad ="),
        ]
        for (c, l, t) in misc { m[c] = (l, t) }
        for i in 0..<9 { m[0x59 + UInt16(i)] = ("N\(i + 1)", "Numpad \(i + 1)") }
        for i in 0..<12 { m[0x3A + UInt16(i)] = ("F\(i + 1)", "F\(i + 1)") }
        for i in 0..<12 { m[0x68 + UInt16(i)] = ("F\(i + 13)", "F\(i + 13)") }
        let media: [(UInt16, String, String)] = [
            (0xA5, "Power", "Tắt máy"), (0xA6, "Sleep", "Ngủ"), (0xA7, "Wake", "Đánh thức"),
            (0xA8, "Mute", "Tắt tiếng"), (0xA9, "Vol+", "Tăng âm lượng"), (0xAA, "Vol-", "Giảm âm lượng"),
            (0xAB, "⏭", "Bài tiếp"), (0xAC, "⏮", "Bài trước"), (0xAD, "⏹", "Dừng phát"), (0xAE, "⏯", "Phát / tạm dừng"),
            (0xAF, "MSel", "Media Select"), (0xB0, "⏏", "Eject"), (0xB1, "Mail", "Mail"), (0xB2, "Calc", "Máy tính"),
            (0xB3, "MyPC", "My Computer"), (0xB4, "WSrch", "Web Search"), (0xB5, "WHome", "Web Home"),
            (0xB6, "WBack", "Web Back"), (0xB7, "WFwd", "Web Forward"), (0xB8, "WStop", "Web Stop"),
            (0xB9, "WRef", "Web Refresh"), (0xBA, "WFav", "Web Favorites"), (0xBB, "⏩", "Tua tới"), (0xBC, "⏪", "Tua lùi"),
            (0xBD, "Bri+", "Tăng độ sáng màn"), (0xBE, "Bri-", "Giảm độ sáng màn"), (0xBF, "CPnl", "Control Panel"),
            (0xC0, "Asst", "Trợ lý (Siri)"), (0xC1, "MCtl", "Mission Control"), (0xC2, "LPad", "Launchpad"),
        ]
        for (c, l, t) in media { m[c] = (l, t) }
        let mouse: [(UInt16, String, String)] = [
            (0xCD, "M↑", "Chuột lên"), (0xCE, "M↓", "Chuột xuống"), (0xCF, "M←", "Chuột trái"), (0xD0, "M→", "Chuột phải"),
            (0xD1, "Btn1", "Click trái"), (0xD2, "Btn2", "Click phải"), (0xD3, "Btn3", "Click giữa"), (0xD4, "Btn4", "Nút 4"),
            (0xD5, "Btn5", "Nút 5"), (0xD9, "W↑", "Cuộn lên"), (0xDA, "W↓", "Cuộn xuống"), (0xDB, "W←", "Cuộn trái"),
            (0xDC, "W→", "Cuộn phải"), (0xDD, "Acl0", "Tốc độ chuột 0"), (0xDE, "Acl1", "Tốc độ chuột 1"), (0xDF, "Acl2", "Tốc độ chuột 2"),
        ]
        for (c, l, t) in mouse { m[c] = (l, t) }
        let mods: [(UInt16, String, String)] = [
            (0xE0, "LCtrl", "Control trái"), (0xE1, "LShift", "Shift trái"), (0xE2, "LAlt", "Option/Alt trái"), (0xE3, "LCmd", "Command/Win trái"),
            (0xE4, "RCtrl", "Control phải"), (0xE5, "RShift", "Shift phải"), (0xE6, "RAlt", "Option/Alt phải"), (0xE7, "RCmd", "Command/Win phải"),
        ]
        for (c, l, t) in mods { m[c] = (l, t) }
        return m
    }()

    static let rgb: [(UInt16, String, String)] = [
        (0x7820, "RGB", "Bật/tắt đèn"), (0x7821, "Mode+", "Hiệu ứng kế tiếp"), (0x7822, "Mode-", "Hiệu ứng trước"),
        (0x7823, "Hue+", "Tăng màu"), (0x7824, "Hue-", "Giảm màu"), (0x7825, "Sat+", "Tăng độ đậm"), (0x7826, "Sat-", "Giảm độ đậm"),
        (0x7827, "Bri+", "Tăng độ sáng đèn"), (0x7828, "Bri-", "Giảm độ sáng đèn"), (0x7829, "Spd+", "Tăng tốc hiệu ứng"),
        (0x782A, "Spd-", "Giảm tốc hiệu ứng"),
    ]

    /// Keyboard-specific keycodes (QK_KB_0 + n) from the AL80 VIA definition.
    static let custom: [(String, String)] = [
        ("USB", "Chế độ USB"), ("BT1", "Bluetooth 1"), ("BT2", "Bluetooth 2"), ("BT3", "Bluetooth 3"), ("2.4G", "Ghép 2.4G"),
        ("C05", "Custom 5"), ("RST", "Reset bàn phím"), ("LCK", "Khoá phím Win"), ("SWW", "Chế độ Windows"), ("SWM", "Chế độ Mac"),
        ("BLT", "Bật/tắt đèn nền"), ("C11", "Custom 11"), ("C12", "Custom 12"), ("C13", "Custom 13"), ("C14", "Custom 14"),
        ("C15", "Custom 15"), ("C16", "Custom 16"), ("B+", "Tăng sáng LED"), ("B-", "Giảm sáng LED"), ("C19", "Custom 19"),
        ("C20", "Custom 20"), ("C21", "Custom 21"), ("HOM", "Màn LCD: trang Home"), ("IMG", "Màn LCD: trang ảnh"),
        ("GIF", "Màn LCD: trang GIF"),
    ]

    private static func modNames(_ m: UInt16) -> String {
        var s: [String] = []
        let right = m & 0x10 != 0
        if m & 0x01 != 0 { s.append("Ctrl") }
        if m & 0x02 != 0 { s.append("Shift") }
        if m & 0x04 != 0 { s.append("Alt") }
        if m & 0x08 != 0 { s.append("Cmd") }
        return (right ? "R" : "") + s.joined(separator: "+")
    }

    static func label(_ code: UInt16) -> String { describe(code).label }
    static func title(_ code: UInt16) -> String { describe(code).title }

    static func describe(_ code: UInt16) -> (label: String, title: String) {
        if let b = basic[code] { return b }
        switch code {
        case 0x0100...0x1FFF:
            let k = basic[code & 0xFF]?.0 ?? String(format: "%02X", code & 0xFF)
            return ("\(modNames((code >> 8) & 0x1F))+\(k)", "Tổ hợp \(modNames((code >> 8) & 0x1F)) + \(k)")
        case 0x2000...0x3FFF:
            let k = basic[code & 0xFF]?.0 ?? "?"
            return ("\(k)/\(modNames((code >> 8) & 0x1F))", "Nhấn = \(k), giữ = \(modNames((code >> 8) & 0x1F)) (Mod-Tap)")
        case 0x4000...0x4FFF:
            let k = basic[code & 0xFF]?.0 ?? "?"
            let l = (code >> 8) & 0x0F
            return ("\(k)/L\(l)", "Nhấn = \(k), giữ = layer \(l) (LT)")
        case 0x5200...0x521F: return ("TO\(code & 0x1F)", "Chuyển hẳn sang layer \(code & 0x1F)")
        case 0x5220...0x523F: return ("MO\(code & 0x1F)", "Giữ để dùng layer \(code & 0x1F)")
        case 0x5240...0x525F: return ("DF\(code & 0x1F)", "Đặt layer mặc định \(code & 0x1F)")
        case 0x5260...0x527F: return ("TG\(code & 0x1F)", "Bật/tắt layer \(code & 0x1F)")
        case 0x5280...0x529F: return ("OSL\(code & 0x1F)", "Layer \(code & 0x1F) cho 1 lần bấm")
        case 0x52C0...0x52DF: return ("TT\(code & 0x1F)", "Giữ = layer \(code & 0x1F), bấm nhiều = bật/tắt")
        case 0x7700...0x777F: return ("M\(code & 0x7F)", "Macro \(code & 0x7F)")
        case 0x7C00: return ("Boot", "Vào bootloader (nguy hiểm)")
        case 0x7E00...0x7E3F:
            let i = Int(code - 0x7E00)
            if i < custom.count { return (custom[i].0, custom[i].1) }
            return ("K\(i)", "Phím riêng \(i)")
        default:
            if let r = rgb.first(where: { $0.0 == code }) { return (r.1, r.2) }
            return (String(format: "0x%04X", code), String(format: "Mã 0x%04X", code))
        }
    }

    private static func entries(_ codes: [UInt16]) -> [Entry] {
        codes.map { Entry(code: $0, label: describe($0).label, title: describe($0).title) }
    }

    static func categories(layers: Int) -> [Category] {
        let n = max(1, min(layers, 16))
        let layerCodes: [UInt16] = (0..<n).flatMap { l -> [UInt16] in
            let l = UInt16(l)
            return [0x5220 | l, 0x5260 | l, 0x5200 | l, 0x52C0 | l, 0x5280 | l, 0x5240 | l]
        }
        return [
            Category(name: "Cơ bản", entries: entries(Array(0x04...0x38) + [0x39, 0x64, 0x65])),
            Category(name: "F & điều hướng", entries: entries(Array(0x3A...0x45) + Array(0x68...0x73) + Array(0x46...0x52))),
            Category(name: "Bổ trợ", entries: entries(Array(0xE0...0xE7))),
            Category(name: "Media & hệ thống", entries: entries(Array(0xA5...0xC2))),
            Category(name: "Chuột", entries: entries([0xCD, 0xCE, 0xCF, 0xD0, 0xD1, 0xD2, 0xD3, 0xD4, 0xD5, 0xD9, 0xDA, 0xDB, 0xDC, 0xDD, 0xDE, 0xDF])),
            Category(name: "Numpad", entries: entries(Array(0x53...0x63) + [0x67])),
            Category(name: "Layer", entries: entries(layerCodes)),
            Category(name: "Đèn", entries: entries(rgb.map(\.0))),
            Category(name: "AL80", entries: entries((0..<custom.count).map { 0x7E00 + UInt16($0) })),
            Category(name: "Đặc biệt", entries: entries([0x00, 0x01] + (0..<16).map { 0x7700 + UInt16($0) })),
        ]
    }
}
