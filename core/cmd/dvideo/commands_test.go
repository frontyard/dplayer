package main

import (
	"bytes"
	"strings"
	"testing"

	playeripc "github.com/frontyard/dvideo/core/internal/ipc"
)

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
		"from=N to=M",
		"args='[\"mpv-command\",\"arg\"]'",
		"DVIDEO_SOCKET=PATH",
		"DVIDEO_HWDEC=MODE",
		"files.resolveLocation",
	} {
		if !strings.Contains(help, want) {
			t.Errorf("root help omits %q", want)
		}
	}
}
