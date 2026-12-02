import AVFoundation
import AppKit
import CoreImage

/// 保存最近一帧，供拍照取用。
private final class FrameGrabber: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let lock = NSLock()
    private var latest: CVPixelBuffer?

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lock.lock(); latest = pb; lock.unlock()
    }

    func take() -> CVPixelBuffer? {
        lock.lock(); defer { lock.unlock() }
        return latest
    }

    func reset() {
        lock.lock(); latest = nil; lock.unlock()
    }
}

struct Resolution: Hashable, Identifiable {
    let width: Int32, height: Int32
    var id: String { "\(width)x\(height)" }
    var title: String { "\(width)×\(height)" }
}

@MainActor
final class CameraModel: ObservableObject {
    let session = AVCaptureSession()
    @Published var cameras: [AVCaptureDevice] = []
    @Published var cameraID = ""
    @Published var resolutions: [Resolution] = []
    @Published var resolution: Resolution?
    @Published var info = ""
    @Published var running = false
    @Published var lastShot: URL?
    @Published var shotError = ""
    @Published var saveDir: URL = {
        if let p = UserDefaults.standard.string(forKey: "saveDir") { return URL(fileURLWithPath: p) }
        return FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent("Sonix Camera")
    }()

    private let grabber = FrameGrabber()
    private let output = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "sonix.camera.frames")
    private var input: AVCaptureDeviceInput?
    private var observers: [NSObjectProtocol] = []

    init() {
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(grabber, queue: queue)
        if session.canAddOutput(output) { session.addOutput(output) }
        let nc = NotificationCenter.default
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            })
        }
    }

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: refresh()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                Task { @MainActor in
                    if ok { self.refresh() } else { self.info = "未授权摄像头，请在 系统设置 → 隐私与安全性 → 摄像头 中允许" }
                }
            }
        default:
            info = "未授权摄像头，请在 系统设置 → 隐私与安全性 → 摄像头 中允许"
        }
    }

    func refresh() {
        let found = AVCaptureDevice.DiscoverySession(deviceTypes: [.external, .builtInWideAngleCamera],
                                                     mediaType: .video, position: .unspecified).devices
        cameras = found
        if !found.contains(where: { $0.uniqueID == cameraID }) {
            cameraID = (found.first { $0.localizedName.lowercased().contains("0c45") } ?? found.first)?.uniqueID ?? ""
            select(cameraID)
        } else if !running {
            select(cameraID)
        }
        if found.isEmpty { info = "等待摄像头连接…" }
    }

    func select(_ id: String) {
        cameraID = id
        stop()
        guard let dev = cameras.first(where: { $0.uniqueID == id }) else { return }
        var seen = Set<String>(), list: [Resolution] = []
        for f in dev.formats {
            let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            let r = Resolution(width: d.width, height: d.height)
            if seen.insert(r.id).inserted { list.append(r) }
        }
        list.sort { Int($0.width) * Int($0.height) > Int($1.width) * Int($1.height) }
        resolutions = list
        if resolution == nil || !list.contains(resolution!) { resolution = list.first }
        open(dev)
    }

    func setResolution(_ r: Resolution) {
        resolution = r
        if let dev = cameras.first(where: { $0.uniqueID == cameraID }) { stop(); open(dev) }
    }

    private func open(_ dev: AVCaptureDevice) {
        do {
            let inp = try AVCaptureDeviceInput(device: dev)
            session.beginConfiguration()
            if let old = input { session.removeInput(old) }
            guard session.canAddInput(inp) else { session.commitConfiguration(); info = "无法打开该摄像头"; return }
            session.addInput(inp)
            input = inp
            if let r = resolution,
               let fmt = dev.formats.first(where: {
                   let d = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
                   return d.width == r.width && d.height == r.height
               }) {
                try dev.lockForConfiguration()
                dev.activeFormat = fmt
                dev.unlockForConfiguration()
            }
            session.commitConfiguration()
        } catch {
            info = "打开失败：\(error.localizedDescription)"
            return
        }
        grabber.reset()
        let s = session
        DispatchQueue.global().async { s.startRunning() }
        running = true
        let d = CMVideoFormatDescriptionGetDimensions(dev.activeFormat.formatDescription)
        info = "预览 \(d.width)×\(d.height) · \(dev.localizedName)"
    }

    /// 释放摄像头（烧录前调用）。
    func stop() {
        let s = session
        DispatchQueue.global().async { if s.isRunning { s.stopRunning() } }
        running = false
    }

    /// 烧录或设备重新枚举后，重试接回预览。
    func reconnect(tries: Int = 8) async {
        for _ in 0..<tries {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if running { return }
            refresh()
        }
    }

    func chooseSaveDir() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.directoryURL = saveDir
        p.prompt = "选择"
        if p.runModal() == .OK, let url = p.url {
            saveDir = url
            UserDefaults.standard.set(url.path, forKey: "saveDir")
        }
    }

    func capture() {
        shotError = ""
        guard let pb = grabber.take() else { shotError = "还没有收到画面"; return }
        let img = CIImage(cvPixelBuffer: pb)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let opts: [CIImageRepresentationOption: Any] = [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.95]
        guard let data = CIContext().jpegRepresentation(of: img, colorSpace: space, options: opts) else {
            shotError = "JPEG 编码失败"; return
        }
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd_HHmmss"
        let name = "snap_\(CVPixelBufferGetWidth(pb))x\(CVPixelBufferGetHeight(pb))_\(df.string(from: Date())).jpg"
        do {
            try FileManager.default.createDirectory(at: saveDir, withIntermediateDirectories: true)
            let url = saveDir.appendingPathComponent(name)
            try data.write(to: url)
            lastShot = url
        } catch {
            shotError = "保存失败：\(error.localizedDescription)"
        }
    }
}
