# Sonix Camera

macOS 原生 App，用于 Sonix SN9C286 + IMX298（`0c45:636d`）USB 摄像头模组：固件烧录与回读校验、实时预览、拍照保存。无状态，不保存照片库，固件文件读入内存后即丢。

## 构建

依赖 Xcode 命令行工具与 libusb：

```sh
brew install libusb
./build.sh
```

产物为 `~/Applications/Sonix Camera.app`（可用 `OUT=<目录>` 指定），libusb 已内置。首次打开时允许摄像头权限。

## 使用

- 预览与拍照：选摄像头和分辨率，点「拍照」或按空格，JPEG 保存到所选目录（默认 `~/Pictures/Sonix Camera`）。
- 烧录：选 USB 设备和固件文件，确认后烧录。烧录前自动释放摄像头，完成后拔插摄像头再查看画面。擦除后中途失败会留下空 Flash，需保持连接并重新烧录。
- 勾选全量校验时逐 8 字节回读整个固件；默认每隔 1024 字节抽查 8 字节。
