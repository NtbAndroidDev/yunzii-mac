import AppKit
import Foundation

// Vietnamese is the source language and doubles as the lookup key: L("Gửi ảnh") looks up "Gửi ảnh" in
// Resources/<lang>.lproj/Localizable.strings and falls back to the Vietnamese text.
// Interpolations become %@ in the key (%1$@, %2$@… may reorder them in a translation); a literal % in an
// interpolated string is written %% in the key. tools/l10n.py extracts and checks the keys.

struct LS: ExpressibleByStringInterpolation {
    let key: String
    let args: [String]

    init(stringLiteral value: String) { key = value; args = [] }
    init(stringInterpolation i: Interpolation) { key = i.key; args = i.args }

    struct Interpolation: StringInterpolationProtocol {
        var key = ""
        var args: [String] = []
        init(literalCapacity: Int, interpolationCount: Int) {}
        mutating func appendLiteral(_ s: String) { key += s.replacingOccurrences(of: "%", with: "%%") }
        mutating func appendInterpolation<T>(_ v: T) { key += "%@"; args.append(String(describing: v)) }
    }
}

/// Localized text for a Vietnamese source string.
func L(_ s: LS) -> String {
    let found = Lang.bundle.localizedString(forKey: s.key, value: "\u{0}", table: nil)
    let t = found == "\u{0}" ? s.key : found
    if Lang.reportMissing, found == "\u{0}", Lang.current != "vi" { Lang.noteMissing(s.key) }
    return s.args.isEmpty ? t : Lang.format(t, s.args)
}

enum Lang {
    /// Languages shipped with the app, with their own names.
    static let available: [(code: String, name: String)] = [
        ("vi", "Tiếng Việt"), ("en", "English"), ("zh-Hans", "简体中文"), ("ja", "日本語"), ("ko", "한국어"),
    ]

    static let bundle = Bundle.main
    static let current: String = Bundle.main.preferredLocalizations.first ?? "vi"
    static var locale: Locale { Locale(identifier: current) }

    /// The language chosen in Settings, or nil to follow macOS (System Settings › Language & Region).
    static var override: String? {
        get { UserDefaults.standard.string(forKey: "appLanguage") }
        set {
            let d = UserDefaults.standard
            if let newValue { d.set(newValue, forKey: "appLanguage"); d.set([newValue], forKey: "AppleLanguages") }
            else { d.removeObject(forKey: "appLanguage"); d.removeObject(forKey: "AppleLanguages") }
        }
    }

    /// Relaunches the app so a new language takes effect everywhere (menus included).
    static func relaunch() {
        let path = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 0.5; /usr/bin/open \"$0\"", path]
        try? p.run()
        NSApp.terminate(nil)
    }

    // AL80_L10N_MISSING=1 prints keys that have no translation (for checking a language while clicking around).
    static let reportMissing = ProcessInfo.processInfo.environment["AL80_L10N_MISSING"] == "1"
    private static var reported = Set<String>()
    private static let lock = NSLock()
    static func noteMissing(_ key: String) {
        lock.lock(); defer { lock.unlock() }
        if reported.insert(key).inserted { FileHandle.standardError.write(Data("L10N missing: \(key.debugDescription)\n".utf8)) }
    }

    /// Substitutes %@ (in order), %N$@ (by position) and %% in a translated string.
    static func format(_ t: String, _ args: [String]) -> String {
        var out = "", next = 0
        var i = t.startIndex
        while i < t.endIndex {
            let c = t[i]
            guard c == "%" else { out.append(c); i = t.index(after: i); continue }
            let j = t.index(after: i)
            guard j < t.endIndex else { out.append(c); break }
            if t[j] == "%" { out.append("%"); i = t.index(after: j); continue }
            if t[j] == "@" {
                out += next < args.count ? args[next] : ""
                next += 1
                i = t.index(after: j)
                continue
            }
            // %N$@
            var k = j, digits = ""
            while k < t.endIndex, t[k].isASCII, t[k].isNumber { digits.append(t[k]); k = t.index(after: k) }
            if !digits.isEmpty, k < t.endIndex, t[k] == "$" {
                let at = t.index(after: k)
                if at < t.endIndex, t[at] == "@", let n = Int(digits) {
                    out += n - 1 < args.count && n >= 1 ? args[n - 1] : ""
                    i = t.index(after: at)
                    continue
                }
            }
            out.append(c)
            i = j
        }
        return out
    }
}
