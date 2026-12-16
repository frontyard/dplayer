package main

import (
	"bytes"
	"strings"
	"testing"

	playeripc "github.com/frontyard/dvideo/core/internal/ipc"
)

func TestVersionCommandPrintsBuildMetadata(t *testing.T) {
	oldVersion, oldCommit, oldBuildTime := Version, Commit, BuildTime
	Version, Commit, BuildTime = "1.2.3", "abc12345", "2026-01-02_03:04:05"
	t.Cleanup(func() { Version, Commit, BuildTime = oldVersion, oldCommit, oldBuildTime })

	var out bytes.Buffer
	versionCmd.SetOut(&out)
	t.Cleanup(func() { versionCmd.SetOut(nil) })
	versionCmd.Run(versionCmd, nil)

	if got, want := out.String(), "dvideo 1.2.3 (commit abc12345, built 2026-01-02_03:04:05)\n"; got != want {
		t.Fatalf("version output = %q, want %q", got, want)
	}
	found := false
	for _, cmd := range rootCmd.Commands() {
		if cmd.Name() == "version" {
			found = true
			break
		}
	}
	if !found {
		t.Fatal("root command does not register version; `dvideo version` would be treated as a file")
	}
}

func TestRootHelpDocumentsEveryIPCMethod(t *testing.T) {
	var out bytes.Buffer
	old := rootCmd.OutOrStdout()
	rootCmd.SetOut(&out)
	defer rootCmd.SetOut(old)

	if err := rootCmd.Help(); err != nil {
		t.Fatalf("root help: %v", err)
	}
	help := out.String()

	var missing []string
	for _, method := range playeripc.Methods() {
		if !strings.Contains(help, method) {
			missing = append(missing, method)
		}
	}
	if len(missing) > 0 {
		t.Fatalf("root help omits IPC methods: %s", strings.Join(missing, ", "))
	}

	for _, want := range []string{
		"accepted/queued",
		"percent=0..100",
		"DVIDEO_SOCKET=PATH",
		"files.resolveLocation",
	} {
		if !strings.Contains(help, want) {
			t.Errorf("root help omits %q", want)
		}
	}
}
