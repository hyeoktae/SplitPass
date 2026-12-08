<p align="center"><img src="Resources/AppIcon.png" width="128" alt="SplitPass"></p>

# SplitPass

**English** | [한국어](README.ko.md)

A macOS / Windows app that gets around SNI-based blocking with a **local proxy**.
It does not take the VPN slot, so it works **alongside Tailscale and other VPNs**.

The app follows the system language: Korean on a Korean system, English everywhere else.

## How it works
- Runs an HTTP proxy (CONNECT + plain HTTP) on `127.0.0.1:18443` and points the OS system proxy at it.
- Sends the first packet of each HTTPS connection (the TLS ClientHello) **split in the middle of the SNI host name, as two TLS records in two TCP sends**. Filters that never see the whole name in one piece let it through. Encryption and certificates are not touched.
- On plain HTTP, a redirect to the government block page is answered with a 307 redirect to the same URL over HTTPS.
- No outside servers: everything happens on your computer.
- Security: the proxy only listens on loopback and refuses connections to this computer (127.x, ::1) and link-local addresses.

Tested against blocking in South Korea. Other countries' filters may work differently (IP blocking, DNS tampering), and SplitPass does not get around those.

## Install
Download from [Releases](../../releases).

| File | For |
|---|---|
| `SplitPass-macOS.dmg` | macOS 13+ (Apple Silicon · Intel). Open it and drag `SplitPass.app` to Applications |
| `SplitPass-macOS.zip` | The same app as a zip |
| `SplitPass-windows-amd64.exe` / `-arm64.exe` | Windows 10/11 (runs without installing) |

The builds are not signed or notarized.
- macOS: if the first launch is blocked, use *System Settings → Privacy & Security → Open Anyway*, or run `xattr -dr com.apple.quarantine /Applications/SplitPass.app`
- Windows: in SmartScreen choose *More info → Run anyway*

## Use
- Shield icon in the menu bar (macOS) / tray (Windows): turn on/off, **Exclusions**, open at login, quit.
- **Exclusions**: addresses listed there skip SplitPass. Built-in entries (this computer, Tailscale, local network) are checkboxes; turn the Tailscale ones off if you don't use Tailscale.
- The first launch turns on "Open at Login". If the app ever dies without cleaning up, the system proxy could point at a dead port; the next launch fixes that. You can turn it off in the menu.
- Quitting restores your previous proxy settings (a company proxy, for example).

### If the internet stops working (recovery)
If the proxy setting is left behind while the app is not running:
- macOS: `/Applications/SplitPass.app/Contents/MacOS/SplitPass --restore`
- Windows: `SplitPass.exe --restore`

## Limits
- Only apps that follow the system proxy (browsers and most apps) are covered. QUIC/UDP is not handled (browsers stop using QUIC once a proxy is set).
- IP blocking and DNS tampering are not bypassed.
- The Windows version has had little testing on real Windows machines.

## Build
- macOS: `swift build --arch arm64 --arch x86_64` → `scripts/package-macos.sh <binary>` (.app, .zip and .dmg in dist/); local install with `scripts/install.sh`
- Windows (cross-built on macOS/Linux): `windows/build.sh` → `windows/dist/*.exe`
- Tests: `swift test`, `cd windows && go test ./...`

## License
[Apache License 2.0](LICENSE)

Licenses of the Go libraries bundled in the Windows build are in [windows/THIRD_PARTY_NOTICES.txt](windows/THIRD_PARTY_NOTICES.txt).
