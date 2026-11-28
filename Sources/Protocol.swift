import Foundation
import IOKit.hid

// Protocol for the YUNZII AL80 built-in LCD (and related models).
// Derived from disassembling the official Windows tool (RgDeviceManage.dll)
// and cross-checked with yunlcd (https://codeberg.org/snokatt/yunlcd).
//
// Transport: vendor HID interface usage page 0xFF60 / usage 0x61.
// Each report (63 bytes after the report ID):
//   [0] op (0x40 info, 0x41 data, 0x42 finish)
//   [1..2] offset (LE)   [3] chunk length   [4..5] byte sum of all 63 bytes (LE)
//   [6] 0                [7..62] payload (<= 56 bytes)
// Inner messages: A5 5A cmd lenHi lenLo crcHi crcLo payload  (CRC16/Modbus over cmd+len)

enum LCD {
    static let vendorIDs = [0x28E9, 0x379A]
    static let reportID0PIDs: Set<Int> = [12545, 12463, 12690, 12724, 12732, 12744]
    static let screens: [Int: (w: Int, h: Int)] = [
        12463: (96, 160),   // AL80
        2336: (128, 128), 12545: (160, 96), 12690: (128, 128), 12714: (160, 96),
        12724: (240, 135), 12732: (128, 128), 12689: (160, 80), 12744: (160, 96),
        12749: (128, 128), 12751: (240, 135),
    ]
    static let al80PID = 12463

    static let reportLen = 63
    static let chunk = reportLen - 7

    static let opInfo: UInt8 = 0x40
    static let opData: UInt8 = 0x41
    static let opFinish: UInt8 = 0x42

    static func crc16Modbus(_ data: [UInt8]) -> [UInt8] {
        var n: UInt16 = 0xFFFF
        for b in data {
            n ^= UInt16(b)
            for _ in 0..<8 { n = (n & 1) != 0 ? (n >> 1) ^ 0xA001 : n >> 1 }
        }
        return [UInt8(n >> 8), UInt8(n & 0xFF)]
    }

    static func inner(_ cmd: UInt8, _ length: Int, _ payload: [UInt8] = []) -> [UInt8] {
        let hdr: [UInt8] = [cmd, UInt8((length >> 8) & 0xFF), UInt8(length & 0xFF)]
        return [0xA5, 0x5A] + hdr + crc16Modbus(hdr) + payload
    }
}

enum AnimationTarget: Int, CaseIterable, Identifiable {
    case boot = 0, gif = 1, home = 2
    var id: Int { rawValue }
    var frameLimit: Int { [64, 160, 42][rawValue] }
    var title: String {
        switch self {
        case .gif: return "Trang GIF"
        case .boot: return "Khởi động"
        case .home: return "Góc màn Home"
        }
    }
}

struct LCDError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func cancel() { lock.lock(); value = true; lock.unlock() }
}

/// One opened LCD interface. All send methods block and must run off the main thread;
/// input reports arrive on the main run loop (scheduled by the HID manager).
final class LCDDevice: @unchecked Sendable {
    let device: IOHIDDevice
    let pid: Int
    let name: String
    let reportID: UInt8
    let size: (w: Int, h: Int)
    var log: (String) -> Void = { _ in }
    var verbose = false
    var cancel: CancelFlag?
    /// All blocking device I/O runs serially on this queue.
    let io = DispatchQueue(label: "al80.device.io")
    let locationID: Int

    private let inBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
    private let cond = NSCondition()
    private var replies: [[UInt8]] = []

    init(device: IOHIDDevice) {
        self.device = device
        pid = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int) ?? 0
        name = (IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String) ?? "Keyboard"
        reportID = LCD.reportID0PIDs.contains(pid) ? 0 : 6
        size = LCD.screens[pid] ?? (96, 160)
        locationID = (IOHIDDeviceGetProperty(device, kIOHIDLocationIDKey as CFString) as? Int) ?? 0
        IOHIDDeviceRegisterInputReportCallback(device, inBuf, 64, { ctx, _, _, _, _, report, len in
            guard let ctx else { return }
            let me = Unmanaged<LCDDevice>.fromOpaque(ctx).takeUnretainedValue()
            me.received(Array(UnsafeBufferPointer(start: report, count: len)))
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    func invalidate() {
        IOHIDDeviceRegisterInputReportCallback(device, inBuf, 64, nil, nil)
    }

    deinit { inBuf.deallocate() }

    private func received(_ r: [UInt8]) {
        cond.lock(); replies.append(r); cond.signal(); cond.unlock()
    }

    // MARK: transport

    private func xfer(op: UInt8, offset: Int, chunk: ArraySlice<UInt8>, lenByte: Int) throws {
        if cancel?.isCancelled == true { throw LCDError(message: "Đã huỷ") }
        var buf = [UInt8](repeating: 0, count: LCD.reportLen)
        buf[0] = op
        buf[1] = UInt8(offset & 0xFF)
        buf[2] = UInt8((offset >> 8) & 0xFF)
        buf[3] = UInt8(lenByte & 0xFF)
        buf.replaceSubrange(7..<(7 + chunk.count), with: chunk)
        let s = buf.reduce(0) { ($0 + Int($1)) & 0xFFFF }
        buf[4] = UInt8(s & 0xFF)
        buf[5] = UInt8((s >> 8) & 0xFF)
        if verbose { log("> " + buf.map { String(format: "%02x", $0) }.joined()) }

        // Same framing as hidapi on macOS: report ID 0 is not part of the buffer.
        let report = reportID == 0 ? buf : [reportID] + buf

        // If a reply goes missing (firmware busy with flash), resend the same packet:
        // it carries its own offset, so a resend just rewrites the same bytes.
        for attempt in 0..<4 {
            if attempt > 0 {
                trace("timeout op=\(String(format: "%02x", op)) off=\(offset), resend #\(attempt)")
                if cancel?.isCancelled == true { throw LCDError(message: "Đã huỷ") }
            }
            cond.lock(); replies.removeAll(); cond.unlock()

            var res: IOReturn = kIOReturnError
            for _ in 0..<20 {   // firmware ignores writes briefly while busy writing flash
                res = report.withUnsafeBufferPointer {
                    IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(reportID), $0.baseAddress!, $0.count)
                }
                if res == kIOReturnSuccess { break }
                trace(String(format: "write failed 0x%08x", res))
                Thread.sleep(forTimeInterval: 0.25)
            }
            if res != kIOReturnSuccess {
                throw LCDError(message: String(format: "Ghi HID thất bại (0x%08x)", res))
            }
            trace("> " + hex(buf.prefix(12)))
            if waitReply(op: buf[0], offLo: buf[1], timeout: attempt == 0 ? 2.0 : 3.0) { return }
        }
        throw LCDError(message: String(format: "Bàn phím không phản hồi (op 0x%02x, offset %d) — xem ~/Library/Logs/AL80Screen.log", op, offset))
    }

    private func waitReply(op: UInt8, offLo: UInt8, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        cond.lock(); defer { cond.unlock() }
        while true {
            while !replies.isEmpty {
                let r = replies.removeFirst()
                if verbose { log("< " + hex(r[...])) }
                traceLocked("< " + hex(r.prefix(12)))
                if r.count >= 2 && r[0] == op && r[1] == offLo { return true }
            }
            if !cond.wait(until: deadline) { return false }
        }
    }

    // MARK: diagnostics (last packets are dumped to ~/Library/Logs/AL80Screen.log on errors)

    private var ring: [String] = []
    private let ringLock = NSLock()
    private func hex(_ b: ArraySlice<UInt8>) -> String { b.map { String(format: "%02x", $0) }.joined() }
    private func traceLocked(_ s: String) { trace(s) }
    private func trace(_ s: String) {
        ringLock.lock()
        ring.append("\(Date().timeIntervalSince1970) \(s)")
        if ring.count > 60 { ring.removeFirst(ring.count - 60) }
        let isEvent = s.hasPrefix("timeout") || s.hasPrefix("write failed")
        let dump = isEvent ? ring.joined(separator: "\n") + "\n---\n" : nil
        ringLock.unlock()
        if let dump { appendLog(dump) }
    }
    private func appendLog(_ s: String) {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/AL80Screen.log")
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(Data(s.utf8)); try? h.close()
        } else {
            try? Data(s.utf8).write(to: url)
        }
    }

    /// Raw VIA request on the same interface; returns the reply whose first two bytes echo the request
    /// (or 0xFF = unhandled command).
    func viaRequest(_ bytes: [UInt8], timeout: TimeInterval = 1.0) throws -> [UInt8] {
        if cancel?.isCancelled == true { throw LCDError(message: "Đã huỷ") }
        var buf = [UInt8](repeating: 0, count: LCD.reportLen)
        buf.replaceSubrange(0..<bytes.count, with: bytes)
        let report = reportID == 0 ? buf : [reportID] + buf
        cond.lock(); replies.removeAll(); cond.unlock()
        let res = report.withUnsafeBufferPointer {
            IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(reportID), $0.baseAddress!, $0.count)
        }
        if res != kIOReturnSuccess { throw LCDError(message: String(format: "Ghi HID thất bại (0x%08x)", res)) }
        let deadline = Date().addingTimeInterval(timeout)
        cond.lock(); defer { cond.unlock() }
        while true {
            while !replies.isEmpty {
                let r = replies.removeFirst()
                let echo = bytes.count == 1 ? r[0] == buf[0] : (r[0] == buf[0] && r[1] == buf[1])
                if r.count >= 2 && (echo || r[0] == 0xFF) { return r }
            }
            if !cond.wait(until: deadline) {
                throw LCDError(message: String(format: "Không có phản hồi VIA (lệnh 0x%02x)", bytes[0]))
            }
        }
    }

    func send(_ op: UInt8, _ data: [UInt8]) throws {
        let n = max(1, (data.count + LCD.chunk - 1) / LCD.chunk)
        for i in 0..<n {
            let off = i * LCD.chunk
            let end = min(off + LCD.chunk, data.count)
            let last = i == n - 1
            try xfer(op: op, offset: off, chunk: data[off..<end], lenByte: last ? data.count - off : LCD.chunk)
        }
    }

    func finish() throws {
        try xfer(op: LCD.opFinish, offset: 0, chunk: [], lenByte: LCD.chunk)
    }

    // MARK: VIA (lighting / keymap)

    struct Lighting: Equatable {
        var brightness = 0, effect = 0, speed = 0, hue = 0, sat = 0
    }

    /// Reads a QMK lighting channel (2 = rgblight, 3 = rgb matrix). Returns nil if unsupported.
    func readLighting(channel: UInt8) throws -> Lighting? {
        var l = Lighting()
        for v: UInt8 in 1...4 {
            let r = try viaRequest([0x08, channel, v])
            if r[0] == 0xFF { return nil }
            switch v {
            case 1: l.brightness = Int(r[3])
            case 2: l.effect = Int(r[3])
            case 3: l.speed = Int(r[3])
            default: l.hue = Int(r[3]); l.sat = Int(r[4])
            }
        }
        return l
    }

    func setLighting(channel: UInt8, value: UInt8, _ data: [UInt8]) throws {
        let r = try viaRequest([0x07, channel, value] + data)
        if r[0] == 0xFF { throw LCDError(message: "Bàn phím không hỗ trợ lệnh đèn này") }
    }

    func saveLighting(channel: UInt8) throws {
        _ = try viaRequest([0x09, channel])
    }

    func layerCount() throws -> Int {
        let r = try viaRequest([0x11])
        return r[0] == 0x11 ? max(1, Int(r[1])) : 1
    }

    func keycode(layer: Int, row: Int, col: Int) throws -> UInt16 {
        let r = try viaRequest([0x04, UInt8(layer), UInt8(row), UInt8(col)])
        guard r[0] == 0x04, r.count >= 6 else { throw LCDError(message: "Không đọc được keymap") }
        return UInt16(r[4]) << 8 | UInt16(r[5])
    }

    func setKeycode(layer: Int, row: Int, col: Int, _ code: UInt16) throws {
        if Keycodes.isBlocked(code) { throw LCDError(message: "Mã phím này bị chặn để tránh làm hỏng bàn phím") }
        let r = try viaRequest([0x05, UInt8(layer), UInt8(row), UInt8(col), UInt8(code >> 8), UInt8(code & 0xFF)])
        if r[0] != 0x05 { throw LCDError(message: "Bàn phím từ chối ghi keymap") }
    }

    // MARK: commands

    enum Page: String, CaseIterable { case home, picture, gif }

    func switchPage(_ page: Page) throws {
        let cmd: UInt8 = [Page.home: 11, .picture: 13, .gif: 15][page]!
        try send(LCD.opInfo, LCD.inner(cmd, 0))
        try finish()
    }

    func syncTime(_ now: Date = Date()) throws {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday], from: now)
        let isoWeekday = ((c.weekday! + 5) % 7) + 1    // Mon=1 ... Sun=7
        let hms: [UInt8] = [UInt8(c.hour!), UInt8(c.minute!), UInt8(c.second!)]
        let ymd: [UInt8] = [UInt8(c.year! % 100), UInt8(isoWeekday), UInt8(c.month!), UInt8(c.day!)]
        for _ in 0..<3 {
            try send(LCD.opInfo, LCD.inner(9, 3)); try send(LCD.opData, hms); try finish()
            try send(LCD.opInfo, LCD.inner(10, 4)); try send(LCD.opData, ymd); try finish()
        }
    }

    func clearPicture(times: Int = 1) throws {
        for _ in 0..<times {
            try send(LCD.opInfo, LCD.inner(14, 0))
            try finish()
        }
    }

    func clearAnimation() throws {
        try send(LCD.opInfo, LCD.inner(18, 1, [1, 0])); try finish()
        try send(LCD.opInfo, LCD.inner(19, 2, [1, 0])); try finish()
    }

    func uploadPicture(_ pixels: [UInt8]) throws {
        try send(LCD.opInfo, LCD.inner(16, 1, [1]))
        Thread.sleep(forTimeInterval: 0.3)
        try send(LCD.opData, LCD.inner(12, pixels.count))
        try send(LCD.opData, pixels)
        try finish()
    }

    func uploadAnimation(_ frames: [[UInt8]], target: AnimationTarget, fps: Int,
                         progress: (Int, Int) -> Void) throws {
        let t = UInt8(target.rawValue)
        let frameLen = frames[0].count
        try send(LCD.opInfo, LCD.inner(18, 2, [t, 0]))
        try send(LCD.opData, LCD.inner(19, 2, [t, 0]))
        Thread.sleep(forTimeInterval: 0.03)
        let hdr17 = LCD.inner(17, frameLen)
        for (i, frame) in frames.enumerated() {
            progress(i, frames.count)
            try send(LCD.opData, LCD.inner(16, 3, [2, t, UInt8(i)]))
            Thread.sleep(forTimeInterval: i % 16 == 0 ? 3.0 : 0.03)
            try send(LCD.opData, hdr17)
            var off = 0
            while off < frame.count {
                try send(LCD.opData, Array(frame[off..<min(off + 1024, frame.count)]))
                Thread.sleep(forTimeInterval: 0.03)
                off += 1024
            }
        }
        progress(frames.count, frames.count)
        try send(LCD.opData, LCD.inner(18, 2, [t, UInt8(frames.count)]))
        Thread.sleep(forTimeInterval: 0.03)
        try send(LCD.opData, LCD.inner(19, 2, [t, UInt8(min(60, max(1, fps)))]))
        Thread.sleep(forTimeInterval: 0.03)
        try finish()
    }
}

/// Watches for supported keyboards (hot-plug aware).
final class HIDWatcher: ObservableObject {
    @Published private(set) var devices: [LCDDevice] = []
    @Published var selectedLocation: Int?

    /// The keyboard currently chosen in the UI (first one if none chosen).
    var device: LCDDevice? {
        devices.first { $0.locationID == selectedLocation } ?? devices.first
    }

    func displayName(_ d: LCDDevice) -> String {
        let same = devices.filter { $0.name == d.name }
        guard same.count > 1, let i = same.firstIndex(where: { $0 === d }) else { return d.name }
        return "\(d.name) #\(i + 1)"
    }

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))

    init() {
        let matches = LCD.vendorIDs.map {
            [kIOHIDVendorIDKey: $0, kIOHIDPrimaryUsagePageKey: 0xFF60, kIOHIDPrimaryUsageKey: 0x61] as CFDictionary
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matches as CFArray)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, dev in
            Unmanaged<HIDWatcher>.fromOpaque(ctx!).takeUnretainedValue().attach(dev)
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, dev in
            Unmanaged<HIDWatcher>.fromOpaque(ctx!).takeUnretainedValue().detach(dev)
        }, ctx)
        // Common modes so replies keep flowing while the user drags a slider etc.
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    private func attach(_ dev: IOHIDDevice) {
        guard !devices.contains(where: { $0.device == dev }) else { return }
        devices.append(LCDDevice(device: dev))
    }

    private func detach(_ dev: IOHIDDevice) {
        guard let i = devices.firstIndex(where: { $0.device == dev }) else { return }
        devices[i].invalidate()
        devices.remove(at: i)
    }
}
