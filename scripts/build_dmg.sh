#!/usr/bin/env bash
# Crea "Lights Haty.app" e il file LightsHaty-<versione>.dmg (da eseguire su macOS con Xcode installato).
# Uso: scripts/build_dmg.sh [versione]
set -euo pipefail

VERSION="${1:-0.1.0}"
APP_NAME="Lights Haty"
BUNDLE_ID="com.lightshaty.app"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"

cd "$ROOT"
rm -rf "$DIST"
mkdir -p "$DIST"

echo "▶ Compilazione (Apple Silicon + Intel)…"
swift build -c release --arch arm64
swift build -c release --arch x86_64

echo "▶ Creazione del pacchetto .app…"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create \
  .build/arm64-apple-macosx/release/LightsHaty \
  .build/x86_64-apple-macosx/release/LightsHaty \
  -output "$APP/Contents/MacOS/LightsHaty"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>LightsHaty</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.music</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSLocalNetworkUsageDescription</key>
  <string>Lights Haty usa la rete locale per inviare Art-Net/sACN alle luci e per ricevere i comandi OSC da QLab.</string>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Lights Haty Show</string>
      <key>CFBundleTypeExtensions</key><array><string>lightshow</string></array>
      <key>CFBundleTypeRole</key><string>Editor</string>
    </dict>
  </array>
</dict>
</plist>
PLIST

# Icona generata al volo (cerchio con fascio di luce)
if command -v sips >/dev/null && command -v iconutil >/dev/null; then
  ICONSET="$DIST/AppIcon.iconset"
  mkdir -p "$ICONSET"
  swift "$ROOT/scripts/make_icon.swift" "$DIST/icon_1024.png" || true
  if [ -f "$DIST/icon_1024.png" ]; then
    for s in 16 32 128 256 512; do
      sips -z $s $s "$DIST/icon_1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
      d=$((s * 2))
      sips -z $d $d "$DIST/icon_1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns" || true
  fi
  rm -rf "$ICONSET" "$DIST/icon_1024.png"
fi

echo "▶ Firma ad-hoc…"
codesign --force --deep --sign - "$APP"

echo "▶ Creazione del DMG…"
STAGE="$DIST/dmg"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
DMG="$DIST/LightsHaty-$VERSION.dmg"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
rm -rf "$STAGE"

echo "✔ Fatto: $DMG"
