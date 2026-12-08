#!/bin/bash
# Bundles the built binary into dist/SplitPass.app and dist/SplitPass-macOS.zip.
# Usage: scripts/package-macos.sh [path/to/SplitPass-binary] [version]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="${1:-$ROOT/.build/out/Products/Debug/SplitPass}"
VER="${2:-$(cat "$ROOT/VERSION")}"
[ -x "$BIN" ] || { echo "build first: swift build --arch arm64 --arch x86_64"; exit 1; }
APP="$ROOT/dist/SplitPass.app"
rm -rf "$APP" "$ROOT/dist/SplitPass-macOS.zip" "$ROOT/dist/SplitPass-macOS.dmg"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SplitPass"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>ko</string></array>
  <key>CFBundleIdentifier</key><string>io.github.hyeoktae.splitpass</string>
  <key>CFBundleName</key><string>SplitPass</string>
  <key>CFBundleDisplayName</key><string>SplitPass</string>
  <key>CFBundleExecutable</key><string>SplitPass</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VER</string>
  <key>CFBundleVersion</key><string>$VER</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
EOF
codesign --force -s - "$APP"
(cd "$ROOT/dist" && ditto -c -k --norsrc --noextattr --keepParent SplitPass.app SplitPass-macOS.zip)

# Drag-to-install disk image: SplitPass.app + Applications shortcut
STAGE="$(mktemp -d)"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$ROOT/dist/SplitPass-macOS.dmg"
hdiutil create -quiet -volname "SplitPass" -srcfolder "$STAGE" -fs HFS+ -format UDZO "$ROOT/dist/SplitPass-macOS.dmg"
rm -rf "$STAGE"
echo "$APP"
