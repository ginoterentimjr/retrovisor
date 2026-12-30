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
  swiftc -O -swift-version 5 -parse-as-library ${SWIFT_EXTRA:-} \
    -target "$arch-apple-macos13.0" \
    -o "build/Retrovisor-$arch" \
    Sources/*.swift \
    -framework Cocoa -framework ScreenCaptureKit -framework CoreMedia \
    -framework CoreVideo -framework ServiceManagement -framework Security -framework CryptoKit
done
lipo -create -output "$APP/Contents/MacOS/Retrovisor" build/Retrovisor-arm64 build/Retrovisor-x86_64

cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/assinar.sh Resources/trocar.sh "$APP/Contents/Resources/"
chmod 755 "$APP/Contents/Resources/"*.sh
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

# Instalador .pkg: fecha o app, remove a versão antiga, instala a nova em Aplicativos e abre.
PKGROOT="build/pkgroot"
mkdir -p "$PKGROOT/Applications"
ditto "$APP" "$PKGROOT/Applications/Retrovisor.app"
pkgbuild --analyze --root "$PKGROOT" build/component.plist
# Nunca "realocar": instala sempre em /Applications, mesmo que exista outra cópia do app no Mac.
plutil -replace 0.BundleIsRelocatable -bool NO build/component.plist
plutil -replace 0.BundleOverwriteAction -string upgrade build/component.plist
pkgbuild --root "$PKGROOT" \
  --component-plist build/component.plist \
  --scripts scripts/pkg \
  --identifier br.com.ginoterentim.retrovisor.pkg \
  --version "$VERSION" \
  --install-location / \
  build/Retrovisor-component.pkg
productbuild --package build/Retrovisor-component.pkg dist/Retrovisor.pkg

# Imagem .dmg (arrastar para Aplicativos), como alternativa.
DMGDIR="build/dmg"
mkdir -p "$DMGDIR"
ditto "$APP" "$DMGDIR/Retrovisor.app"
ln -s /Applications "$DMGDIR/Aplicativos"
hdiutil create -volname "Retrovisor" -srcfolder "$DMGDIR" -ov -format UDZO dist/Retrovisor.dmg >/dev/null

ls -l dist
echo "Pronto: dist/Retrovisor.pkg, dist/Retrovisor.dmg e dist/Retrovisor.zip"
