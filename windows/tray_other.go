//go:build !windows

package main

import (
	"log"
	"os"
	"os/signal"
)

func openURL(u string) error {
	log.Printf("bypass ui: %s", u)
	return nil
}

// runTray off Windows: run the App without a tray (system proxy calls are no-ops), for testing.
func runTray(port int) {
	log.SetOutput(os.Stderr)
	app := NewApp(port)
	app.onChange = func() {
		on, listening := app.State()
		log.Printf("state on=%v listening=%v", on, listening)
	}
	app.Start()
	if os.Getenv("SPLITPASS_UI") == "1" {
		app.EditBypass()
	}
	c := make(chan os.Signal, 1)
	signal.Notify(c, os.Interrupt)
	<-c
	app.Shutdown()
}
