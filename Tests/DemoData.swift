// Builds sample data for UI screenshots: `demodata <data-dir> <out-dir>`.
// Writes library items + history into <data-dir> and sample.gif / sample.png into <out-dir>.

import AppKit
import SwiftUI
import ImageIO
import UniformTypeIdentifiers

@main
struct DemoData {
    static func main() {
        let args = CommandLine.arguments
        guard args.count == 3 else { print("usage: demodata <data-dir> <out-dir>"); exit(2) }
        setenv("AL80_DATA_DIR", args[1], 1)
        let out = URL(fileURLWithPath: args[2], isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        _ = NSApplication.shared

        MainActor.assumeIsolated {
            let s = Store.shared
            func spec(_ text: String, _ m: TextMotion, _ a: Color, _ b: Color) -> TextSpec {
                var t = TextSpec(); t.text = text; t.motion = m; t.bg1 = a; t.bg2 = b; return t
            }
            let samples: [(String, TextSpec, Int)] = [
                ("Xin chào 👋", spec("Xin chào 👋", .bounce, .purple, .pink), 1),
                ("Chữ chạy", spec("AL80 ✨ macOS", .up, .blue, .teal), 1),
                ("Mèo 🐱", spec("🐱", .still, .orange, .yellow), 0),
                ("Boot logo", spec("YUN\nZII", .blink, .black, .indigo), 0),
                ("Thứ Hai", spec("Thứ Hai\n☕️", .still, .green, .mint), 0),
            ]
            for (i, (name, sp, kind)) in samples.enumerated() {
                let frames = TextRenderer.frames(sp, screen: (96, 160), limit: 40)
                let isAnim = frames.count > 1
                if let it = s.addItem(frames: isAnim ? frames : [frames[0]], name: name,
                                      kind: isAnim ? "animation" : "picture", target: isAnim ? (i == 3 ? 0 : 1) : 1,
                                      fps: 12, uploaded: kind == 1 || i % 2 == 0) {
                    if i == 0 { s.update(it.id) { $0.favorite = true } }
                    s.log(isAnim ? "Gửi ảnh động (Trang GIF)" : "Gửi ảnh tĩnh", "Đã gửi lên bàn phím", item: it.id, success: true, device: "AL80 Keyboard")
                }
            }
            s.log("Đồng bộ giờ", "Đã đồng bộ giờ", success: true, device: "AL80 Keyboard")
            s.log("Gửi ảnh tĩnh", "Lỗi: Bàn phím không phản hồi (op 0x41, offset 18144)", success: false, device: "AL80 Keyboard")
            s.log("Keymap", "Layer 1, phím 3,4: ▽ → Vol+", success: true, device: "AL80 Keyboard")
            s.saveProfile(Profile(name: "GIF nhanh", kind: "animation", target: 1, fit: Fit.fill.rawValue, rotation: 0,
                                  fps: 24, replacePicture: true, stillDelay: 1))

            // Sample media files
            var sp = spec("GIF 🎉", .bounce, .red, .orange); sp.size = 30
            let frames = TextRenderer.frames(sp, screen: (96, 160), limit: 16)
            let gif = CGImageDestinationCreateWithURL(out.appendingPathComponent("sample.gif") as CFURL,
                                                      UTType.gif.identifier as CFString, frames.count, nil)!
            for f in frames {
                CGImageDestinationAddImage(gif, f, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.08]] as CFDictionary)
            }
            CGImageDestinationFinalize(gif)
            print("ok: \(s.items.count) items, \(s.history.count) history")
        }
    }
}
