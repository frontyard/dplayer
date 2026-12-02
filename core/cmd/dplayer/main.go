package main

import (
	"os"
	"os/exec"
	"path/filepath"

	"github.com/duxlabs-dev/dux-go/log"
	"github.com/duxlabs-dev/dux-go/qtbase"
	"github.com/frontyard/dplayer/core/internal/shellembed"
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
	// Dev-build convenience: with no embedded shell, point at the repo's
	// quickshell/ when nothing else configured a dir (-c still wins).
	if os.Getenv("DPLAYER_SHELL_DIR") == "" && !shellembed.Available() {
		if d := devShellDir(); d != "" {
			_ = os.Setenv("DPLAYER_SHELL_DIR", d)
		}
	}
	qtbase.MaybeRunAndExit(nil)
	if err := rootCmd.Execute(); err != nil {
		log.Errorf("%v", err)
		os.Exit(1)
	}
}
