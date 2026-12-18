package main

import (
	"os"

	"github.com/duxlabs-dev/dux-go/log"
	"github.com/duxlabs-dev/dux-go/qtruntime"
	"github.com/frontyard/dvideo/core/internal/shellembed"
)

var (
	Version   = "dev"
	BuildTime = "unknown"
	Commit    = "unknown"
)

func main() {
	log.SetEnvPrefix("DVIDEO")
	// Dev-build convenience: with no embedded shell, point at the repo's
	// quickshell/ when nothing else configured a dir (-c still wins).
	if os.Getenv("DVIDEO_SHELL_DIR") == "" && !shellembed.Available() {
		if d := devShellDir(); d != "" {
			_ = os.Setenv("DVIDEO_SHELL_DIR", d)
		}
	}
	qtruntime.MaybeRunAndExit(nil)
	if err := rootCmd.Execute(); err != nil {
		log.Errorf("%v", err)
		os.Exit(1)
	}
}
