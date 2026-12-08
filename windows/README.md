# SplitPass for Windows

Tray app. Runs a local proxy on `127.0.0.1:18443` that splits the TLS ClientHello inside the SNI,
and points the Windows user proxy (WinINet: Edge, Chrome, most apps) at it. No VPN, so Tailscale keeps working.

- Build (on macOS/Linux): `./build.sh` -> `dist/SplitPass-windows-amd64.exe` (most PCs) / `-arm64.exe` (Windows on ARM)
- Run: double-click the exe. Tray menu: on/off, Edit Exclusions (opens a local page: add/remove entries), Start with Windows, quit (restores the previous proxy settings).
- First run enables "Start with Windows": if the app ever dies without cleanup, the next sign-in repairs the proxy.
- Recovery if the internet stops working while the app is not running: `SplitPass.exe --restore`
- Proxy bypass: built-in groups (this computer, Tailscale 100.64-127.* / *.ts.net, LAN) toggled in the exclusion page; user entries added there.
- Language: Korean when the Windows display language is Korean, otherwise English (`SPLITPASS_LANG=ko|en` overrides).
- Logs/settings: `%APPDATA%\SplitPass\`

Limits: apps that ignore the system proxy are not covered; Windows SmartScreen may warn on first run (unsigned exe).
