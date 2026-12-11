#!/bin/bash
# Build and install Juice using Command Line Tools; no Xcode required.
set -euo pipefail
cd "$(dirname "$0")"
APP="dist/Juice.app"

echo "==> Running tests"
swift run JuiceTests
echo "==> Building release binary"
swift build -c release --product Juice
BIN="$(swift build -c release --product Juice --show-bin-path)/Juice"

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" dist/Juice.iconset
cp "$BIN" "$APP/Contents/MacOS/Juice"
for size in 16 32 128 256 512; do
  "$BIN" --app-icon "dist/Juice.iconset/icon_${size}x${size}.png" "$size"
  "$BIN" --app-icon "dist/Juice.iconset/icon_${size}x${size}@2x.png" "$((size * 2))"
done
iconutil -c icns dist/Juice.iconset -o "$APP/Contents/Resources/Juice.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Juice</string>
  <key>CFBundleDisplayName</key><string>Juice</string>
  <!-- Stable compatibility ID preserves the existing app identity and Login Items. -->
  <key>CFBundleIdentifier</key><string>com.kanwar.puppybar</string>
  <key>CFBundleVersion</key><string>2.0</string>
  <key>CFBundleShortVersionString</key><string>2.0</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleExecutable</key><string>Juice</string>
  <key>CFBundleIconFile</key><string>Juice.icns</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT. Not affiliated with Anthropic or OpenAI.</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
echo "==> Built $APP"

if [[ "${1:-}" == "install" ]]; then
  echo "==> Installing to /Applications"
  pkill -x Juice 2>/dev/null || true
  pkill -x PuppyBar 2>/dev/null || true
  sleep 1
  BACKUP_DIR="$HOME/Library/Application Support/Juice/Previous Versions"
  STAMP="$(date +%Y%m%d-%H%M%S)"
  for previous in Juice PuppyBar; do
    if [[ -d "/Applications/$previous.app" ]]; then
      mkdir -p "$BACKUP_DIR"
      mv "/Applications/$previous.app" "$BACKUP_DIR/$previous-$STAMP.app"
    fi
  done
  ditto "$APP" /Applications/Juice.app
  open /Applications/Juice.app
  echo "==> Juice launched. Look for the carton in your menu bar."
fi
