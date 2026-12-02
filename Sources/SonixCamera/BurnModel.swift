import AppKit
import Foundation

@MainActor
final class BurnModel: ObservableObject {
    @Published var devices: [UsbDeviceInfo] = []
    @Published var deviceID = ""
    @Published var firmwareURL: URL?
    @Published var firmware: [UInt8] = []
    @Published var fullCheck = false
    @Published var busy = false
    @Published var progress = 0.0
    @Published var log: [String] = []
    @Published var ok: Bool?

    func refreshDevices() {
        devices = Usb.list()
        if !devices.contains(where: { $0.id == deviceID }) { deviceID = devices.first?.id ?? "" }
    }

    func chooseFirmware() {
        let p = NSOpenPanel()
        p.canChooseFiles = true
        p.canChooseDirectories = false
        p.message = "选择固件文件（.bin / .src）"
        guard p.runModal() == .OK, let url = p.url, let data = try? Data(contentsOf: url) else { return }
        firmwareURL = url
        firmware = [UInt8](data)
    }

    var canBurn: Bool { !busy && !firmware.isEmpty && devices.contains { $0.id == deviceID } }

    func burn() async {
        guard let dev = devices.first(where: { $0.id == deviceID }) else { return }
        busy = true; ok = nil; progress = 0
        log = ["固件 \(firmware.count) 字节"]
        let fw = firmware, full = fullCheck
        let say: @Sendable (String) -> Void = { msg in Task { @MainActor in self.log.append(msg) } }
        let prog: @Sendable (Double) -> Void = { p in Task { @MainActor in self.progress = p } }
        let result: Result<Void, Error> = await Task.detached {
            do {
                let handle = try Usb.open(dev)
                defer { Usb.close(handle) }
                let cam = SonixCam(handle: handle, log: say)
                let (rom, chip, unit) = try cam.probe()
                say(String(format: "芯片 ID=0x%02X romType=%d XU unit=%d", chip, rom, unit))
                let t0 = Date()
                try cam.burn(fw, fullCheck: full, progress: prog)
                say(String(format: "烧录完成，用时 %.1f 秒", Date().timeIntervalSince(t0)))
                return .success(())
            } catch {
                return .failure(error)
            }
        }.value
        switch result {
        case .success: ok = true
        case .failure(let e): log.append("烧录失败: \(e.localizedDescription)"); ok = false
        }
        busy = false
        refreshDevices()
    }
}
