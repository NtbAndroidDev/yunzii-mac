// Logic self-tests for Yunzii for Mac. Build & run with ./test.sh (compiled with every source except App.swift).
// They never talk to the keyboard and use a temporary data folder, so the real library is untouched.

import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

@MainActor
final class T {
    static var passed = 0, failed = 0
    static var section = ""

    static func check(_ ok: Bool, _ what: String, file: StaticString = #file, line: UInt = #line) {
        if ok { passed += 1 } else { failed += 1; print("  ✗ [\(section)] \(what)  (line \(line))") }
    }
    static func eq<V: Equatable>(_ a: V, _ b: V, _ what: String, line: UInt = #line) {
        check(a == b, "\(what): got \(a), want \(b)", line: line)
    }
    static func begin(_ s: String) { section = s; print("• \(s)") }

    /// Pumps the main run loop until `cond` is true (used for async renders).
    static func wait(_ seconds: Double = 5, _ cond: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !cond() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        return cond()
    }
}

// MARK: helpers

func solid(_ w: Int, _ h: Int, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGImage {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    return ctx.makeImage()!
}

func writePNG(_ img: CGImage, _ url: URL) {
    let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, img, nil)
    CGImageDestinationFinalize(d)
}

func writeGIF(_ imgs: [CGImage], delay: Double, _ url: URL) {
    let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, imgs.count, nil)!
    for i in imgs {
        CGImageDestinationAddImage(d, i, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
    }
    CGImageDestinationFinalize(d)
}

/// RGB565 big-endian pixel at (x, y) of a rendered frame.
func px(_ f: RenderedFrame, _ x: Int, _ y: Int) -> UInt16 {
    let i = (y * f.image.width + x) * 2
    return UInt16(f.rgb565[i]) << 8 | UInt16(f.rgb565[i + 1])
}

@main
struct SelfTest {
    static func main() {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("al80-selftest-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        setenv("AL80_DATA_DIR", tmp.appendingPathComponent("data").path, 1)
        _ = NSApplication.shared   // AppKit text drawing needs an app object

        MainActor.assumeIsolated {
            protocolTests()
            renderTests()
            loaderTests(tmp)
            textTests()
            keycodeTests()
            macroTests()
            layoutTests()
            deviceInfoTests()
            scheduleTests()
            modelTests()
            storeTests()
            localizationTests()
        }
        try? FileManager.default.removeItem(at: tmp)
        let (p, f) = MainActor.assumeIsolated { (T.passed, T.failed) }
        print("\n\(f == 0 ? "✅" : "❌") \(p) passed, \(f) failed")
        exit(f == 0 ? 0 : 1)
    }

    // MARK: localization

    @MainActor static func localizationTests() {
        T.begin("Ngôn ngữ")
        let n = 3, name = "Ảnh"
        let a: LS = "Đã gửi \(n) lần"
        T.eq(a.key, "Đã gửi %@ lần", "interpolation becomes %@ in the key")
        T.eq(a.args, ["3"], "interpolated values are kept as arguments")
        let b: LS = "\(n)% · \(name)"
        T.eq(b.key, "%@%% · %@", "literal % is escaped only in interpolated keys")
        let c: LS = "%.1f giây"
        T.eq(c.key, "%.1f giây", "plain literal is the key as written")
        T.eq(L("Đã gửi \(n) lần"), "Đã gửi 3 lần", "missing translation falls back to Vietnamese")
        T.eq(Lang.format("Sent %@ times", ["3"]), "Sent 3 times", "%@ substitution")
        T.eq(Lang.format("%2$@ → %1$@", ["a", "b"]), "b → a", "positional %N$@ substitution")
        T.eq(Lang.format("%@%% done", ["50"]), "50% done", "%% becomes %")
        T.eq(Lang.format("%@ %@", ["x"]), "x ", "missing argument is empty, not a crash")
        T.check(Lang.available.contains { $0.code == "vi" } && Lang.available.count >= 5, "language list")
    }

    // MARK: protocol

    @MainActor static func protocolTests() {
        T.begin("Giao thức LCD")
        func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined() }
        // Vectors cross-checked against yunlcd and the Windows DLL.
        T.eq(hex(LCD.inner(16, 1, [1])), "a55a100001c5b101", "inner picture header")
        T.eq(hex(LCD.inner(12, 0x7800)), "a55a0c7800c393", "inner 30720-byte data header")
        T.eq(hex(LCD.inner(9, 3)), "a55a090003c3e1", "inner time header")
        T.eq(hex(LCD.crc16Modbus([0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39])), "4b37", "CRC16/MODBUS check value")
        T.eq(LCD.chunk, 56, "payload per report")
        T.eq(LCD.screens[LCD.al80PID]!.w * LCD.screens[LCD.al80PID]!.h * 2, 0x7800, "AL80 frame size matches DLL (0x7800)")
        T.check(LCD.reportID0PIDs.contains(LCD.al80PID), "AL80 uses report ID 0")
        T.eq(AnimationTarget.gif.frameLimit, 160, "GIF page limit")
        T.eq(AnimationTarget.boot.frameLimit, 64, "boot limit")
        T.eq(AnimationTarget.home.frameLimit, 42, "home limit")
    }

    // MARK: rendering

    @MainActor static func renderTests() {
        T.begin("Dựng ảnh / RGB565")
        let red = solid(40, 40, 1, 0, 0)
        let fit = Renderer.render(red, RenderOptions(width: 96, height: 160, fit: .fit, rotation: 0))
        T.eq(fit.rgb565.count, 96 * 160 * 2, "frame byte count")
        T.eq(px(fit, 48, 80), 0xF800, "centre is pure red in RGB565 BE")
        T.eq(px(fit, 48, 2), 0x0000, "fit letterboxes top with black")
        let fill = Renderer.render(red, RenderOptions(width: 96, height: 160, fit: .fill, rotation: 0))
        T.eq(px(fill, 48, 2), 0xF800, "fill covers top edge")
        T.eq(px(fill, 1, 1), 0xF800, "fill covers corner")
        let st = Renderer.render(solid(10, 10, 0, 1, 0), RenderOptions(width: 96, height: 160, fit: .stretch, rotation: 0))
        T.eq(px(st, 0, 0), 0x07E0, "stretch: green corner")
        T.eq(px(Renderer.render(solid(4, 4, 0, 0, 1), RenderOptions(width: 96, height: 160, fit: .stretch, rotation: 0)), 5, 5), 0x001F, "blue = 0x001F")

        let wide = solid(200, 100, 1, 1, 1)
        let r1 = Renderer.rotate(wide, quarterTurns: 1)
        T.eq([r1.width, r1.height], [100, 200], "rotate 90° swaps size")
        let r2 = Renderer.rotate(wide, quarterTurns: 2)
        T.eq([r2.width, r2.height], [200, 100], "rotate 180° keeps size")
        T.check(Renderer.rotate(wide, quarterTurns: 0) === wide, "rotate 0° returns same image")

        // Orientation: top half red / bottom half blue must stay top/bottom after render (rows are top-first).
        let ctx = CGContext(data: nil, width: 96, height: 160, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 96, height: 80))
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 80, width: 96, height: 80))
        let tb = Renderer.render(ctx.makeImage()!, RenderOptions(width: 96, height: 160, fit: .fit, rotation: 0))
        T.eq(px(tb, 10, 10), 0xF800, "top of output is the top of the image (red)")
        T.eq(px(tb, 10, 150), 0x001F, "bottom of output is blue")

        let idx = Renderer.sampleIndices(count: 300, limit: 160)
        T.eq(idx.count, 160, "sample count")
        T.eq(idx.first, 0, "sample starts at 0")
        T.check(zip(idx, idx.dropFirst()).allSatisfy { $0 < $1 }, "samples strictly increasing")
        T.eq(Renderer.sampleIndices(count: 10, limit: 160), Array(0..<10), "no sampling under limit")
        T.eq(Renderer.thumbnail(solid(400, 200, 1, 0, 0), box: 72).width, 72, "thumbnail fits box")
    }

    // MARK: loading & combining

    @MainActor static func loaderTests(_ tmp: URL) {
        T.begin("Đọc file / ghép ảnh")
        let gifURL = tmp.appendingPathComponent("a.gif")
        writeGIF((0..<5).map { i in solid(30, 30, CGFloat(i) / 4, 0, 0) }, delay: 0.05, gifURL)
        let png1 = tmp.appendingPathComponent("1.png"), png2 = tmp.appendingPathComponent("2.png")
        writePNG(solid(20, 20, 0, 1, 0), png1)
        writePNG(solid(20, 20, 0, 0, 1), png2)
        do {
            let g = try MediaLoader.load(gifURL)
            T.eq(g.frames.count, 5, "GIF frame count")
            T.check(abs(g.frames[0].delay - 0.05) < 0.001, "GIF delay read")
            T.eq(g.suggestedFPS, 20, "fps from delay")
            T.check(g.isAnimated, "GIF is animated")

            let c = try MediaLoader.load([png1, gifURL, png2], stillDelay: 1.5)
            T.eq(c.frames.count, 7, "combined frame count")
            T.eq(c.frames[0].delay, 1.5, "still image gets still delay when combining")
            T.check(abs(c.frames[1].delay - 0.05) < 0.001, "GIF frames keep own delay")
            T.eq(c.name, "3 file ghép", "combined name")

            let single = try MediaLoader.load([png1])
            T.eq(single.frames.count, 1, "single still")
            T.eq(single.frames[0].delay, 0.1, "single still keeps default delay")
            T.check(!single.isAnimated, "still is not animated")
        } catch {
            T.check(false, "loader threw \(error)")
        }
        let bad = tmp.appendingPathComponent("bad.png")
        try? Data("not an image".utf8).write(to: bad)
        T.check((try? MediaLoader.load([bad])) == nil, "garbage file is rejected")
        T.check((try? MediaLoader.load([bad, png1]))?.frames.count == 1, "bad file skipped when combining")
    }

    // MARK: text generator

    @MainActor static func textTests() {
        T.begin("Tạo chữ / sticker")
        var s = TextSpec()
        s.text = "Xin chào 👋"
        T.eq(TextRenderer.frames(s, screen: (96, 160), limit: 160).count, 1, "still = 1 frame")
        s.motion = .blink
        T.eq(TextRenderer.frames(s, screen: (96, 160), limit: 160).count, 2, "blink = 2 frames")
        s.motion = .bounce
        T.eq(TextRenderer.frames(s, screen: (96, 160), limit: 160).count, 16, "bounce = 16 frames")
        T.eq(TextRenderer.frames(s, screen: (96, 160), limit: 10).count, 10, "bounce respects limit")
        s.motion = .left
        s.speed = 1
        s.text = String(repeating: "Rất dài ", count: 30)
        let left = TextRenderer.frames(s, screen: (96, 160), limit: 160)
        T.check(left.count <= 160 && left.count > 100, "long marquee clamped to limit (\(left.count))")
        s.motion = .still
        s.landscape = true
        let land = TextRenderer.frames(s, screen: (96, 160), limit: 160)[0]
        T.eq([land.width, land.height], [160, 96], "landscape canvas")
        s.landscape = false
        s.home = true
        let home = TextRenderer.frames(s, screen: (96, 160), limit: 42)[0]
        T.eq([home.width, home.height], [96, 64], "home canvas")
        s.text = ""
        T.eq(TextRenderer.frames(s, screen: (96, 160), limit: 42).count, 1, "empty text still renders")
        var big = TextSpec(); big.text = "AL80 ✨ macOS"; big.size = 40
        let fitted = TextRenderer.fitted(big, w: 96, h: 160)
        T.check(fitted.size < 40 && fitted.size >= 8, "long word shrinks font (\(fitted.size))")
        var small = TextSpec(); small.text = "Hi"; small.size = 20
        T.eq(TextRenderer.fitted(small, w: 96, h: 160).size, 20, "short text keeps its size")
        big.motion = .left
        T.eq(TextRenderer.fitted(big, w: 96, h: 160).size, 40, "marquee is never shrunk")
    }

    // MARK: keycodes

    @MainActor static func macroTests() {
        T.begin("Macro & mã nâng cao")
        let m: [MacroStep] = [.text("git status\n"), .delay(250)] + Macros.shortcut(mods: [0xE3, 0xE1], key: 0x21)
        let bytes = Macros.encode(m)
        T.eq(Array(bytes.prefix(11)), Array("git status\n".utf8), "text is plain ASCII")
        T.eq(Array(bytes[11..<18]), [0x01, 0x04, 0x32, 0x35, 0x30, 0x7C, 0x01], "delay = 01 04 digits '|'")
        T.eq(Array(bytes.suffix(15)), [0x01, 0x02, 0xE3, 0x01, 0x02, 0xE1, 0x01, 0x01, 0x21, 0x01, 0x03, 0xE1, 0x01, 0x03, 0xE3],
             "shortcut = down mods, tap, up mods reversed")
        T.check(!bytes.contains(0), "no terminator inside a macro")
        T.eq(Macros.decode(bytes[...]), m, "decode(encode(x)) == x")
        T.eq(Macros.encode([.text("Xin chào ✓")]), Array("Xin cho ".utf8), "non-ASCII is dropped")

        let all: [[MacroStep]] = [[.tap(0x04)], [], [.text("hi")]]
        var buf = Macros.encode(all: all)
        T.eq(buf, [0x01, 0x01, 0x04, 0, 0, 0x68, 0x69, 0], "macros joined with 00")
        T.eq(Macros.usedLength(buf + [0, 0, 0], count: 3), 8, "used length stops at the last terminator")
        buf += [0x41, 0x42, 0]                        // a 4th macro the editor does not show
        T.eq(Macros.decode(buffer: buf, count: 3), all, "buffer split into count macros")
        T.eq(Macros.decode(buffer: [0x41], count: 2), [[], []], "unterminated buffer gives empty macros")
        T.eq(Macros.decode([0x01, 0x05, 0x10, 0x52][...]), [.raw([0x01, 0x05, 0x10, 0x52])], "16-bit action kept raw")
        T.eq(Macros.encode([.raw([0x01, 0x05, 0x10, 0x52])]), [0x01, 0x05, 0x10, 0x52], "raw written back unchanged")

        let old = [UInt8](repeating: 0, count: 60)
        var new = old; new[30] = 1
        T.eq(Macros.changedChunks(old: old, new: new), [28], "only the changed 28-byte chunk")
        T.eq(Macros.changedChunks(old: Array(old.prefix(10)), new: old), [0, 28, 56], "chunks past the old data are written")

        T.eq(KeyBuilder.make(.combo, mods: [.gui, .shift], key: 0x21, layer: 0), 0x0A21, "Cmd+Shift+4")
        T.eq(KeyBuilder.make(.modTap, mods: [.ctrl], key: 0x29, layer: 0), 0x2129, "MT(Ctrl, Esc)")
        T.eq(KeyBuilder.make(.modTap, mods: [.ctrl, .right], key: 0x29, layer: 0), 0x3129, "MT(RCtrl, Esc)")
        T.eq(KeyBuilder.make(.layerTap, mods: [], key: 0x2C, layer: 2), 0x422C, "LT(2, Space)")
        T.eq(KeyBuilder.make(.oneShotMod, mods: [.shift], key: 0, layer: 0), 0x52A2, "OSM(Shift)")
        T.eq(KeyBuilder.make(.combo, mods: [], key: 0x04, layer: 0), nil, "combo needs a modifier")
        T.eq(Keycodes.label(0x52A2), "OSShift", "OSM label")
        for c: UInt16 in [0x0A21, 0x3129, 0x422C, 0x52A2] {
            let p = KeyBuilder.parse(c)!
            T.eq(KeyBuilder.make(p.kind, mods: p.mods, key: p.key, layer: p.layer), c, String(format: "parse/make 0x%04X", c))
        }
        T.check(Keycodes.macroKeys.allSatisfy { $0.entries.allSatisfy { $0.code >= 4 && $0.code <= 0xFF } }, "macro keys are 8-bit")
        T.eq(Keycodes.categories(layers: 4, macros: 3).last?.entries.count, 5, "macro list follows the keyboard's count")
    }

    @MainActor static func keycodeTests() {
        T.begin("Mã phím")
        T.eq(Keycodes.label(0x29), "Esc", "Esc")
        T.eq(Keycodes.label(0x04), "A", "A")
        T.eq(Keycodes.label(0x3A), "F1", "F1")
        T.eq(Keycodes.label(0x01), "▽", "transparent")
        T.eq(Keycodes.label(0x5221), "MO1", "MO(1)")
        T.eq(Keycodes.label(0x5262), "TG2", "TG(2)")
        T.eq(Keycodes.label(0x4105), "B/L1", "LT(1, B)")
        T.eq(Keycodes.label(0x082B), "Cmd+Tab", "GUI+Tab")
        T.eq(Keycodes.label(0x7E00 + 22), "HOM", "AL80 custom HOM")
        T.eq(Keycodes.label(0x7820), "RGB", "RGB toggle")
        T.eq(Keycodes.label(0x7703), "M3", "macro 3")
        T.eq(Keycodes.label(0x0321), "Ctrl+Shift+4", "modded key formatting")
        T.eq(Keycodes.label(0x1234), "RShift+'", "right-mod formatting")
        T.check(Keycodes.isBlocked(0x7C00), "QK_BOOT blocked")
        T.check(!Keycodes.isBlocked(0x29), "Esc not blocked")
        let cats = Keycodes.categories(layers: 4)
        let all = cats.flatMap(\.entries)
        T.check(!all.contains { Keycodes.isBlocked($0.code) }, "picker never offers blocked codes")
        T.check(all.contains { $0.code == 0x5223 }, "layer category has MO3 for 4 layers")
        T.check(!all.contains { $0.code == 0x5224 }, "no MO4 when only 4 layers")
        T.check(all.allSatisfy { !$0.title.isEmpty }, "every entry has a description")
    }

    // MARK: device info parsing

    @MainActor static func deviceInfoTests() {
        T.begin("Thông tin thiết bị")
        // row 0 col 0 (Esc) and row 2 col 14 pressed: 2 bytes per row, MSB first, after [02 03 offset]
        var r = [UInt8](repeating: 0, count: 32)
        r[0] = 0x02; r[1] = 0x03
        r[3] = 0x00; r[4] = 0x01                 // row 0 = 0x0001 -> col 0
        r[3 + 2 * 2] = 0x40; r[4 + 2 * 2] = 0x00 // row 2 = 0x4000 -> col 14
        T.eq(LCDDevice.parseMatrix(r, rows: 6, cols: 15), [0, 2 * 15 + 14], "matrix bits → keys")
        T.eq(LCDDevice.parseMatrix([0x02, 0x03, 0x00], rows: 6, cols: 15), [], "short reply → nothing pressed")
        var info = LCDDevice.Info()
        info.firmware = 0x0119
        T.eq(info.firmwareText, "1.19", "bcdDevice formatting")
    }

    // MARK: schedule

    @MainActor static func scheduleTests() {
        T.begin("Lịch tự động")
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        func d(_ s: String) -> Date {   // "yyyy-MM-dd HH:mm"
            let f = DateFormatter(); f.calendar = cal; f.timeZone = cal.timeZone; f.dateFormat = "yyyy-MM-dd HH:mm"
            return f.date(from: s)!
        }
        // 2026-11-30 is a Monday
        T.eq(ScheduleLogic.isoWeekday(d("2026-11-30 10:00"), cal), 1, "Monday = 1")
        T.eq(ScheduleLogic.isoWeekday(d("2026-12-06 10:00"), cal), 7, "Sunday = 7")

        var r = ScheduleRule(hour: 8, minute: 0, weekdays: [1, 2, 3, 4, 5])
        T.check(!ScheduleLogic.isDue(r, now: d("2026-11-30 07:59"), cal), "not due before time")
        T.check(ScheduleLogic.isDue(r, now: d("2026-11-30 08:00"), cal), "due at time")
        T.check(ScheduleLogic.isDue(r, now: d("2026-11-30 19:00"), cal), "still due within 12h catch-up")
        T.check(!ScheduleLogic.isDue(r, now: d("2026-11-30 20:30"), cal), "missed after catch-up window")
        r.lastRun = d("2026-11-30 08:01")
        T.check(!ScheduleLogic.isDue(r, now: d("2026-11-30 09:00"), cal), "not due again after running")
        T.check(ScheduleLogic.isDue(r, now: d("2026-12-01 08:05"), cal), "due again next day")
        r.lastRun = nil
        T.check(!ScheduleLogic.isDue(r, now: d("2026-12-05 09:00"), cal), "Saturday excluded")
        var late = ScheduleRule(hour: 23, minute: 30, weekdays: Set(1...7))
        T.check(ScheduleLogic.isDue(late, now: d("2026-12-01 01:00"), cal), "late-night rule caught up after midnight")
        late.enabled = false
        T.check(!ScheduleLogic.isDue(late, now: d("2026-12-01 23:40"), cal), "disabled never due")

        T.eq(ScheduleLogic.nextRun(r, after: d("2026-11-30 07:00"), cal), d("2026-11-30 08:00"), "next run later today")
        T.eq(ScheduleLogic.nextRun(r, after: d("2026-12-04 09:00"), cal), d("2026-12-07 08:00"), "Friday after time → Monday")
        var none = r; none.weekdays = []
        T.eq(ScheduleLogic.nextRun(none, after: d("2026-11-30 07:00"), cal), nil, "no weekdays → no next run")

        let s = Store.shared
        let before = s.schedules.count
        s.addSchedule(ScheduleRule(itemID: nil, hour: 9))
        T.eq(s.schedules.count, before + 1, "schedule saved")
        s.updateSchedule(s.schedules.last!.id) { $0.minute = 15 }
        T.eq(s.schedules.last?.timeText, "09:15", "schedule updated")
        let json = (try? String(contentsOf: s.root.appendingPathComponent("schedules.json"), encoding: .utf8)) ?? ""
        T.check(json.contains("\"minute\" : 15"), "schedules.json persisted")
        s.deleteSchedule(s.schedules.last!.id)
        T.eq(s.schedules.count, before, "schedule deleted")
    }

    // MARK: layout

    @MainActor static func layoutTests() {
        T.begin("Sơ đồ phím AL80")
        let keys = AL80Layout.keys
        T.eq(keys.count, 80, "key count")
        T.eq(Set(keys.map { "\($0.row),\($0.col)" }).count, 80, "matrix positions unique")
        T.check(keys.allSatisfy { $0.row < AL80Layout.rows && $0.col < AL80Layout.cols }, "positions inside 6×15 matrix")
        T.check(abs(AL80Layout.width - 16) < 0.01, "board is 16u wide (\(AL80Layout.width))")
        T.eq(keys.filter(\.encoder).count, 1, "one rotary encoder")
        // Keys in the same row must not overlap.
        var overlap = false
        for a in keys { for b in keys where a.row == b.row && a.col < b.col && a.y == b.y {
            if a.x < b.x + b.w - 0.01 && b.x < a.x + a.w - 0.01 { overlap = true }
        } }
        T.check(!overlap, "no overlapping keys")
    }

    // MARK: model (frame editing, profiles, estimates)

    @MainActor static func modelTests() {
        T.begin("Sửa khung / model")
        let m = AppModel()
        let frames = (0..<6).map { i in Frame(solid(20, 20, CGFloat(i) / 5, 0, 0), delay: 0.1) }
        let ids = frames.map(\.id)
        func order() -> [Int] { (m.media?.frames ?? []).map { f in ids.firstIndex(of: f.id) ?? -1 } }
        m.media = Media(name: "t", frames: frames)
        m.kind = .animation

        m.selection = [ids[1], ids[3]]
        m.deleteSelected(device: nil)
        T.eq(order(), [0, 2, 4, 5], "delete selected")
        m.undo(device: nil)
        T.eq(order(), [0, 1, 2, 3, 4, 5], "undo restores")

        m.selection = [ids[2], ids[3]]
        m.keepSelected(device: nil)
        T.eq(order(), [2, 3], "keep selected")
        m.undo(device: nil)

        m.selection = [ids[2]]
        m.trimBefore(device: nil)
        T.eq(order(), [2, 3, 4, 5], "trim before")
        m.undo(device: nil)
        m.selection = [ids[3]]
        m.trimAfter(device: nil)
        T.eq(order(), [0, 1, 2, 3], "trim after")
        m.undo(device: nil)

        m.selection = [ids[1], ids[2]]
        m.moveSelected(by: 1, device: nil)
        T.eq(order(), [0, 3, 1, 2, 4, 5], "move right keeps block order")
        m.moveSelected(by: -1, device: nil)
        m.moveSelected(by: -1, device: nil)
        T.eq(order(), [1, 2, 0, 3, 4, 5], "move left twice")
        m.moveSelected(by: -1, device: nil)
        T.eq(order(), [1, 2, 0, 3, 4, 5], "cannot move past start")
        m.undo(device: nil); m.undo(device: nil); m.undo(device: nil); m.undo(device: nil)
        T.eq(order(), [0, 1, 2, 3, 4, 5], "multi-step undo")

        m.selection = [ids[0]]
        m.duplicateSelected(device: nil)
        T.eq(m.media?.frames.count, 7, "duplicate adds a frame")
        T.check(m.media?.frames[0].id != m.media?.frames[1].id, "duplicate gets its own id")
        m.undo(device: nil)

        m.reverse(device: nil)
        T.eq(order(), [5, 4, 3, 2, 1, 0], "reverse")
        m.undo(device: nil)

        m.fps = 20
        m.halve(device: nil)
        T.eq(order(), [0, 2, 4], "halve keeps every other frame")
        T.eq(m.fps, 10, "halve halves fps")
        T.check(abs((m.media?.frames[0].delay ?? 0) - 0.2) < 0.0001, "halve doubles delay")
        m.undo(device: nil)

        m.selectAll()
        m.deleteSelected(device: nil)
        T.eq(m.media?.frames.count, 6, "deleting every frame is refused")

        // Drag reorder
        m.beginDrag(ids[0])
        m.dragOver(ids[3])
        m.endDrag(device: nil)
        T.eq(order(), [1, 2, 3, 0, 4, 5], "drag first frame onto 4th")
        m.undo(device: nil)
        T.eq(order(), [0, 1, 2, 3, 4, 5], "undo drag")

        // Rendering respects the frame limit
        m.target = .home
        m.rerender(device: nil)
        T.check(T.wait { m.preview.count == 6 }, "preview rendered (\(m.preview.count))")
        T.eq([m.preview.first?.image.width ?? 0, m.preview.first?.image.height ?? 0], [96, 64], "home target renders 96×64")
        m.kind = .picture
        m.rerender(device: nil)
        T.check(T.wait { m.preview.count == 1 }, "picture renders only first frame")
        T.eq(m.keptIndices, [0], "kept index for picture")

        // Estimates
        let est = m.estimatedSeconds(device: nil)
        T.check(est > 0.5 && est < 10, "picture estimate sane (\(est))")
        m.kind = .animation; m.target = .gif
        m.rerender(device: nil)
        _ = T.wait { m.preview.count == 6 }
        let estA = m.estimatedSeconds(device: nil)
        T.check(estA > est, "animation estimate larger (\(estA))")
        T.eq(formatDuration(42), "42 giây", "format seconds")
        T.eq(formatDuration(120), "2 phút", "format minutes")
        T.eq(formatDuration(135), "2 phút 15 giây", "format min+sec")

        // Profiles round-trip
        m.kind = .animation; m.target = .boot; m.fit = .fill; m.rotation = 3; m.fps = 24; m.stillDelay = 2.5; m.replacePicture = false
        let p = m.currentProfile(named: "x")
        m.kind = .picture; m.target = .gif; m.fit = .fit; m.rotation = 0; m.fps = 5; m.stillDelay = 1; m.replacePicture = true
        m.apply(p, device: nil)
        T.check(m.kind == .animation && m.target == .boot && m.fit == .fill && m.rotation == 3 && m.fps == 24
                && m.stillDelay == 2.5 && !m.replacePicture, "profile apply restores every setting")

        // Generated text media
        m.useGenerated(frames: [solid(160, 96, 1, 0, 0)], fps: 15, home: false, landscape: true, name: "chữ", device: nil)
        T.eq(m.kind, .picture, "single generated frame = picture")
        T.eq(m.rotation, 1, "landscape text sets rotation 90°")
        m.useGenerated(frames: [solid(96, 64, 1, 0, 0), solid(96, 64, 0, 1, 0)], fps: 15, home: true, landscape: false, name: "h", device: nil)
        T.check(m.kind == .animation && m.target == .home, "home text goes to home target")

        // Toasts
        m.notify("xin chào")
        T.eq(m.toast?.text, "xin chào", "toast shown")
    }

    // MARK: store

    @MainActor static func storeTests() {
        T.begin("Thư viện / lịch sử / profile")
        let s = Store.shared
        T.check(s.root.path.contains("al80-selftest"), "store uses the temporary folder")
        T.eq(s.items.count, 0, "starts empty")
        let frames = [solid(96, 160, 1, 0, 0), solid(96, 160, 0, 1, 0), solid(96, 160, 0, 0, 1)]
        guard let item = s.addItem(frames: frames, name: "gif test", kind: "animation", target: 1, fps: 12, uploaded: true) else {
            T.check(false, "addItem failed"); return
        }
        T.eq(item.frameCount, 3, "frame count stored")
        T.eq(item.uploads, 1, "uploaded item counts once")
        let dir = s.root.appendingPathComponent("items/\(item.id.uuidString)")
        let pngs = (try? FileManager.default.contentsOfDirectory(atPath: dir.path))?.filter { $0.hasSuffix(".png") } ?? []
        T.eq(pngs.count, 3, "PNG per frame on disk")
        T.eq(s.frames(for: item).count, 3, "frames load back")

        let json = (try? Data(contentsOf: s.root.appendingPathComponent("items.json"))).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        T.check(json.contains("gif test"), "items.json persisted")

        let still = s.addItem(frames: [frames[0]], name: "ảnh", kind: "picture", target: 1, fps: 1, uploaded: false)!
        T.eq(s.items.first?.id, still.id, "newest item first")
        T.eq(still.uploads, 0, "saved-only item has 0 uploads")
        s.markUploaded(item.id)
        T.eq(s.items.first?.id, item.id, "re-sent item moves to top")
        T.eq(s.item(item.id)?.uploads, 2, "upload counter increments")
        s.update(item.id) { $0.favorite = true; $0.name = "đổi tên" }
        T.check(s.item(item.id)?.favorite == true && s.item(item.id)?.name == "đổi tên", "update favorite + rename")

        let gif = s.root.appendingPathComponent("export.gif")
        do {
            try s.exportGIF(item, to: gif)
            let src = CGImageSourceCreateWithURL(gif as CFURL, nil)
            T.eq(src.map(CGImageSourceGetCount) ?? 0, 3, "exported GIF has 3 frames")
        } catch { T.check(false, "export GIF threw \(error)") }

        s.delete(still.id)
        T.check(s.item(still.id) == nil, "delete removes item")
        T.check(!FileManager.default.fileExists(atPath: s.root.appendingPathComponent("items/\(still.id.uuidString)").path), "delete removes files")

        T.check(!FileManager.default.fileExists(atPath: s.root.appendingPathComponent("history.json").path), "no history file")

        let m = AppModel()
        s.saveProfile(m.currentProfile(named: "Mặc định"))
        m.fps = 30
        s.saveProfile(m.currentProfile(named: "Mặc định"))
        T.eq(s.profiles.count, 1, "same-name profile replaced")
        T.eq(s.profiles.first?.fps, 30, "replaced profile has new values")
        s.saveProfile(m.currentProfile(named: "Khác"))
        T.eq(s.profiles.count, 2, "second profile")
        s.deleteProfile(s.profiles[0].id)
        T.eq(s.profiles.map(\.name), ["Khác"], "delete profile")

        let b = KeymapBackup(device: "AL80", layers: [["0,0": 0x29, "0,1": 0x3A], ["0,0": 0x01]])
        let url = s.saveKeymapBackup(b)
        let back = s.loadKeymapBackup(url)
        T.eq(back?.layers.count, 2, "keymap backup layers")
        T.eq(back?.layers[0]["0,0"], 0x29, "keymap backup values")
        T.check(s.keymapBackups().map(\.lastPathComponent).contains(url.lastPathComponent), "backup listed")
    }
}
