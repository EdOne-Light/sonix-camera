import CLibUSB
import Foundation

struct BurnError: Error, LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

private struct AsicArch {
    let dspId, sfRdy, gpioOut, gpioOE, sfMode, sfCS, sfWData, sfRData, sfTrig: Int
}

private let asicArch = [
    AsicArch(dspId: 0x101F, sfRdy: 0x1084, gpioOut: 0x1006, gpioOE: 0x1007, sfMode: 0x1080,
             sfCS: 0x1091, sfWData: 0x1082, sfRData: 0x1083, sfTrig: 0x1081),
    AsicArch(dspId: 0x80F0, sfRdy: 0x8E04, gpioOut: 0x8201, gpioOE: 0x8202, sfMode: 0x8E00,
             sfCS: 0x8E11, sfWData: 0x8E02, sfRData: 0x8E03, sfTrig: 0x8E01),
]

private let chipTable: [UInt8: (romType: Int, arch: Int)] = {
    var t: [UInt8: (Int, Int)] = [:]
    for id in [0x15, 0x16, 0x22, 0x23, 0x25, 0x32, 0x33, 0x56, 0x70, 0x71, 0x75, 0x88, 0x90] { t[UInt8(id)] = (2, 0) }
    t[0x67] = (1, 0)
    for id in [0x76, 0x83, 0x87, 0x92] { t[UInt8(id)] = (3, 0) }
    t[0x85] = (3, 1)
    t[0x86] = (4, 1)
    return t
}()

private let romStringAddr = [0x9FF8, 0xD2B2, 0xDFF8, 0xBFF8, 0xC7F8, 0xAFF8]

private func hex(_ s: String) -> [UInt8] {
    let c = Array(s.replacingOccurrences(of: " ", with: ""))
    return stride(from: 0, to: c.count, by: 2).map { UInt8(String(c[$0...$0 + 1]), radix: 16)! }
}

// 每条 0x20 字节：[0:2] ROM 字符串地址 [2:6] 签名 [7] 版本
// [0x18] 版本按 >= 匹配 [0x1A] 需写 0x5F3~0x5FB 解保护 [0x1C] 支持 MemType 查询
private let romInfo: [[UInt8]] = [
    "f89f32323052300100 00c50300000000 00a0000000000000 0100000000000000",
    "f89f32323552300300 001d030000e801 00a0000000000000 0100000000000000",
    "f89f32353052300100 0030050000e801 00a0000000000000 0000000000000000",
    "f89f32353052300200 00f0050000e801 00a0000000000000 0100000000000000",
    "b2d232333052300100 0030050000e801 00e0000000000000 0000000000000000",
    "f8df32333052300200 00e0050000e801 00e0000000000000 0001000000000000",
    "f8df32333052300300 03f0050000e801 00e0000000000000 0101000000000000",
    "f8df32333152300100 01f0050000e801 00e0000000000000 0001000000000000",
    "f8df32313652300100 01f00500004801 00e0000000000000 0101010100000000",
    "f8bf32313552300100 00f0050000e801 00c0000000000000 0100000000000000",
    "f8bf32333652300100 0090060000e801 00c0000000000000 0000000000000000",
    "f8bf32333652300200 02f0050000e801 00c0000000000000 0101000000000000",
    "f8bf32353652300100 01f0050000e801 00c0000000000000 0101010000000000",
    "f8bf32333152300210 01f0050060e861 00c0000000000000 0101010000000000",
    "f8bf32363652300100 01f0050000e801 00c0000000000000 0101010000000000",
    "f8bf32373652300140 06f00500004801 00c0000000000000 0101010100000000",
    "f8bf32373552300130 05f00500004801 00c0000000000000 0101010100000000",
    "f8bf32393052300160 07f00500004801 00c0000000000000 0001010100000000",
    "f8bf32393052300261 20f00500004801 00c0000000000000 0101010101000000",
    "f8bf32383652300141 19f00500004801 00c0000000000000 0101010101010000",
    "f8bf32383852300142 21f00500004801 00c0000000000000 0101010101010000",
    "f8bf32383852300142 21f00500004801 00c0000000000000 0101010101010000",
    "f8bf32373052300143 22f00500004801 00c0000000000000 0101010101010000",
    "f8bf32373152300143 22f00500004801 00c0000000000000 0101010101010000",
    "f8bf32383052300145 23f00500004801 00c0000000000000 0101010101010000",
    "f8bf32383152300145 23f00500004801 00c0000000000000 0101010101010000",
    "f8c732333252300120 05f00500004801 00e0000000000000 0001010100000000",
    "f8c732333252300250 07f00500004801 00e0000000000000 0101010101010000",
    "f8af32373252300146 25f00500004801 00c0000000000000 0101010101010000",
    "f8af32373352300146 25f00500004801 00c0000000000000 0101010101010000",
    "f8af32373552300146 25f00500004801 00c0000000000000 0101010101010000",
    "f8af32383352300146 24f00500004801 00c0000000000000 0001010001000000",
    "f89f32393252300161 08f00500004801 00c0000000000000 0001010001000000",
    "f8af32383752300146 31f00500004801 00c0000000000000 0001010001000000",
    "f8af32363752300146 32f00500004801 00c0000000000000 0101010101010000",
    "f8af32373652300146 35f00500004801 00c0000000000000 0101010100000000",
    "f8af32383552300146 36f00500004801 00c0000000000000 0101010001000000",
    "f8af32383652300146 36f00500004801 00c0000000000000 0101010001000000",
].map(hex)

private let sfCmd0: [UInt8] = [0x03, 0x04, 0x03, 0x05, 0x03, 0x03, 0x04]

struct UsbDeviceInfo: Identifiable, Hashable {
    let vid: UInt16, pid: UInt16, bus: UInt8, addr: UInt8
    var id: String { "\(bus)-\(addr)" }
    var title: String { String(format: "%04x:%04x  bus %d  addr %d", vid, pid, bus, addr) }
}

enum Usb {
    static let vid: UInt16 = 0x0C45
    nonisolated(unsafe) private static var inited = false

    static func initOnce() throws {
        if inited { return }
        if libusb_init(nil) < 0 { throw BurnError("libusb 初始化失败") }
        inited = true
    }

    private static func withDevices<T>(_ body: ([OpaquePointer]) throws -> T) throws -> T {
        try initOnce()
        var list: UnsafeMutablePointer<OpaquePointer?>?
        let n = libusb_get_device_list(nil, &list)
        if n < 0 { throw BurnError("读取 USB 设备列表失败") }
        defer { libusb_free_device_list(list, 1) }
        var matched: [OpaquePointer] = []
        for i in 0..<n {
            guard let dev = list?[i] else { continue }
            var desc = libusb_device_descriptor()
            if libusb_get_device_descriptor(dev, &desc) == 0, desc.idVendor == vid { matched.append(dev) }
        }
        return try body(matched)
    }

    static func list() -> [UsbDeviceInfo] {
        (try? withDevices { devs in
            devs.map { dev in
                var desc = libusb_device_descriptor()
                libusb_get_device_descriptor(dev, &desc)
                return UsbDeviceInfo(vid: desc.idVendor, pid: desc.idProduct,
                                     bus: libusb_get_bus_number(dev), addr: libusb_get_device_address(dev))
            }
        }) ?? []
    }

    /// 打开 bus/addr 对应的设备。
    static func open(_ info: UsbDeviceInfo) throws -> OpaquePointer {
        try withDevices { devs in
            guard let dev = devs.first(where: {
                libusb_get_bus_number($0) == info.bus && libusb_get_device_address($0) == info.addr
            }) else { throw BurnError("设备已断开，请刷新设备列表") }
            var handle: OpaquePointer?
            let r = libusb_open(dev, &handle)
            guard r >= 0, let handle else { throw BurnError("打开设备失败: \(errName(r))") }
            return handle
        }
    }

    static func errName(_ r: Int32) -> String { String(cString: libusb_error_name(r)) }
}

final class SonixCam {
    private let h: OpaquePointer
    private var unit: UInt16 = 0x300
    private var arch = asicArch[0]
    private var romId = 0
    private let log: (String) -> Void

    init(handle: OpaquePointer, log: @escaping (String) -> Void) {
        h = handle
        self.log = log
    }

    // MARK: USB XU 访问
    @discardableResult
    private func xfer(_ reqType: UInt8, _ req: UInt8, _ value: UInt16, _ buf: inout [UInt8]) throws -> [UInt8] {
        let r = buf.withUnsafeMutableBufferPointer {
            libusb_control_transfer(h, reqType, req, value, unit, $0.baseAddress, UInt16($0.count), 1000)
        }
        if r < 0 { throw BurnError("libusb_control_transfer 失败: \(Usb.errName(r))") }
        return buf
    }

    private func out(_ value: UInt16, _ buf: inout [UInt8]) throws { try xfer(0x21, 0x01, value, &buf) }
    private func inp(_ value: UInt16, _ buf: inout [UInt8]) throws { try xfer(0xA1, 0x81, value, &buf) }

    private func asicRead(_ addr: Int) throws -> UInt8 {
        var buf: [UInt8] = [UInt8(addr & 0xFF), UInt8(addr >> 8), 0, 0xFF]
        try? out(0x100, &buf)
        try inp(0x100, &buf)
        return buf[2]
    }

    private func asicWrite(_ addr: Int, _ val: Int) throws {
        var buf: [UInt8] = [UInt8(addr & 0xFF), UInt8(addr >> 8), UInt8(val & 0xFF), 0]
        try out(0x100, &buf)
    }

    private func asicOr(_ addr: Int, _ mask: UInt8) throws {
        try asicWrite(addr, Int(try asicRead(addr) | mask))
    }

    private func bank(_ addr: Int, _ base: Int) -> Int {
        addr < 0x10000 ? base : addr < 0x20000 ? base + 0x10 : addr < 0x30000 ? base + 0x20 : base + 0x30
    }

    private func flashRead(_ addr: Int, _ n: Int = 8) throws -> [UInt8] {
        let n = min(n, 8)
        var buf = [UInt8](repeating: 0xFF, count: 11)
        buf[0] = UInt8(addr & 0xFF)
        buf[1] = UInt8((addr >> 8) & 0xFF)
        buf[2] = UInt8((bank(addr, 0x88) & 0xF0) | n)
        try? out(0x300, &buf)
        try inp(0x300, &buf)
        return Array(buf[3..<3 + n])
    }

    private func flashWrite(_ addr: Int, _ data: ArraySlice<UInt8>) throws {
        let n = min(data.count, 8)
        var buf = [UInt8](repeating: 0, count: 11)
        buf[0] = UInt8(addr & 0xFF)
        buf[1] = UInt8((addr >> 8) & 0xFF)
        buf[2] = UInt8((bank(addr, 0x08) & 0xF0) | n)
        for (i, b) in data.prefix(n).enumerated() { buf[3 + i] = b }
        try out(0x300, &buf)
    }

    private func romRead(_ addr: Int) throws -> [UInt8] {
        var buf = [UInt8](repeating: 0, count: 11)
        buf[0] = UInt8(addr & 0xFF)
        buf[1] = UInt8(addr >> 8)
        buf[2] = 8
        try? out(0x400, &buf)
        try inp(0x400, &buf)
        return Array(buf[3..<11])
    }

    // 部分芯片（如 SN9C286）不支持该查询，会 STALL，按 0 处理
    private func memType() -> UInt8 {
        var buf = [UInt8](repeating: 0, count: 11)
        return (try? xfer(0xA1, 0x81, 0x005, &buf))?[2] ?? 0
    }

    // MARK: 芯片识别
    private func chipRomType() throws -> (romType: Int, chip: UInt8) {
        for a in asicArch {
            let chip = try asicRead(a.dspId)
            if let (rom, idx) = chipTable[chip] {
                arch = asicArch[idx]
                return (rom, chip)
            }
        }
        return (0, 0)
    }

    func probe() throws -> (romType: Int, chip: UInt8, unit: Int) {
        for u: UInt16 in [0x300, 0x400] {
            unit = u
            guard let r = try? chipRomType(), r.romType != 0 else { continue }
            return (r.romType, r.chip, Int(u >> 8))
        }
        throw BurnError("无法访问 Sonix XU 单元，设备不是受支持的 Sonix ISP 摄像头")
    }

    private func readRomVersion() throws {
        var found: Int?
        search: for addr in romStringAddr {
            let data = try romRead(addr)
            for (i, info) in romInfo.enumerated() {
                if Int(info[0]) | Int(info[1]) << 8 != addr || Array(data[0..<4]) != Array(info[2..<6]) { continue }
                let ok = info[0x18] & 1 != 0 ? info[7] <= data[5] : info[7] == data[5]
                if ok { found = i; break search }
            }
        }
        guard var rid = found else { throw BurnError("读取 ASIC ROM 版本失败") }

        if rid == 0x0F { try asicOr(0x1185, 0x70) }
        if rid == 0x14 {
            if try asicRead(0x101F) == 0x89 {
                rid = 0x15
            } else {
                let oe = Int(try asicRead(0x1007) & 0xDF), o = Int(try asicRead(0x1006) | 0x20)
                try asicWrite(0x1007, oe)
                try asicWrite(0x1006, o)
                if try asicRead(0x1005) & 0x20 == 0 { try asicWrite(0x1006, o & 0xDF) }
            }
        }
        if rid == 0x17 {
            let r = try asicRead(0x100A), keep = r & 0x10
            try asicWrite(0x100A, Int(r & 0xEF))
            let chip = try asicRead(0x101F)
            try asicWrite(0x100A, Int((r & 0xEF) | keep))
            if chip == 0x70 { rid = 0x16 }
            let oe = Int(try asicRead(0x1007) & 0xF7), o = Int(try asicRead(0x1006) | 0x08)
            try asicWrite(0x1007, oe)
            try asicWrite(0x1006, o)
            if try asicRead(0x1005) & 0x08 != 0 {
                try asicWrite(0x1006, o & 0xF7)
            } else {
                let oe2 = Int(try asicRead(0x1007) & 0xEF), o2 = Int(try asicRead(0x1006) | 0x10)
                try asicWrite(0x1007, oe2)
                try asicWrite(0x1006, o2)
                if try asicRead(0x1005) & 0x10 == 0 && rid == 0x16 { try asicWrite(0x1006, o2 & 0xEF) }
            }
        }
        if rid == 0x19 {
            let r = try asicRead(0x100A), keep = r & 0x10
            try asicWrite(0x100A, Int(r & 0xEF))
            let chip = try asicRead(0x101F)
            try asicWrite(0x100A, Int((r & 0xEF) | keep))
            if chip == 0x80 { rid = 0x18 }
            let oe = Int(try asicRead(0x1007) & 0xF7), o = Int(try asicRead(0x1006) | 0x08)
            try asicWrite(0x1007, oe)
            try asicWrite(0x1006, o)
            if try asicRead(0x1005) & 0x08 != 0 { try asicWrite(0x1006, o & 0xF7) }
        }
        romId = rid
    }

    // MARK: SPI flash 控制器
    private func sfWaitReady() throws -> Bool {
        for _ in 0..<50 {
            if try asicRead(arch.sfRdy) & 1 != 0 { return true }
            Thread.sleep(forTimeInterval: 0.001)
        }
        return false
    }

    private func sfSend(_ byte: Int) throws -> Bool {
        try asicWrite(arch.sfWData, byte)
        try asicWrite(arch.sfTrig, 1)
        return try sfWaitReady()
    }

    /// 轮询状态寄存器（0x05）直到 BUSY 位清零。
    private func sfReadStatus() throws -> Bool {
        for _ in 0..<10000 {
            try asicWrite(arch.sfCS, 0)
            if try !sfSend(0x05) { return false }
            try asicWrite(arch.sfRData, 0)
            try asicWrite(arch.sfTrig, 2)
            if try !sfWaitReady() { return false }
            if try asicRead(arch.sfRData) & 1 == 0 {
                try asicWrite(arch.sfCS, 1)
                return true
            }
            Thread.sleep(forTimeInterval: 0.001)
        }
        return false
    }

    private func disableWriteProtect(flashType: Int) throws {
        try readRomVersion()
        let (romType, chip) = try chipRomType()
        if romType == 0 { throw BurnError("芯片类型识别失败") }
        let a = arch

        if romType == 2 {
            try asicOr(a.gpioOut, 0x1F)
            try asicOr(a.gpioOE, 0x1F)
        } else {
            try asicWrite(a.gpioOut, 0xFF)
            try asicWrite(a.gpioOE, 0xFF)
        }

        let cfg: UInt8
        switch chip {
        case 0x16: cfg = try flashRead(0x5834, 1)[0]
        case 0x32, 0x76: cfg = try flashRead(0xC034, 1)[0]
        case 0x33: cfg = try flashRead(0x000F, 1)[0]
        case 0x71, 0x85, 0x86: cfg = 0xFF
        case 0x75: cfg = try flashRead(0xB034, 1)[0]
        default: cfg = try flashRead(0x8034, 1)[0]
        }

        let info = romInfo[romId], rid = romId
        let mem = info[0x1C] & 1 != 0 ? memType() : 0
        let gpioNum = Int((cfg >> 4) & 7)
        let alt = ![0x1E, 0x1F, 0x20, 0x21].contains(rid) && (cfg & 0x0C) == 8
        let mode: Int
        if !alt { mode = Int(cfg & 3) }
        else if cfg & 3 == 2 { mode = 1 }
        else if cfg & 3 == 3 { mode = 2 }
        else { mode = Int(cfg) }

        if info[0x1A] & 1 != 0 {
            _ = try asicRead(0x5F3)
            try asicWrite(0x5F3, alt ? Int(sfCmd0[1]) : 0x06)
            try asicWrite(0x5F8, 0x12)
            try asicWrite(0x5F9, 0x12)
            try asicWrite(0x5FA, 0xED)
            try asicWrite(0x5FB, 0xED)
            _ = try asicRead(0x5F5)
            try asicWrite(0x5F5, alt ? Int(sfCmd0[2]) : (flashType == 3 ? 0xAF : 0x02))
        }

        let bit = 1 << gpioNum
        if rid == 0x20 {
            if mode != 0 {
                try asicWrite(0x1007, bit)
                try asicWrite(0x1006, mode == 1 ? bit ^ 0xFF : bit)
            }
            try asicOr(0x1006, 0x04)
            try asicOr(0x1007, 0x04)
            try asicOr(0x17C1, 0x01)
            try asicOr(0x17C2, 0x01)
        } else if rid != 0x1F && mode != 0 {
            let oe = Int(try asicRead(0x1007)), o = Int(try asicRead(0x1006))
            try asicWrite(0x1007, oe | bit)
            try asicWrite(0x1006, mode == 1 ? (o & ~bit & 0xFF) : (o | bit))
        }

        if info[0x1C] & 1 != 0 && mem == 2 { return }

        // 写使能 + 写状态寄存器清零（解除 BP 位）
        try asicWrite(a.sfMode, 1)
        try asicWrite(a.sfCS, 0)
        if try !sfSend(0x06) { throw BurnError("解除写保护失败：SPI 未就绪") }
        try asicWrite(a.sfCS, 1)
        if try !sfReadStatus() { throw BurnError("解除写保护失败：读状态超时") }
        if flashType == 3 {
            try asicWrite(a.sfCS, 0)
            if try !sfSend(0x50) { throw BurnError("解除写保护失败：SPI 未就绪") }
            try asicWrite(a.sfCS, 1)
        }
        try asicWrite(a.sfCS, 0)
        if try !(sfSend(0x01) && sfSend(0x00)) { throw BurnError("解除写保护失败：SPI 未就绪") }
        try asicWrite(a.sfCS, 1)
        if try !sfReadStatus() { throw BurnError("解除写保护失败：读状态超时") }
        try asicWrite(a.sfMode, 0)
        if [0x1E, 0x1F, 0x21].contains(rid) {
            try asicOr(0x1006, 0x04)
            try asicOr(0x1007, 0x04)
        }
    }

    private func chipErase(flashType: Int) throws {
        let a = arch
        try asicWrite(a.sfMode, 1)
        if flashType == 3 {
            try asicWrite(a.sfCS, 0)
            _ = try sfSend(0x50)
            try asicWrite(a.sfCS, 1)
            try asicWrite(a.sfCS, 0)
            _ = try sfSend(0x01)
            _ = try sfSend(0x00)
            try asicWrite(a.sfCS, 1)
        }
        try asicWrite(a.sfCS, 0)
        _ = try sfSend(0x06)
        try asicWrite(a.sfCS, 1)
        try asicWrite(a.sfCS, 0)
        _ = try sfSend([2, 7, 8, 10].contains(flashType) ? 0xC7 : 0x60)
        try asicWrite(a.sfCS, 1)
        _ = try sfReadStatus()
        try asicWrite(a.sfMode, 0)
    }

    // MARK: 烧录主流程（SonixCam_BurnerFW）
    func burn(_ fw: [UInt8], flashType: Int = 2, fullCheck: Bool, progress: (Double) -> Void) throws {
        let size = fw.count
        if size < 0x168 { throw BurnError("固件文件过小（\(size) 字节）") }
        let (romType, chip) = try chipRomType()
        if romType == 0 { throw BurnError("芯片类型识别失败") }
        if chip == 0x85 { try asicWrite(0x5FF, 0x5A) }

        log("解除写保护...")
        try disableWriteProtect(flashType: flashType)
        log("擦除 flash...")
        try chipErase(flashType: flashType)
        Thread.sleep(forTimeInterval: 1)

        log("擦除查空...")
        for addr in stride(from: 0, to: size - 0x400, by: 0x400) {
            if try flashRead(addr, 8) != [UInt8](repeating: 0xFF, count: 8) {
                throw BurnError(String(format: "擦除失败：0x%06X 处不是 0xFF", addr))
            }
        }

        var buf = fw + [UInt8](repeating: 0xFF, count: (8 - size % 8) % 8)
        let savedParam = Array(buf[0x160..<0x168])
        for i in 0x160..<0x164 { buf[i] = 0xFF }
        var saved16: (head: [UInt8], p6700: [UInt8], p6702: [UInt8])?
        if chip == 0x16 && buf.count >= 0x6717 {
            saved16 = (Array(buf[0..<2]), Array(buf[0x6700..<0x6702]), Array(buf[0x6702..<0x6717]))
            for i in 0..<2 { buf[i] = 0xFF }
            for i in 0x6700..<0x6717 { buf[i] = 0xFF }
        }

        log("写入固件 \(size) 字节...")
        let writeShare = fullCheck ? 0.5 : 1.0
        for off in stride(from: 0, to: size, by: 8) {
            if off % 0x200 == 0 { progress(Double(off) / Double(size) * writeShare) }
            try flashWrite(off, buf[off..<off + 8])
        }

        // 主体写完后再写参数表指针和字符串区
        try flashWrite(0x160, savedParam[...])
        buf.replaceSubrange(0x160..<0x168, with: savedParam)
        if let s = saved16 {
            try flashWrite(0x6702, s.p6702[0..<8])
            try flashWrite(0x670A, s.p6702[8..<16])
            try flashWrite(0x6712, s.p6702[16..<21])
            try flashWrite(0x0000, s.head[...])
            try flashWrite(0x6700, s.p6700[...])
            buf.replaceSubrange(0..<2, with: s.head)
            buf.replaceSubrange(0x6700..<0x6702, with: s.p6700)
            buf.replaceSubrange(0x6702..<0x6717, with: s.p6702)
        }
        progress(writeShare)

        log("回读校验...")
        let step = fullCheck ? 8 : 0x400
        for off in stride(from: 0, to: size, by: step) {
            let n = min(8, size - off)
            if Array(try flashRead(off, 8)[0..<n]) != Array(buf[off..<off + n]) {
                throw BurnError(String(format: "校验失败：0x%06X 处回读数据与固件不一致", off))
            }
            if fullCheck && off % 0x200 == 0 { progress(0.5 + Double(off) / Double(size) * 0.5) }
        }
        progress(1.0)
    }
}

extension Usb {
    static func close(_ handle: OpaquePointer) { libusb_close(handle) }
}
