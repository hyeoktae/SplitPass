#!/bin/bash
# Cross-builds SplitPass for Windows (amd64 + arm64) from macOS/Linux into dist/.
set -euo pipefail
cd "$(dirname "$0")"
VER="$(cat ../VERSION)"
go test ./...
go run github.com/tc-hib/go-winres@v0.3.3 simply --icon ../Resources/AppIcon.png --manifest gui \
  --product-name SplitPass --file-description SplitPass --product-version "$VER" --file-version "$VER" --arch amd64,arm64
mkdir -p dist
for a in amd64 arm64; do
  GOOS=windows GOARCH=$a CGO_ENABLED=0 go build -trimpath -ldflags "-H=windowsgui -s -w" -o "dist/SplitPass-windows-$a.exe" .
done
ls -la dist
