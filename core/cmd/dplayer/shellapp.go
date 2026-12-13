package main

import (
	"context"
	"os"
	"path/filepath"

	"github.com/duxlabs-dev/dux-go/shellapp"
	"github.com/frontyard/dplayer/core/internal/app"
	"github.com/frontyard/dplayer/core/internal/shellembed"
)

var shellApp = shellapp.New(shellapp.Config{
	ID:         "dplayer",
	QSAppID:    "co.frontyard.dplayer",
	Version:    Version,
	Embedded:   embeddedShell{},
	Boot:       bootBackend,
	ExtraEnv:   uiEnv,
	ShowMethod: "ui.show",
})

func bootBackend(ctx context.Context) (shellapp.Backend, error) {
	return app.Boot(ctx, Version)
}

// uiEnv points the qs child at the DuxPlayer QML module (libdplayer):
// DPLAYER_QML_DIR wins, then the installed layout, then the repo build tree.
func uiEnv(string) []string {
	var dirs []string
	if d := os.Getenv("DPLAYER_QML_DIR"); d != "" {
		dirs = append(dirs, d)
	}
	if exe, err := os.Executable(); err == nil {
		dir := filepath.Dir(exe)
		dirs = append(dirs,
			filepath.Join(dir, "..", "lib", "dplayer", "qml"),
			filepath.Join(dir, "..", "lib64", "dplayer", "qml"),
			filepath.Join(dir, "..", "..", "qml-plugin", "build", "qml"),
		)
	}
	var have []string
	for _, d := range dirs {
		abs, err := filepath.Abs(d)
		if err != nil {
			continue
		}
		if st, err := os.Stat(filepath.Join(abs, "DuxPlayer")); err == nil && st.IsDir() {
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
// <repo>/core/bin/dplayer — dev-build convenience so plain `bin/dplayer`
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
