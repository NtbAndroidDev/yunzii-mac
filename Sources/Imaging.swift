import AppKit
import AVFoundation
import CoreGraphics
import ImageIO

struct Frame: Identifiable {
    let id = UUID()
    let image: CGImage
    let thumb: CGImage
    var delay: Double          // seconds

    init(_ image: CGImage, delay: Double) {
        self.image = image
        self.thumb = Renderer.thumbnail(image, box: 72)
        self.delay = delay
    }
}

struct Media {
    var name: String
    var frames: [Frame]
    var isAnimated: Bool { frames.count > 1 }
    var suggestedFPS: Int {
        let avg = frames.map(\.delay).reduce(0, +) / Double(max(1, frames.count))
        return min(60, max(1, Int((1 / max(avg, 0.0167)).rounded())))
    }
}

enum Fit: String, CaseIterable, Identifiable {
    case fit = "Vừa khung", fill = "Lấp đầy (cắt)", stretch = "Kéo giãn"     // raw values are stored in presets
    var id: String { rawValue }
    var title: String {
        switch self {
        case .fit: return L("Vừa khung")
        case .fill: return L("Lấp đầy (cắt)")
        case .stretch: return L("Kéo giãn")
        }
    }
}

struct RenderOptions: Equatable {
    var width: Int
    var height: Int
    var fit: Fit
    var rotation: Int          // quarter turns clockwise: 0...3
}

enum MediaLoader {
    static let maxFrames = 1500

    /// Loads one or more files and concatenates their frames in order.
    /// When several files are combined, still images are shown for `stillDelay` seconds each.
    static func load(_ urls: [URL], stillDelay: Double = 1.0) throws -> Media {
        var frames: [Frame] = []
        var errors: [String] = []
        for url in urls {
            do {
                var f = try load(url).frames
                if urls.count > 1 && f.count == 1 { f[0].delay = stillDelay }
                frames += f
            } catch {
                errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
            if frames.count >= maxFrames { break }
        }
        if frames.isEmpty { throw LCDError(message: errors.first ?? L("Không đọc được file")) }
        let name = urls.count == 1 ? urls[0].lastPathComponent : L("\(urls.count) file ghép")
        return Media(name: name, frames: Array(frames.prefix(maxFrames)))
    }

    static func load(_ url: URL) throws -> Media {
        let ext = url.pathExtension.lowercased()
        if ["mp4", "mov", "m4v"].contains(ext) { return try loadVideo(url) }

        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw LCDError(message: L("Không đọc được file ảnh"))
        }
        let count = min(CGImageSourceGetCount(src), maxFrames)
        var frames: [Frame] = []
        for i in 0..<count {
            guard let img = CGImageSourceCreateImageAtIndex(src, i, nil) else { continue }
            frames.append(Frame(img, delay: frameDelay(src, i)))
        }
        if frames.isEmpty { throw LCDError(message: L("File không có khung hình nào")) }
        return Media(name: url.lastPathComponent, frames: frames)
    }

    private static func frameDelay(_ src: CGImageSource, _ i: Int) -> Double {
        let props = CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [CFString: Any] ?? [:]
        let pairs: [(CFString, CFString, CFString)] = [
            (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime),
            (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime),
            (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime, kCGImagePropertyWebPDelayTime),
        ]
        for (dict, unclamped, clamped) in pairs {
            if let d = props[dict] as? [CFString: Any] {
                let v = (d[unclamped] as? Double) ?? (d[clamped] as? Double) ?? 0
                if v > 0 { return v < 0.02 ? 0.1 : v }
            }
        }
        return 0.1
    }

    private static func loadVideo(_ url: URL) throws -> Media {
        let asset = AVURLAsset(url: url)
        let duration = loadDuration(asset)
        guard duration.isFinite, duration > 0 else { throw LCDError(message: L("Không đọc được video")) }
        let fps = 15.0
        let n = min(Int(duration * fps), 160)
        let step = duration / Double(max(1, n))
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = .zero
        gen.maximumSize = CGSize(width: 480, height: 480)
        var frames: [Frame] = []
        for i in 0..<max(1, n) {
            let t = CMTime(seconds: Double(i) * step, preferredTimescale: 600)
            if let img = try? gen.copyCGImage(at: t, actualTime: nil) { frames.append(Frame(img, delay: step)) }
        }
        if frames.isEmpty { throw LCDError(message: L("Không tách được khung hình từ video")) }
        return Media(name: url.lastPathComponent, frames: frames)
    }

    /// `AVAsset.duration` is deprecated; bridge the async loader for this synchronous decode path.
    private static func loadDuration(_ asset: AVURLAsset) -> Double {
        final class Box: @unchecked Sendable { var seconds = Double.nan }
        let box = Box(), done = DispatchSemaphore(value: 0)
        Task.detached {
            if let d = try? await asset.load(.duration) { box.seconds = CMTimeGetSeconds(d) }
            done.signal()
        }
        done.wait()
        return box.seconds
    }
}

struct RenderedFrame {
    let image: CGImage
    let rgb565: [UInt8]
}

enum Renderer {
    static func thumbnail(_ img: CGImage, box: Int) -> CGImage {
        let s = min(Double(box) / Double(img.width), Double(box) / Double(img.height), 1)
        let w = max(1, Int(Double(img.width) * s)), h = max(1, Int(Double(img.height) * s))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return img }
        ctx.interpolationQuality = .medium
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? img
    }

    static func rotate(_ img: CGImage, quarterTurns q: Int) -> CGImage {
        let q = ((q % 4) + 4) % 4
        if q == 0 { return img }
        let iw = img.width, ih = img.height
        let (w, h) = q % 2 == 1 ? (ih, iw) : (iw, ih)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return img }
        switch q {
        case 1: ctx.translateBy(x: 0, y: CGFloat(h)); ctx.rotate(by: -.pi / 2)
        case 2: ctx.translateBy(x: CGFloat(w), y: CGFloat(h)); ctx.rotate(by: .pi)
        default: ctx.translateBy(x: CGFloat(w), y: 0); ctx.rotate(by: .pi / 2)
        }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: iw, height: ih))
        return ctx.makeImage() ?? img
    }

    static func render(_ src: CGImage, _ o: RenderOptions) -> RenderedFrame {
        let img = rotate(src, quarterTurns: o.rotation)
        let w = o.width, h = o.height
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.interpolationQuality = .high
        let iw = CGFloat(img.width), ih = CGFloat(img.height)
        let rect: CGRect
        switch o.fit {
        case .stretch:
            rect = CGRect(x: 0, y: 0, width: w, height: h)
        case .fit, .fill:
            let sx = CGFloat(w) / iw, sy = CGFloat(h) / ih
            let s = o.fit == .fit ? min(sx, sy) : max(sx, sy)
            let dw = iw * s, dh = ih * s
            rect = CGRect(x: (CGFloat(w) - dw) / 2, y: (CGFloat(h) - dh) / 2, width: dw, height: dh)
        }
        ctx.draw(img, in: rect)

        // Bitmap memory is top row first; convert RGBX -> RGB565 big endian.
        let px = ctx.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var out = [UInt8](repeating: 0, count: w * h * 2)
        for i in 0..<(w * h) {
            let r = UInt16(px[i * 4]), g = UInt16(px[i * 4 + 1]), b = UInt16(px[i * 4 + 2])
            let v = ((r >> 3) << 11) | ((g >> 2) << 5) | (b >> 3)
            out[i * 2] = UInt8(v >> 8)
            out[i * 2 + 1] = UInt8(v & 0xFF)
        }
        return RenderedFrame(image: ctx.makeImage()!, rgb565: out)
    }

    /// Evenly sample frames down to `limit`, returning (indices kept).
    static func sampleIndices(count: Int, limit: Int) -> [Int] {
        guard count > limit else { return Array(0..<count) }
        let step = Double(count) / Double(limit)
        return (0..<limit).map { Int(Double($0) * step) }
    }
}
