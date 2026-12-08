// SplitPass for Windows: tray app running a local SNI-fragmenting proxy and pointing the system proxy at it.
//
//	SplitPass.exe              tray app (default)
//	SplitPass.exe --headless   proxy only, system settings untouched
//	SplitPass.exe --restore    put the previous proxy settings back (recovery)
package main

import (
	"flag"
	"fmt"
	"log"
	"os"
	"path/filepath"

	"splitpass/proxy"
	"splitpass/sysproxy"
)

func main() {
	port := flag.Int("port", 18443, "listen port on 127.0.0.1")
	headless := flag.Bool("headless", false, "proxy only; do not touch system proxy settings")
	restore := flag.Bool("restore", false, "restore previous system proxy settings and exit")
	flag.Parse()

	if *restore {
		if err := sysproxy.Disable(*port); err != nil {
			fmt.Fprintln(os.Stderr, "restore failed:", err)
			os.Exit(1)
		}
		fmt.Println("restored")
		return
	}

	if *headless {
		srv := &proxy.Server{Addr: fmt.Sprintf("127.0.0.1:%d", *port), Logf: log.Printf,
			OnReady: func() { log.Printf("SplitPass listening on 127.0.0.1:%d", *port) }}
		log.Fatal(srv.ListenAndServe())
	}

	if f, err := os.OpenFile(filepath.Join(sysproxy.StateDir(), "SplitPass.log"), os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644); err == nil {
		log.SetOutput(f)
	}
	runTray(*port)
}
