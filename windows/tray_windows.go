//go:build windows

package main

import (
	_ "embed"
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
	mBypass := systray.AddMenuItem(T("editBypass"), T("editBypassTip"))
	mAuto := systray.AddMenuItemCheckbox(T("startWithWindows"), "", sysproxy.Autostart())
	systray.AddSeparator()
	mQuit := systray.AddMenuItem(T("quit"), "")

	update := func() {
		on, listening := app.State()
		switch {
		case !on:
			mStatus.SetTitle(T("statusOff"))
		case listening:
			mStatus.SetTitle(T("statusOn"))
		default:
			mStatus.SetTitle(T("statusWaiting", port(app)))
		}
		if on {
			mToggle.SetTitle(T("turnOff"))
		} else {
			mToggle.SetTitle(T("turnOn"))
		}
		systray.SetTooltip("SplitPass — " + map[bool]string{true: T("on"), false: T("off")}[on && listening])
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
