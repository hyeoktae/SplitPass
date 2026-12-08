#!/bin/bash
# Bundles the built binary into ~/Applications/SplitPass.app and runs it as a LaunchAgent
# (starts at login; relaunched only after a crash, not after menu Quit).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$ROOT/.build/debug/SplitPass"
[ -x "$BIN" ] || { echo "build first: swift build --arch arm64 --arch x86_64"; exit 1; }
APP="$HOME/Applications/SplitPass.app"
PLIST="$HOME/Library/LaunchAgents/io.github.hyeoktae.splitpass.plist"
LABEL=io.github.hyeoktae.splitpass

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
pkill -TERM -f "$HOME/Applications/SplitPass.app/Contents/MacOS/SplitPass" 2>/dev/null || true
for _ in $(seq 1 20); do pgrep -f "SplitPass.app/Contents/MacOS/SplitPass" >/dev/null || break; sleep 0.5; done
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
cp "$BIN" "$APP/Contents/MacOS/SplitPass"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>io.github.hyeoktae.splitpass</string>
  <key>CFBundleName</key><string>SplitPass</string>
  <key>CFBundleExecutable</key><string>SplitPass</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
EOF
codesign --force -s - "$APP" >/dev/null 2>&1

cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$APP/Contents/MacOS/SplitPass</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/SplitPass.log</string>
</dict></plist>
EOF
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "installed: $APP"
