import AVFoundation
import AppKit
import SwiftUI

struct PreviewView: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        v.wantsLayer = true
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = NSColor.black.cgColor
        v.layer = layer
        return v
    }

    func updateNSView(_ v: NSView, context: Context) {}
}

struct ContentView: View {
    @StateObject private var cam = CameraModel()
    @StateObject private var burn = BurnModel()
    @State private var confirmBurn = false

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                PreviewView(session: cam.session)
                    .background(Color.black)
                HStack {
                    Text(cam.info).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                }
                .padding(8)
            }
            .frame(minWidth: 480)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    cameraSection
                    Divider()
                    burnSection
                }
                .padding(16)
            }
            .frame(minWidth: 340, idealWidth: 380, maxWidth: 440)
        }
        .frame(minWidth: 900, minHeight: 620)
        .onAppear {
            burn.refreshDevices()
            cam.start()
        }
        .confirmationDialog("确认烧录？", isPresented: $confirmBurn) {
            Button("开始烧录", role: .destructive) { startBurn() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将擦除并重写设备 \(burn.devices.first { $0.id == burn.deviceID }?.title ?? "") 的整片 Flash，固件 \(burn.firmwareURL?.lastPathComponent ?? "")。烧录中途不要拔线。")
        }
    }

    private var cameraSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("摄像头").font(.headline)
            Picker("摄像头", selection: Binding(get: { cam.cameraID }, set: { cam.select($0) })) {
                ForEach(cam.cameras, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
            }
            Picker("分辨率", selection: Binding(get: { cam.resolution ?? Resolution(width: 0, height: 0) },
                                              set: { cam.setResolution($0) })) {
                ForEach(cam.resolutions) { Text($0.title).tag($0) }
            }
            HStack {
                Button { cam.capture() } label: { Label("拍照", systemImage: "camera.fill") }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.space, modifiers: [])
                    .disabled(!cam.running)
                Spacer()
            }
            HStack {
                Text("保存到").foregroundStyle(.secondary)
                Text(cam.saveDir.path).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("更改…") { cam.chooseSaveDir() }
            }
            .font(.callout)
            if let url = cam.lastShot {
                HStack {
                    Text("已保存 \(url.lastPathComponent)").font(.callout).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
            }
            if !cam.shotError.isEmpty { Text(cam.shotError).foregroundStyle(.red).font(.callout) }
        }
    }

    private var burnSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("固件烧录").font(.headline)
            HStack {
                Picker("设备", selection: $burn.deviceID) {
                    ForEach(burn.devices) { Text($0.title).tag($0.id) }
                }
                Button { burn.refreshDevices() } label: { Image(systemName: "arrow.clockwise") }
            }
            HStack {
                Text(burn.firmwareURL?.lastPathComponent ?? "未选择固件")
                    .foregroundStyle(burn.firmwareURL == nil ? .secondary : .primary)
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("选择固件…") { burn.chooseFirmware() }.disabled(burn.busy)
            }
            if !burn.firmware.isEmpty { Text("\(burn.firmware.count) 字节").font(.callout).foregroundStyle(.secondary) }
            Toggle("全量校验（逐 8 字节回读，较慢）", isOn: $burn.fullCheck).disabled(burn.busy)
            Button { confirmBurn = true } label: { Label("烧录", systemImage: "bolt.fill") }
                .disabled(!burn.canBurn)
            ProgressView(value: burn.progress)
            if let ok = burn.ok {
                Text(ok ? "固件写入及校验完成，请拔插摄像头后查看画面" : "烧录失败：设备 Flash 可能已被擦除，请保持连接并重新烧录")
                    .foregroundStyle(ok ? .green : .red).font(.callout)
            }
            ScrollView {
                Text(burn.log.joined(separator: "\n"))
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(height: 150)
            .padding(6)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private func startBurn() {
        cam.stop()
        Task {
            await burn.burn()
            await cam.reconnect()
        }
    }
}
