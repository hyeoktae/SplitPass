#!/bin/bash
# Local install: package, copy to ~/Applications, (re)start as LaunchAgent io.github.hyeoktae.splitpass.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LABEL=io.github.hyeoktae.splitpass
DEST="$HOME/Applications/SplitPass.app"
"$ROOT/scripts/package-macos.sh" "${1:-$ROOT/.build/out/Products/Debug/SplitPass}" >/dev/null

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
pkill -TERM -f "SplitPass.app/Contents/MacOS/SplitPass" 2>/dev/null || true
for _ in $(seq 1 20); do pgrep -f "SplitPass.app/Contents/MacOS/SplitPass" >/dev/null || break; sleep 0.5; done
rm -rf "$DEST"
mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
cp -R "$ROOT/dist/SplitPass.app" "$DEST"

PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$DEST/Contents/MacOS/SplitPass</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/SplitPass.log</string>
</dict></plist>
EOF
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "installed: $DEST"
