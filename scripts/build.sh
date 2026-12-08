#!/bin/bash
# Compila o Retrovisor.app (universal: Apple Silicon + Intel) e gera dist/Retrovisor.zip.
# Precisa de um Mac com as Command Line Tools do Xcode (xcode-select --install).
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
APP="build/Retrovisor.app"

rm -rf build dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" dist

for arch in arm64 x86_64; do
  echo "Compilando para ${arch}..."
  swiftc -O -swift-version 5 -parse-as-library \
    -target "$arch-apple-macos13.0" \
    -o "build/Retrovisor-$arch" \
    Sources/*.swift \
    -framework Cocoa -framework ScreenCaptureKit -framework CoreMedia \
    -framework CoreVideo -framework ServiceManagement
done
lipo -create -output "$APP/Contents/MacOS/Retrovisor" build/Retrovisor-arm64 build/Retrovisor-x86_64

cp Resources/Info.plist "$APP/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$APP/Contents/Info.plist"

if [ -f Resources/icon-1024.png ]; then
  ICONSET="build/AppIcon.iconset"
  mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s Resources/icon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    d=$((s * 2))
    sips -z $d $d Resources/icon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
fi

# Com SIGN_IDENTITY (certificado fixo), a permissão do macOS vale entre atualizações; sem ele, assinatura ad hoc.
codesign --force --deep --sign "${SIGN_IDENTITY:--}" --identifier br.com.ginoterentim.retrovisor "$APP"
codesign -dv "$APP" 2>&1 | grep -E "Authority|Signature" || true
ditto -c -k --keepParent "$APP" dist/Retrovisor.zip
echo "Pronto: dist/Retrovisor.zip"
