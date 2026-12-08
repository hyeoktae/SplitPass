#!/bin/bash
LABEL=io.github.hyeoktae.splitpass
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
"$HOME/Applications/SplitPass.app/Contents/MacOS/SplitPass" --restore 2>/dev/null || true
rm -rf "$HOME/Applications/SplitPass.app" "$HOME/Library/LaunchAgents/$LABEL.plist"
echo "removed; system proxy settings restored"
