import AppKit
import SwiftUI

enum TextMotion: String, CaseIterable, Identifiable {
    case still = "Đứng yên", left = "Chạy ngang", up = "Chạy dọc", bounce = "Nảy", blink = "Nhấp nháy"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .still: return L("Đứng yên")
        case .left: return L("Chạy ngang")
        case .up: return L("Chạy dọc")
        case .bounce: return L("Nảy")
        case .blink: return L("Nhấp nháy")
        }
    }
}

enum TextFont: String, CaseIterable, Identifiable {
    case system = "Mặc định", rounded = "Tròn", serif = "Có chân", mono = "Đơn cách"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return L("Mặc định")
        case .rounded: return L("Tròn")
        case .serif: return L("Có chân")
        case .mono: return L("Đơn cách")
        }
    }

    func font(size: CGFloat, bold: Bool) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: bold ? .heavy : .regular)
        let design: NSFontDescriptor.SystemDesign
        switch self {
        case .system: return base
        case .rounded: design = .rounded
        case .serif: design = .serif
        case .mono: design = .monospaced
        }
        guard let d = base.fontDescriptor.withDesign(design) else { return base }
        return NSFont(descriptor: d, size: size) ?? base
    }
}

enum Background: String, CaseIterable, Identifiable {
    case solid = "Một màu", gradient = "Gradient"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .solid: return L("Một màu")
        case .gradient: return L("Chuyển màu")
        }
    }
}

struct TextSpec {
    var text = "Hello 👋"
    var font: TextFont = .rounded
    var size: Double = 28
    var bold = true
    var color = Color.white
    var outline = false
    var outlineColor = Color.black
    var background: Background = .gradient
    var bg1 = Color(red: 0.36, green: 0.20, blue: 0.95)
    var bg2 = Color(red: 0.95, green: 0.25, blue: 0.55)
    var angle = 90                   // degrees
    var motion: TextMotion = .still
    var speed: Double = 3            // px per frame
    var landscape = false
    var home = false                 // 96x64 home-corner area
}

enum TextRenderer {
    static func canvas(_ s: TextSpec, screen: (w: Int, h: Int)) -> (w: Int, h: Int) {
        let base = s.home ? (w: 96, h: 64) : screen
        return s.landscape ? (base.h, base.w) : base
    }

    static func attributed(_ s: TextSpec) -> NSAttributedString {
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineBreakMode = s.motion == .left ? .byClipping : .byWordWrapping
        var attrs: [NSAttributedString.Key: Any] = [
            .font: s.font.font(size: s.size, bold: s.bold),
            .foregroundColor: NSColor(s.color),
            .paragraphStyle: para,
        ]
        if s.outline {
            attrs[.strokeColor] = NSColor(s.outlineColor)
            attrs[.strokeWidth] = -3.0     // negative = stroke and fill
        }
        let text = s.motion == .left ? s.text.replacingOccurrences(of: "\n", with: "   ") : s.text
        return NSAttributedString(string: text.isEmpty ? " " : text, attributes: attrs)
    }

    private static func frame(_ s: TextSpec, w: Int, h: Int, str: NSAttributedString,
                              origin: CGPoint, size: CGSize, wrap: Bool, visible: Bool = true) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        switch s.background {
        case .solid:
            ctx.setFillColor(NSColor(s.bg1).cgColor)
            ctx.fill(rect)
        case .gradient:
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                               colors: [NSColor(s.bg1).cgColor, NSColor(s.bg2).cgColor] as CFArray,
                               locations: [0, 1])!
            let a = CGFloat(s.angle) * .pi / 180
            let c = CGPoint(x: rect.midX, y: rect.midY)
            let r: CGFloat = hypot(rect.width, rect.height) / 2
            let d = CGPoint(x: Foundation.cos(a) * r, y: Foundation.sin(a) * r)
            ctx.drawLinearGradient(g, start: CGPoint(x: c.x - d.x, y: c.y + d.y),
                                   end: CGPoint(x: c.x + d.x, y: c.y - d.y),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        if visible {
            let prev = NSGraphicsContext.current
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            if wrap {
                str.draw(with: CGRect(origin: origin, size: size), options: [.usesLineFragmentOrigin, .usesFontLeading])
            } else {
                str.draw(at: origin)
            }
            NSGraphicsContext.current = prev
        }
        return ctx.makeImage()!
    }

    /// Builds all frames (at most `limit`). Must run on the main thread (AppKit text drawing).
    /// Shrinks the font so the longest word fits the width and wrapped text fits the height.
    static func fitted(_ s: TextSpec, w: Int, h: Int) -> TextSpec {
        guard s.motion != .left else { return s }
        var t = s
        for _ in 0..<12 {
            let font = t.font.font(size: t.size, bold: t.bold)
            let words = t.text.split(whereSeparator: { $0 == " " || $0 == "\n" })
            let widest = words.map { NSAttributedString(string: String($0), attributes: [.font: font]).size().width }.max() ?? 0
            let tall = t.motion == .up ? 0 : attributed(t).boundingRect(
                with: CGSize(width: Double(w) - 6, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading]).height
            let scale = min((Double(w) - 6) / max(widest, 1), t.motion == .up ? 1 : (Double(h) - 4) / max(tall, 1))
            if scale >= 1 || t.size <= 8 { break }
            t.size = max(8, (t.size * scale * 0.97).rounded(.down))
        }
        return t
    }

    static func frames(_ spec: TextSpec, screen: (w: Int, h: Int), limit: Int) -> [CGImage] {
        let (w, h) = canvas(spec, screen: screen)
        let s = fitted(spec, w: w, h: h)
        let str = attributed(s)
        let wrap = s.motion != .left
        let ts: CGSize = wrap
            ? str.boundingRect(with: CGSize(width: Double(w) - 6, height: 10_000),
                               options: [.usesLineFragmentOrigin, .usesFontLeading]).size
            : str.size()
        let box = CGSize(width: wrap ? Double(w) - 6 : ts.width, height: ceil(ts.height))
        let ox = wrap ? 3.0 : (Double(w) - ts.width) / 2
        let cx = ox, cy = (Double(h) - ts.height) / 2
        switch s.motion {
        case .still:
            return [frame(s, w: w, h: h, str: str, origin: CGPoint(x: cx, y: cy), size: box, wrap: wrap)]
        case .left, .up:
            let distance = s.motion == .left ? Double(w) + ts.width : Double(h) + ts.height
            var step = max(1, s.speed)
            if distance / step > Double(limit) { step = distance / Double(limit) }
            let n = max(1, Int((distance / step).rounded(.up)))
            return (0..<n).map { i in
                let p = Double(i) * step
                let o = s.motion == .left
                    ? CGPoint(x: Double(w) - p, y: cy)
                    : CGPoint(x: cx, y: -ts.height + p)
                return frame(s, w: w, h: h, str: str, origin: o, size: box, wrap: wrap)
            }
        case .bounce:
            let n = min(limit, 16)
            let amp = min(10, Double(h) / 6)
            return (0..<n).map { i in
                let y = cy + abs(sin(Double(i) / Double(n) * .pi)) * amp - amp / 2
                return frame(s, w: w, h: h, str: str, origin: CGPoint(x: cx, y: y), size: box, wrap: wrap)
            }
        case .blink:
            return [frame(s, w: w, h: h, str: str, origin: CGPoint(x: cx, y: cy), size: box, wrap: wrap),
                    frame(s, w: w, h: h, str: str, origin: CGPoint(x: cx, y: cy), size: box, wrap: wrap, visible: false)]
        }
    }
}

struct TextGeneratorView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: HIDWatcher
    @Environment(\.dismiss) private var dismiss
    @State private var spec = TextSpec()
    @State private var fps = 20
    @State private var frames: [CGImage] = []

    private var screen: (w: Int, h: Int) { watcher.device?.size ?? LCD.screens[LCD.al80PID]! }
    private var limit: Int { spec.home ? AnimationTarget.home.frameLimit : AnimationTarget.gif.frameLimit }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 20) {
                previewPane
                Form {
                    Section(L("Nội dung")) {
                        TextEditor(text: $spec.text)
                            .font(.system(size: 15))
                            .frame(height: 60)
                        HStack {
                            Button(L("Chèn emoji…")) { NSApp.orderFrontCharacterPalette(nil) }
                            Spacer()
                            Text(L("hoặc ⌃⌘Space")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Section(L("Chữ")) {
                        Picker(L("Kiểu chữ"), selection: $spec.font) {
                            ForEach(TextFont.allCases) { Text($0.title).tag($0) }
                        }
                        HStack {
                            Text(L("Cỡ"))
                            Slider(value: $spec.size, in: 8...120)
                            Text("\(Int(spec.size))").monospacedDigit().frame(width: 30)
                        }
                        Toggle(L("In đậm"), isOn: $spec.bold)
                        ColorPicker(L("Màu chữ"), selection: $spec.color, supportsOpacity: false)
                        Toggle(L("Viền chữ"), isOn: $spec.outline)
                        if spec.outline {
                            ColorPicker(L("Màu viền"), selection: $spec.outlineColor, supportsOpacity: false)
                        }
                    }
                    Section(L("Nền")) {
                        Picker(L("Kiểu nền"), selection: $spec.background) {
                            ForEach(Background.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        ColorPicker(spec.background == .solid ? L("Màu nền") : L("Màu 1"), selection: $spec.bg1, supportsOpacity: false)
                        if spec.background == .gradient {
                            ColorPicker(L("Màu 2"), selection: $spec.bg2, supportsOpacity: false)
                            Picker(L("Hướng"), selection: $spec.angle) {
                                Text("↓").tag(90); Text("→").tag(0); Text("↘").tag(-45); Text("↗").tag(45)
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                    Section(L("Chuyển động")) {
                        Picker(L("Hiệu ứng"), selection: $spec.motion) {
                            ForEach(TextMotion.allCases) { Text($0.title).tag($0) }
                        }
                        if spec.motion == .left || spec.motion == .up {
                            HStack {
                                Text(L("Bước chạy"))
                                Slider(value: $spec.speed, in: 1...12, step: 1)
                                Text("\(Int(spec.speed)) px").monospacedDigit().frame(width: 40)
                            }
                        }
                        if spec.motion != .still {
                            HStack {
                                Text(L("Tốc độ"))
                                Slider(value: Binding(get: { Double(fps) }, set: { fps = Int($0) }), in: 1...60, step: 1)
                                Text("\(fps) fps").monospacedDigit().frame(width: 50)
                            }
                        }
                    }
                    Section(L("Khung")) {
                        Picker(L("Vùng"), selection: $spec.home) {
                            Text(L("Màn chính \(screen.w)×\(screen.h)")).tag(false)
                            Text(L("Góc Home 96×64")).tag(true)
                        }
                        Toggle(L("Ngang (xoay 90° khi gửi)"), isOn: $spec.landscape)
                    }
                }
                .formStyle(.grouped)
                .frame(width: 380)
            }
            .padding(16)
            Divider()
            HStack {
                Text(frames.count > 1 ? L("\(frames.count) khung") : L("Ảnh tĩnh")).foregroundStyle(.secondary)
                Spacer()
                Button(L("Huỷ")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Dùng ảnh này")) {
                    model.useGenerated(frames: frames, fps: fps, home: spec.home, landscape: spec.landscape,
                                       name: L("Chữ: \(spec.text.prefix(20))"), device: watcher.device)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(frames.isEmpty)
            }
            .padding(16)
        }
        .frame(width: 700, height: 640)
        .onAppear(perform: regenerate)
        .onChange(of: specKey) { _ in regenerate() }
    }

    private var previewPane: some View {
        let c = TextRenderer.canvas(spec, screen: screen)
        let scale = min(260.0 / Double(c.w), 420.0 / Double(c.h), 3.0)
        return VStack {
            if !frames.isEmpty {
                PreviewPlayer(frames: frames, fps: frames.count > 1 ? fps : 1)
                    .frame(width: Double(c.w) * scale, height: Double(c.h) * scale)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .shadow(radius: 4)
            }
            Text("\(c.w)×\(c.h)").font(.caption).foregroundStyle(.secondary)
        }
        .frame(width: 270)
        .frame(maxHeight: .infinity)
    }

    // Cheap change key so any edit regenerates the preview.
    private var specKey: String {
        let s = spec
        return [s.text, s.font.rawValue, "\(s.size)", "\(s.bold)", "\(s.color)", "\(s.outline)", "\(s.outlineColor)",
                s.background.rawValue, "\(s.bg1)", "\(s.bg2)", "\(s.angle)", s.motion.rawValue, "\(s.speed)",
                "\(s.landscape)", "\(s.home)"].joined(separator: "|")
    }

    private func regenerate() {
        frames = TextRenderer.frames(spec, screen: screen, limit: limit)
    }
}
