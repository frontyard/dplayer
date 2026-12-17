package main

import (
	"context"
	"os"
	"path/filepath"
	"time"

	"github.com/duxlabs-dev/dux-go/log"
	"github.com/duxlabs-dev/dux-go/shellapp"
	"github.com/frontyard/dvideo/core/internal/app"
	"github.com/frontyard/dvideo/core/internal/shellembed"
	"github.com/frontyard/dvideo/core/internal/uistartup"
)

var shellApp = newShellApp()

func newShellApp() *shellapp.App {
	var app *shellapp.App
	app = shellapp.New(shellapp.Config{
		ID:         "dvideo",
		QSAppID:    "dev.duxlabs.video",
		Version:    Version,
		Embedded:   embeddedShell{},
		Boot:       bootBackend,
		ExtraEnv:   uiEnv,
		ShowMethod: "ui.show",
		OnUIExit: func(exitCode int, uptime time.Duration, stderrTail string) {
			configPath := ""
			if app != nil {
				configPath = app.ConfigPath()
			}
			if err := uistartup.WriteExit(exitCode, uptime, stderrTail, configPath); err != nil {
				log.Warnf("failed to write UI crash report: %v", err)
			}
		},
	})
	return app
}

func bootBackend(ctx context.Context) (shellapp.Backend, error) {
	return app.Boot(ctx, Version)
}

// uiEnv points the qs child at the DuxVideo QML module (libdvideo):
// DVIDEO_QML_DIR wins, then the installed layout, then the repo build tree.
func uiEnv(string) []string {
	var dirs []string
	if d := os.Getenv("DVIDEO_QML_DIR"); d != "" {
		dirs = append(dirs, d)
	}
	if exe, err := os.Executable(); err == nil {
		dir := filepath.Dir(exe)
		dirs = append(dirs,
			filepath.Join(dir, "..", "lib", "dvideo", "qml"),
			filepath.Join(dir, "..", "lib64", "dvideo", "qml"),
			filepath.Join(dir, "..", "..", "qml-plugin", "build", "qml"),
		)
	}
	var have []string
	for _, d := range dirs {
		abs, err := filepath.Abs(d)
		if err != nil {
			continue
		}
		if st, err := os.Stat(filepath.Join(abs, "DuxVideo")); err == nil && st.IsDir() {
			have = append(have, abs)
		}
	}
	if cur := os.Getenv("QML2_IMPORT_PATH"); cur != "" {
		have = append(have, cur)
	}
	if len(have) == 0 {
		return nil
	}
	return []string{"QML2_IMPORT_PATH=" + joinList(have)}
}

func joinList(ss []string) string {
	out := ss[0]
	for _, s := range ss[1:] {
		out += ":" + s
	}
	return out
}

// devShellDir returns the repo's quickshell/ dir when the binary sits at
// <repo>/core/bin/dvideo — dev-build convenience so plain `bin/dvideo`
// works without -c. Empty unless shell.qml exists there.
func devShellDir() string {
	exe, err := os.Executable()
	if err != nil {
		return ""
	}
	d := filepath.Join(filepath.Dir(exe), "..", "..", "quickshell")
	if st, err := os.Stat(filepath.Join(d, "shell.qml")); err != nil || st.IsDir() {
		return ""
	}
	abs, err := filepath.Abs(d)
	if err != nil {
		return ""
	}
	return abs
}

type embeddedShell struct{}

func (embeddedShell) Available() bool { return shellembed.Available() }

func (embeddedShell) Extract(baseDir string) (string, error) { return shellembed.Extract(baseDir) }

func (embeddedShell) Prune(baseDir, keep string) { shellembed.Prune(baseDir, keep) }
