// xconnect-core is the Windows desktop runtime for XConnect. It links the
// libXray package directly and keeps the core in its own process, preventing
// the runtime's buffers and goroutines from sharing the Flutter process lifetime.
package main

import (
	"flag"
	"fmt"
	"os"
	"time"

	"go_core/internal/corestatus"

	"github.com/xtls/libxray/xray"
)

func main() {
	configPath := flag.String("config", "", "path to the Xray JSON configuration")
	statusPath := flag.String("startup-status", "", "path to the startup state file")
	flag.Parse()
	if *configPath == "" {
		fmt.Fprintln(os.Stderr, "missing -config")
		os.Exit(2)
	}

	stopRequestPath := ""
	if *statusPath != "" {
		stopRequestPath = corestatus.StopRequestPath(*statusPath, uint32(os.Getpid()))
		// Discard any request left behind by an older process with this PID.
		if err := os.Remove(stopRequestPath); err != nil && !os.IsNotExist(err) {
			_ = corestatus.Write(*statusPath, corestatus.Failure(err))
			os.Exit(1)
		}
	}

	if err := xray.RunXray(*configPath); err != nil {
		if *statusPath != "" {
			_ = corestatus.Write(*statusPath, corestatus.Failure(err))
		}
		// Full engine errors can include configuration values. Return only a
		// stage and an optional system error code to the parent.
		fmt.Fprintln(os.Stderr, "core_start_failed")
		os.Exit(1)
	}

	if *statusPath != "" {
		if err := corestatus.Write(*statusPath, corestatus.Status{Phase: "ready"}); err != nil {
			_ = xray.StopXray()
			os.Exit(1)
		}
	}

	if stopRequestPath == "" {
		select {}
	}

	// Graceful shutdown releases the Wintun session and adapter that Xray owns.
	ticker := time.NewTicker(200 * time.Millisecond)
	defer ticker.Stop()
	for range ticker.C {
		if err := os.Remove(stopRequestPath); err == nil {
			if err := xray.StopXray(); err != nil {
				fmt.Fprintln(os.Stderr, "core_stop_failed")
				os.Exit(1)
			}
			return
		}
	}
}
