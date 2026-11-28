import Foundation

// VIA dynamic macros (QMK dynamic_keymap macro buffer).
//
// The keyboard keeps one EEPROM buffer; macros are stored back to back, each ended by a 0x00 byte.
// Inside a macro, plain bytes are ASCII typed with send_string, and 0x01 (SS_QMK_PREFIX) starts an action:
//   01 01 kc   tap      01 02 kc   press (hold)      01 03 kc   release
//   01 04 <ASCII digits> 7C        wait n milliseconds ('|' ends the number)
//   01 05/06/07 lo hi              16-bit tap/press/release (kept as-is, not editable here)
// Only 8-bit keycodes are written (letters, numbers, F keys, navigation, media, modifiers), which is
// enough for any shortcut: hold the modifiers, tap the key, release the modifiers.

enum MacroStep: Equatable, Hashable, Codable {
    case text(String)
    case tap(UInt8)
    case down(UInt8)
    case up(UInt8)
    case delay(Int)          // milliseconds
    case raw([UInt8])        // action this app does not edit; written back unchanged

    var isKey: Bool {
        switch self { case .tap, .down, .up: return true; default: return false }
    }
}

enum Macros {
    static let prefix: UInt8 = 0x01
    static let maxDelay = 60_000
    /// Bytes per VIA get/set macro buffer request.
    static let chunk = 28

    /// Characters send_string can type (US layout ASCII, tab and newline).
    static func isTypeable(_ c: Character) -> Bool {
        guard let a = c.asciiValue else { return false }
        return a == 0x09 || a == 0x0A || (0x20...0x7E).contains(a)
    }

    static func typeable(_ s: String) -> String { String(s.filter(isTypeable)) }

    static func encode(_ steps: [MacroStep]) -> [UInt8] {
        var out: [UInt8] = []
        for s in steps {
            switch s {
            case .text(let t): out += typeable(t).utf8
            case .tap(let k) where k != 0: out += [prefix, 0x01, k]
            case .down(let k) where k != 0: out += [prefix, 0x02, k]
            case .up(let k) where k != 0: out += [prefix, 0x03, k]
            case .delay(let ms): out += [prefix, 0x04] + Array(String(max(0, min(ms, maxDelay))).utf8) + [0x7C]
            case .raw(let b): out += b.filter { $0 != 0 }
            default: break
            }
        }
        return out
    }

    /// All macros joined with their 0x00 terminators.
    static func encode(all macros: [[MacroStep]]) -> [UInt8] {
        macros.flatMap { encode($0) + [0] }
    }

    static func decode(_ bytes: ArraySlice<UInt8>) -> [MacroStep] {
        var steps: [MacroStep] = []
        var text: [UInt8] = []
        func flush() {
            if !text.isEmpty { steps.append(.text(String(decoding: text, as: UTF8.self))); text = [] }
        }
        var i = bytes.startIndex
        while i < bytes.endIndex {
            let b = bytes[i]
            guard b == prefix, i + 1 < bytes.endIndex else { text.append(b); i += 1; continue }
            flush()
            let action = bytes[i + 1]
            switch action {
            case 0x01...0x03 where i + 2 < bytes.endIndex:
                let k = bytes[i + 2]
                steps.append(action == 1 ? .tap(k) : action == 2 ? .down(k) : .up(k))
                i += 3
            case 0x04:
                var j = i + 2
                var digits = ""
                while j < bytes.endIndex, bytes[j] != 0x7C { digits.append(Character(UnicodeScalar(bytes[j]))); j += 1 }
                steps.append(.delay(Int(digits) ?? 0))
                i = min(j + 1, bytes.endIndex)
            case 0x05...0x07 where i + 3 < bytes.endIndex:
                steps.append(.raw(Array(bytes[i..<(i + 4)])))
                i += 4
            default:
                steps.append(.raw(Array(bytes[i..<min(i + 2, bytes.endIndex)])))
                i += 2
            }
        }
        flush()
        return steps
    }

    /// Splits a raw buffer into `count` macros (missing ones are empty).
    static func decode(buffer: [UInt8], count: Int) -> [[MacroStep]] {
        var out: [[MacroStep]] = []
        var start = 0
        for _ in 0..<count {
            guard start < buffer.count, let end = buffer[start...].firstIndex(of: 0) else { out.append([]); start = buffer.count; continue }
            out.append(decode(buffer[start..<end]))
            start = end + 1
        }
        return out
    }

    /// Number of bytes of the buffer needed to hold `count` macros (up to and including the last terminator).
    static func usedLength(_ buffer: [UInt8], count: Int) -> Int {
        var seen = 0
        for (i, b) in buffer.enumerated() where b == 0 {
            seen += 1
            if seen == count { return i + 1 }
        }
        return buffer.count
    }

    /// Offsets of the chunks that differ between the old and new buffer contents.
    static func changedChunks(old: [UInt8], new: [UInt8], chunk: Int = chunk) -> [Int] {
        stride(from: 0, to: new.count, by: chunk).filter { off in
            let end = min(off + chunk, new.count)
            let a = old.count >= end ? Array(old[off..<end]) : nil
            return a != Array(new[off..<end])
        }
    }

    /// Steps for a keyboard shortcut: press the modifiers, tap the key, release them in reverse.
    static func shortcut(mods: [UInt8], key: UInt8) -> [MacroStep] {
        mods.map { .down($0) } + [.tap(key)] + mods.reversed().map { .up($0) }
    }

    /// One-line human summary, e.g. `"git status" ⏎  ·  ⌘+C`.
    static func summary(_ steps: [MacroStep]) -> String {
        steps.map { s -> String in
            switch s {
            case .text(let t): return "“\(t.replacingOccurrences(of: "\n", with: "⏎"))”"
            case .tap(let k): return Keycodes.label(UInt16(k))
            case .down(let k): return "↓" + Keycodes.label(UInt16(k))
            case .up(let k): return "↑" + Keycodes.label(UInt16(k))
            case .delay(let ms): return "⏱\(ms)ms"
            case .raw: return "…"
            }
        }.joined(separator: " ")
    }
}

// MARK: advanced keycodes (QMK >= 0.19 numbering)

enum KeyBuilder {
    enum Kind: String, CaseIterable, Identifiable {
        case combo, modTap, layerTap, oneShotMod
        var id: String { rawValue }
        var title: String {
            switch self {
            case .combo: return L("Tổ hợp (Mod + phím)")
            case .modTap: return L("Mod-Tap: nhấn = phím, giữ = mod")
            case .layerTap: return L("Layer-Tap: nhấn = phím, giữ = layer")
            case .oneShotMod: return L("One-shot mod")
            }
        }
        var needsKey: Bool { self != .oneShotMod }
        var needsMods: Bool { self != .layerTap }
    }

    /// QMK 5-bit modifier mask: bit0 Ctrl, bit1 Shift, bit2 Alt, bit3 GUI, bit4 = right-hand side.
    struct Mods: OptionSet, Hashable {
        let rawValue: UInt16
        static let ctrl = Mods(rawValue: 0x01), shift = Mods(rawValue: 0x02)
        static let alt = Mods(rawValue: 0x04), gui = Mods(rawValue: 0x08), right = Mods(rawValue: 0x10)
    }

    static func make(_ kind: Kind, mods: Mods, key: UInt8, layer: Int) -> UInt16? {
        let m = mods.rawValue & 0x1F
        switch kind {
        case .combo:
            guard m & 0x0F != 0, key != 0 else { return nil }
            return m << 8 | UInt16(key)
        case .modTap:
            guard m & 0x0F != 0, key != 0 else { return nil }
            return 0x2000 | m << 8 | UInt16(key)
        case .layerTap:
            guard (0..<16).contains(layer), key != 0 else { return nil }
            return 0x4000 | UInt16(layer) << 8 | UInt16(key)
        case .oneShotMod:
            guard m & 0x0F != 0 else { return nil }
            return 0x52A0 | m
        }
    }

    /// Inverse of `make`, used to pre-fill the builder from the selected key.
    static func parse(_ code: UInt16) -> (kind: Kind, mods: Mods, key: UInt8, layer: Int)? {
        switch code {
        case 0x0100...0x1FFF: return (.combo, Mods(rawValue: code >> 8 & 0x1F), UInt8(code & 0xFF), 0)
        case 0x2000...0x3FFF: return (.modTap, Mods(rawValue: code >> 8 & 0x1F), UInt8(code & 0xFF), 0)
        case 0x4000...0x4FFF: return (.layerTap, [], UInt8(code & 0xFF), Int(code >> 8 & 0x0F))
        case 0x52A0...0x52BF: return (.oneShotMod, Mods(rawValue: code & 0x1F), 0, 0)
        default: return nil
        }
    }
}
