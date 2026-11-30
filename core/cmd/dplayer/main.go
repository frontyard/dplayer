package main

import (
	"os"
	"os/exec"
	"path/filepath"

	"github.com/duxlabs-dev/dux-go/log"
	"github.com/duxlabs-dev/dux-go/qtbase"
)

var (
	Version   = "dev"
	BuildTime = "unknown"
	Commit    = "unknown"
)

func main() {
	log.SetEnvPrefix("DPLAYER")
	// No embedded dux-qt-base: when the runtime lib isn't installed next to
	// the binary, drive the UI through the `qs` on PATH instead.
	if os.Getenv("DPLAYER_QS_CHILD") == "" {
		if lib, err := qtbase.Locate(nil); err != nil || filepath.Base(lib) == lib {
			if _, err := exec.LookPath(qtbase.NativeBinary); err == nil {
				_ = os.Setenv("DPLAYER_QS_CHILD", "1")
			}
		}
	}
	qtbase.MaybeRunAndExit(nil)
	if err := rootCmd.Execute(); err != nil {
		log.Errorf("%v", err)
		os.Exit(1)
	}
}
