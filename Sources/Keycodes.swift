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
        m[0x00] = ("", L("Không làm gì (KC_NO)"))
        m[0x01] = ("▽", L("Trong suốt — dùng phím của layer dưới (KC_TRNS)"))
        for (i, c) in "ABCDEFGHIJKLMNOPQRSTUVWXYZ".enumerated() { m[0x04 + UInt16(i)] = (String(c), L("Phím \(c)")) }
        for (i, c) in "1234567890".enumerated() { m[0x1E + UInt16(i)] = (String(c), L("Phím \(c)")) }
        let misc: [(UInt16, String, String)] = [
            (0x28, "Enter", "Enter"), (0x29, "Esc", "Escape"), (0x2A, "⌫", "Backspace"), (0x2B, "Tab", "Tab"),
            (0x2C, "Space", L("Phím cách")), (0x2D, "-", L("Gạch ngang")), (0x2E, "=", L("Bằng")), (0x2F, "[", L("Ngoặc vuông mở")),
            (0x30, "]", L("Ngoặc vuông đóng")), (0x31, "\\", L("Gạch chéo ngược")), (0x32, "#", "Non-US #"), (0x33, ";", L("Chấm phẩy")),
            (0x34, "'", L("Nháy đơn")), (0x35, "`", "Grave / ~"), (0x36, ",", L("Phẩy")), (0x37, ".", L("Chấm")), (0x38, "/", L("Gạch chéo")),
            (0x39, "Caps", "Caps Lock"), (0x46, "PrtSc", "Print Screen"), (0x47, "ScrLk", "Scroll Lock"), (0x48, "Pause", "Pause"),
            (0x49, "Ins", "Insert"), (0x4A, "Home", "Home"), (0x4B, "PgUp", "Page Up"), (0x4C, "Del", "Delete"), (0x4D, "End", "End"),
            (0x4E, "PgDn", "Page Down"), (0x4F, "→", L("Mũi tên phải")), (0x50, "←", L("Mũi tên trái")), (0x51, "↓", L("Mũi tên xuống")),
            (0x52, "↑", L("Mũi tên lên")), (0x53, "NumLk", "Num Lock"), (0x54, "N/", "Numpad /"), (0x55, "N*", "Numpad *"),
            (0x56, "N-", "Numpad -"), (0x57, "N+", "Numpad +"), (0x58, "NEnt", "Numpad Enter"), (0x62, "N0", "Numpad 0"),
            (0x63, "N.", "Numpad ."), (0x64, "ISO\\", "Non-US \\"), (0x65, "Menu", "Application / Menu"), (0x67, "N=", "Numpad ="),
        ]
        for (c, l, t) in misc { m[c] = (l, t) }
        for i in 0..<9 { m[0x59 + UInt16(i)] = ("N\(i + 1)", "Numpad \(i + 1)") }
        for i in 0..<12 { m[0x3A + UInt16(i)] = ("F\(i + 1)", "F\(i + 1)") }
        for i in 0..<12 { m[0x68 + UInt16(i)] = ("F\(i + 13)", "F\(i + 13)") }
        let media: [(UInt16, String, String)] = [
            (0xA5, "Power", L("Tắt máy")), (0xA6, "Sleep", L("Ngủ")), (0xA7, "Wake", L("Đánh thức")),
            (0xA8, "Mute", L("Tắt tiếng")), (0xA9, "Vol+", L("Tăng âm lượng")), (0xAA, "Vol-", L("Giảm âm lượng")),
            (0xAB, "⏭", L("Bài tiếp")), (0xAC, "⏮", L("Bài trước")), (0xAD, "⏹", L("Dừng phát")), (0xAE, "⏯", L("Phát / tạm dừng")),
            (0xAF, "MSel", "Media Select"), (0xB0, "⏏", "Eject"), (0xB1, "Mail", "Mail"), (0xB2, "Calc", L("Máy tính")),
            (0xB3, "MyPC", "My Computer"), (0xB4, "WSrch", "Web Search"), (0xB5, "WHome", "Web Home"),
            (0xB6, "WBack", "Web Back"), (0xB7, "WFwd", "Web Forward"), (0xB8, "WStop", "Web Stop"),
            (0xB9, "WRef", "Web Refresh"), (0xBA, "WFav", "Web Favorites"), (0xBB, "⏩", L("Tua tới")), (0xBC, "⏪", L("Tua lùi")),
            (0xBD, "Bri+", L("Tăng độ sáng màn")), (0xBE, "Bri-", L("Giảm độ sáng màn")), (0xBF, "CPnl", "Control Panel"),
            (0xC0, "Asst", L("Trợ lý (Siri)")), (0xC1, "MCtl", "Mission Control"), (0xC2, "LPad", "Launchpad"),
        ]
        for (c, l, t) in media { m[c] = (l, t) }
        let mouse: [(UInt16, String, String)] = [
            (0xCD, "M↑", L("Chuột lên")), (0xCE, "M↓", L("Chuột xuống")), (0xCF, "M←", L("Chuột trái")), (0xD0, "M→", L("Chuột phải")),
            (0xD1, "Btn1", L("Click trái")), (0xD2, "Btn2", L("Click phải")), (0xD3, "Btn3", L("Click giữa")), (0xD4, "Btn4", L("Nút 4")),
            (0xD5, "Btn5", L("Nút 5")), (0xD9, "W↑", L("Cuộn lên")), (0xDA, "W↓", L("Cuộn xuống")), (0xDB, "W←", L("Cuộn trái")),
            (0xDC, "W→", L("Cuộn phải")), (0xDD, "Acl0", L("Tốc độ chuột 0")), (0xDE, "Acl1", L("Tốc độ chuột 1")), (0xDF, "Acl2", L("Tốc độ chuột 2")),
        ]
        for (c, l, t) in mouse { m[c] = (l, t) }
        let mods: [(UInt16, String, String)] = [
            (0xE0, "LCtrl", L("Control trái")), (0xE1, "LShift", L("Shift trái")), (0xE2, "LAlt", L("Option/Alt trái")), (0xE3, "LCmd", L("Command/Win trái")),
            (0xE4, "RCtrl", L("Control phải")), (0xE5, "RShift", L("Shift phải")), (0xE6, "RAlt", L("Option/Alt phải")), (0xE7, "RCmd", L("Command/Win phải")),
        ]
        for (c, l, t) in mods { m[c] = (l, t) }
        return m
    }()

    static let rgb: [(UInt16, String, String)] = [
        (0x7820, "RGB", L("Bật/tắt đèn")), (0x7821, "Mode+", L("Hiệu ứng kế tiếp")), (0x7822, "Mode-", L("Hiệu ứng trước")),
        (0x7823, "Hue+", L("Tăng màu")), (0x7824, "Hue-", L("Giảm màu")), (0x7825, "Sat+", L("Tăng độ đậm")), (0x7826, "Sat-", L("Giảm độ đậm")),
        (0x7827, "Bri+", L("Tăng độ sáng đèn")), (0x7828, "Bri-", L("Giảm độ sáng đèn")), (0x7829, "Spd+", L("Tăng tốc hiệu ứng")),
        (0x782A, "Spd-", L("Giảm tốc hiệu ứng")),
    ]

    /// Keyboard-specific keycodes (QK_KB_0 + n) from the AL80 VIA definition.
    static let custom: [(String, String)] = [
        ("USB", L("Chế độ USB")), ("BT1", "Bluetooth 1"), ("BT2", "Bluetooth 2"), ("BT3", "Bluetooth 3"), ("2.4G", L("Ghép 2.4G")),
        ("C05", "Custom 5"), ("RST", L("Reset bàn phím")), ("LCK", L("Khoá phím Win")), ("SWW", L("Chế độ Windows")), ("SWM", L("Chế độ Mac")),
        ("BLT", L("Bật/tắt đèn nền")), ("C11", "Custom 11"), ("C12", "Custom 12"), ("C13", "Custom 13"), ("C14", "Custom 14"),
        ("C15", "Custom 15"), ("C16", "Custom 16"), ("B+", L("Tăng sáng LED")), ("B-", L("Giảm sáng LED")), ("C19", "Custom 19"),
        ("C20", "Custom 20"), ("C21", "Custom 21"), ("HOM", L("Màn LCD: trang Home")), ("IMG", L("Màn LCD: trang ảnh")),
        ("GIF", L("Màn LCD: trang GIF")),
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
            return ("\(modNames((code >> 8) & 0x1F))+\(k)", L("Tổ hợp \(modNames((code >> 8) & 0x1F)) + \(k)"))
        case 0x2000...0x3FFF:
            let k = basic[code & 0xFF]?.0 ?? "?"
            return ("\(k)/\(modNames((code >> 8) & 0x1F))", L("Nhấn = \(k), giữ = \(modNames((code >> 8) & 0x1F)) (Mod-Tap)"))
        case 0x4000...0x4FFF:
            let k = basic[code & 0xFF]?.0 ?? "?"
            let l = (code >> 8) & 0x0F
            return ("\(k)/L\(l)", L("Nhấn = \(k), giữ = layer \(l) (LT)"))
        case 0x5200...0x521F: return ("TO\(code & 0x1F)", L("Chuyển hẳn sang layer \(code & 0x1F)"))
        case 0x5220...0x523F: return ("MO\(code & 0x1F)", L("Giữ để dùng layer \(code & 0x1F)"))
        case 0x5240...0x525F: return ("DF\(code & 0x1F)", L("Đặt layer mặc định \(code & 0x1F)"))
        case 0x5260...0x527F: return ("TG\(code & 0x1F)", L("Bật/tắt layer \(code & 0x1F)"))
        case 0x5280...0x529F: return ("OSL\(code & 0x1F)", L("Layer \(code & 0x1F) cho 1 lần bấm"))
        case 0x52A0...0x52BF: return ("OS\(modNames(code & 0x1F))", L("Giữ \(modNames(code & 0x1F)) cho 1 lần bấm (One-shot)"))
        case 0x52C0...0x52DF: return ("TT\(code & 0x1F)", L("Giữ = layer \(code & 0x1F), bấm nhiều = bật/tắt"))
        case 0x7700...0x777F: return ("M\(code & 0x7F)", "Macro \(code & 0x7F)")
        case 0x7C00: return ("Boot", L("Vào bootloader (nguy hiểm)"))
        case 0x7E00...0x7E3F:
            let i = Int(code - 0x7E00)
            if i < custom.count { return (custom[i].0, custom[i].1) }
            return ("K\(i)", L("Phím riêng \(i)"))
        default:
            if let r = rgb.first(where: { $0.0 == code }) { return (r.1, r.2) }
            return (String(format: "0x%04X", code), String(format: L("Mã 0x%04X"), code))
        }
    }

    private static func entries(_ codes: [UInt16]) -> [Entry] {
        codes.map { Entry(code: $0, label: describe($0).label, title: describe($0).title) }
    }

    /// Keycodes a macro step can press: everything with an 8-bit code.
    static var macroKeys: [Category] {
        categories(layers: 0, macros: 0).compactMap { c in
            let e = c.entries.filter { $0.code >= 0x04 && $0.code <= 0xFF }
            return e.isEmpty ? nil : Category(name: c.name, entries: e)
        }
    }

    static func categories(layers: Int, macros: Int = 16) -> [Category] {
        let n = max(1, min(layers, 16))
        let layerCodes: [UInt16] = (0..<n).flatMap { l -> [UInt16] in
            let l = UInt16(l)
            return [0x5220 | l, 0x5260 | l, 0x5200 | l, 0x52C0 | l, 0x5280 | l, 0x5240 | l]
        }
        return [
            Category(name: L("Cơ bản"), entries: entries(Array(0x04...0x38) + [0x39, 0x64, 0x65])),
            Category(name: L("F & điều hướng"), entries: entries(Array(0x3A...0x45) + Array(0x68...0x73) + Array(0x46...0x52))),
            Category(name: L("Bổ trợ"), entries: entries(Array(0xE0...0xE7))),
            Category(name: L("Media & hệ thống"), entries: entries(Array(0xA5...0xC2))),
            Category(name: L("Chuột"), entries: entries([0xCD, 0xCE, 0xCF, 0xD0, 0xD1, 0xD2, 0xD3, 0xD4, 0xD5, 0xD9, 0xDA, 0xDB, 0xDC, 0xDD, 0xDE, 0xDF])),
            Category(name: "Numpad", entries: entries(Array(0x53...0x63) + [0x67])),
            Category(name: "Layer", entries: entries(layerCodes)),
            Category(name: L("Đèn"), entries: entries(rgb.map(\.0))),
            Category(name: "AL80", entries: entries((0..<custom.count).map { 0x7E00 + UInt16($0) })),
            Category(name: L("Đặc biệt"), entries: entries([0x00, 0x01] + (0..<max(0, min(macros, 128))).map { 0x7700 + UInt16($0) })),
        ]
    }
}
