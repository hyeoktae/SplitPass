<p align="center"><img src="Resources/AppIcon.png" width="128" alt="SplitPass"></p>

# SplitPass

[English](README.md) | **한국어**

SNI 기반 차단을 **로컬 프록시**로 우회하는 macOS / Windows 앱입니다.
VPN 자리를 쓰지 않아서 **Tailscale 같은 VPN과 함께** 쓸 수 있습니다.

앱 화면은 시스템 언어를 따릅니다. 한국어 시스템에서는 한국어, 그 밖에는 영어로 나옵니다.

## 동작 방식
- `127.0.0.1:18443`에 HTTP 프록시(CONNECT + 일반 HTTP)를 띄우고 OS 시스템 프록시를 여기로 맞춥니다.
- HTTPS 연결의 첫 패킷(TLS ClientHello)을 **SNI 호스트 이름 가운데에서 두 TLS 레코드 / 두 TCP 전송으로 나눠** 보냅니다. 이름 전체를 한 번에 보지 못하는 필터를 통과합니다. 암호화나 인증서는 건드리지 않습니다.
- 일반 HTTP에서 차단 안내 페이지로 보내는 리다이렉트가 오면 같은 주소의 HTTPS로 307 리다이렉트합니다.
- 외부 서버를 거치지 않습니다. 모든 처리는 이 컴퓨터 안에서 일어납니다.
- 보안: 프록시는 루프백에서만 받고, 이 컴퓨터(127.x, ::1)·링크로컬 주소로 가는 연결은 거부합니다.

한국의 차단 방식에 맞춰 시험했습니다. 다른 나라의 필터는 방식이 다를 수 있고(IP 차단, DNS 변조 등), SplitPass는 그런 차단은 우회하지 못합니다.

## 설치
[Releases](../../releases)에서 받습니다.

| 파일 | 대상 |
|---|---|
| `SplitPass-macOS.dmg` | macOS 13+ (Apple Silicon · Intel). 열어서 `SplitPass.app`을 Applications로 드래그 |
| `SplitPass-macOS.zip` | 같은 앱의 zip |
| `SplitPass-windows-amd64.exe` / `-arm64.exe` | Windows 10/11 (설치 없이 실행) |

서명·공증되지 않은 빌드입니다.
- macOS: 처음 실행이 막히면 *시스템 설정 → 개인정보 보호 및 보안 → 그래도 열기*, 또는 `xattr -dr com.apple.quarantine /Applications/SplitPass.app`
- Windows: SmartScreen에서 *추가 정보 → 실행*

## 사용
- 메뉴 막대(macOS) / 트레이(Windows)의 방패 아이콘: 켜기·끄기, **제외 목록**, 로그인 시 자동 실행, 종료.
- **제외 목록**: 여기 있는 주소는 SplitPass를 거치지 않습니다. 기본 항목(이 컴퓨터, Tailscale, 내부망)은 체크박스로 켜고 끕니다. Tailscale을 안 쓰면 해당 항목을 꺼도 됩니다.
- 처음 실행할 때 "로그인 시 자동 실행"이 켜집니다. 앱이 비정상 종료되면 시스템 프록시가 죽은 포트를 가리킬 수 있는데, 다음 실행 때 자동으로 바로잡기 위함입니다. 메뉴에서 끌 수 있습니다.
- 종료하면 원래 프록시 설정(회사 프록시 등)으로 되돌립니다.

### 인터넷이 안 될 때 (복구)
앱이 꺼진 상태에서 프록시만 남은 경우:
- macOS: `/Applications/SplitPass.app/Contents/MacOS/SplitPass --restore`
- Windows: `SplitPass.exe --restore`

## 한계
- 시스템 프록시를 따르는 앱(브라우저 등)에만 적용됩니다. QUIC/UDP는 다루지 않습니다(프록시가 설정되면 브라우저는 QUIC을 쓰지 않습니다).
- IP 차단이나 DNS 변조는 우회하지 않습니다.
- Windows 버전은 실제 Windows 기기에서의 테스트가 부족합니다.

## 빌드
- macOS: `swift build --arch arm64 --arch x86_64` → `scripts/package-macos.sh <binary>` (dist/에 .app, .zip, .dmg), 로컬 설치는 `scripts/install.sh`
- Windows (macOS/Linux에서 크로스 빌드): `windows/build.sh` → `windows/dist/*.exe`
- 테스트: `swift test`, `cd windows && go test ./...`

## 라이선스
[Apache License 2.0](LICENSE)

Windows 빌드에 포함되는 Go 라이브러리의 라이선스는 [windows/THIRD_PARTY_NOTICES.txt](windows/THIRD_PARTY_NOTICES.txt)에 있습니다.
