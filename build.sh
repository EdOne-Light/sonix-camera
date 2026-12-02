#!/bin/sh
# 构建并打包 Sonix Camera.app（内置 libusb）。产物目录默认 ~/Applications，可用 OUT=<目录> 指定。
set -eu
cd "$(dirname "$0")"
OUT="${OUT:-$HOME/Applications}"
SCRATCH="${TMPDIR:-/tmp}/sonix-camera-build"
APP="$OUT/Sonix Camera.app"
LIBUSB="/opt/homebrew/opt/libusb/lib/libusb-1.0.0.dylib"

swift build -c release --scratch-path "$SCRATCH"
BIN="$(swift build -c release --scratch-path "$SCRATCH" --show-bin-path)/SonixCamera"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SonixCamera"
cp "$LIBUSB" "$APP/Contents/Frameworks/libusb-1.0.0.dylib"
install_name_tool -id "@rpath/libusb-1.0.0.dylib" "$APP/Contents/Frameworks/libusb-1.0.0.dylib"
OLD="$(otool -L "$APP/Contents/MacOS/SonixCamera" | awk '/libusb/ {print $1}')"
install_name_tool -change "$OLD" "@rpath/libusb-1.0.0.dylib" "$APP/Contents/MacOS/SonixCamera"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/SonixCamera"
cp Info.plist "$APP/Contents/Info.plist"

ICONSET="$SCRATCH/AppIcon.iconset"
rm -rf "$ICONSET"; mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s icon/icon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) icon/icon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$APP/Contents/Frameworks/libusb-1.0.0.dylib"
codesign --force --sign - "$APP"
echo "$APP"
