//go:build windows

package main

import (
	_ "embed"
	"fmt"
	"os/exec"

	"github.com/getlantern/systray"
	"splitpass/sysproxy"
)

//go:embed icon.ico
var iconICO []byte

func runTray(port int) {
	app := NewApp(port)
	systray.Run(func() { onReady(app) }, func() { app.Shutdown() })
}

func onReady(app *App) {
	systray.SetIcon(iconICO)
	systray.SetTooltip("SplitPass")
	mStatus := systray.AddMenuItem("", "")
	mStatus.Disable()
	mToggle := systray.AddMenuItem("", "")
	systray.AddSeparator()
	mBypass := systray.AddMenuItem("제외 목록 편집…", "SplitPass를 거치지 않을 주소")
	mAuto := systray.AddMenuItemCheckbox("Windows 시작 시 자동 실행", "", sysproxy.Autostart())
	systray.AddSeparator()
	mQuit := systray.AddMenuItem("종료 (프록시 설정 원복)", "")

	update := func() {
		on, listening := app.State()
		switch {
		case !on:
			mStatus.SetTitle("꺼짐")
		case listening:
			mStatus.SetTitle("켜짐 — 차단 우회 중")
		default:
			mStatus.SetTitle(fmt.Sprintf("대기 — 포트 %d 여는 중 (시스템 프록시 해제됨)", port(app)))
		}
		if on {
			mToggle.SetTitle("끄기")
		} else {
			mToggle.SetTitle("켜기")
		}
		systray.SetTooltip("SplitPass — " + map[bool]string{true: "켜짐", false: "꺼짐"}[on && listening])
	}
	app.onChange = update
	app.Start()
	update()

	go func() {
		for {
			select {
			case <-mToggle.ClickedCh:
				on, _ := app.State()
				app.SetOn(!on)
			case <-mBypass.ClickedCh:
				go app.EditBypass()
			case <-mAuto.ClickedCh:
				want := !mAuto.Checked()
				if sysproxy.SetAutostart(want) == nil {
					if want {
						mAuto.Check()
					} else {
						mAuto.Uncheck()
					}
				}
			case <-mQuit.ClickedCh:
				systray.Quit()
				return
			}
		}
	}()
}

func port(a *App) int { return a.port }

func openURL(u string) error {
	return exec.Command("rundll32", "url.dll,FileProtocolHandler", u).Start()
}
