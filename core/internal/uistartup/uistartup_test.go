package uistartup

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestWriteExitStoresBoundedCrashReport(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())

	tail := strings.Repeat("noise\n", maxOutputBytes/4) + "\x1b[31m ERROR\x1b[0m: Failed to load configuration"
	if err := WriteExit(255, 1500*time.Millisecond, tail, ""); err != nil {
		t.Fatalf("WriteExit: %v", err)
	}

	report, err := Read()
	if err != nil {
		t.Fatalf("Read: %v", err)
	}
	if report.Path != Path() {
		t.Fatalf("report path = %q, want %q", report.Path, Path())
	}
	for _, want := range []string{"exitCode: 255", "uptime: 1.5s", outputMarker} {
		if !strings.Contains(report.Text, want) {
			t.Errorf("report omits %q", want)
		}
	}
	if got := len(report.Text); got > maxOutputBytes+512 {
		t.Fatalf("report length = %d, want bounded near %d", got, maxOutputBytes)
	}

	excerpt := report.Excerpt(1600)
	if strings.Contains(excerpt, "\x1b[") {
		t.Fatalf("excerpt retains ANSI escapes: %q", excerpt)
	}
	if !strings.Contains(excerpt, "ERROR: Failed to load configuration") {
		t.Fatalf("excerpt omits failure: %q", excerpt)
	}
	if strings.Contains(excerpt, "noise") {
		t.Fatalf("excerpt retains startup noise: %q", excerpt)
	}
}

func TestWriteExitIgnoresCleanExit(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())

	if err := WriteExit(0, time.Second, "ignored", ""); err != nil {
		t.Fatalf("WriteExit: %v", err)
	}
	if _, err := os.Stat(Path()); !os.IsNotExist(err) {
		t.Fatalf("clean exit wrote report, stat err=%v", err)
	}
}

func TestWriteFailureProducesFreshReadableReport(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
	since := time.Now().Add(-time.Second)
	reason := "ui did not connect within 12s, shutting down instead of running windowless"

	if err := WriteFailure(reason); err != nil {
		t.Fatalf("WriteFailure: %v", err)
	}
	report, err := Read()
	if err != nil {
		t.Fatalf("Read: %v", err)
	}
	if !report.Fresh(since) {
		t.Fatalf("report modtime %s is not fresh since %s", report.ModTime, since)
	}
	if report.Fresh(time.Now().Add(time.Second)) {
		t.Fatal("report is fresh relative to a future timestamp")
	}
	if got := report.Excerpt(1600); got != reason {
		t.Fatalf("excerpt = %q, want %q", got, reason)
	}
}

func TestWriteExitIncludesMatchingQuickshellLog(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	runtimeDir := t.TempDir()
	t.Setenv("XDG_RUNTIME_DIR", runtimeDir)

	configDir := filepath.Join(t.TempDir(), "qml")
	if err := os.Mkdir(configDir, 0o755); err != nil {
		t.Fatal(err)
	}
	writeLog := func(id, shellPath, message string, modTime time.Time) {
		t.Helper()
		dir := filepath.Join(runtimeDir, "quickshell", "by-id", id)
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatal(err)
		}
		text := "2026-12-17 00:00:00.000  INFO: Launching config: \"" + shellPath + "\"\n" + message + "\n"
		path := filepath.Join(dir, "log.log")
		if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
		if err := os.Chtimes(path, modTime, modTime); err != nil {
			t.Fatal(err)
		}
	}

	now := time.Now()
	failure := "2026-12-17 00:00:00.100 ERROR: Failed to load configuration\n2026-12-17 00:00:00.100 ERROR:   caused by @Modules/ControlsBar.qml[500:13]: Cannot assign to non-existent property \"missingStartupProperty\""
	writeLog("matching", filepath.Join(configDir, "shell.qml"), failure, now.Add(-100*time.Millisecond))
	writeLog("other-config", filepath.Join(t.TempDir(), "shell.qml"), "unrelated failure", now)

	if err := WriteExit(255, 500*time.Millisecond, "stderr detail", configDir); err != nil {
		t.Fatalf("WriteExit: %v", err)
	}
	report, err := Read()
	if err != nil {
		t.Fatalf("Read: %v", err)
	}
	for _, want := range []string{"stderr detail", "missingStartupProperty"} {
		if !strings.Contains(report.Text, want) {
			t.Errorf("report omits %q:\n%s", want, report.Text)
		}
	}
	if strings.Contains(report.Text, "unrelated failure") {
		t.Fatalf("report includes another shell's log:\n%s", report.Text)
	}
	excerpt := report.Excerpt(1600)
	if strings.Contains(excerpt, "2026-12-17 00:00:00") {
		t.Fatalf("excerpt retains quickshell timestamps: %q", excerpt)
	}
	if !strings.Contains(excerpt, "Failed to load configuration") {
		t.Fatalf("excerpt omits failure summary: %q", excerpt)
	}
}

func TestWriteExitIgnoresStaleQuickshellLog(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	runtimeDir := t.TempDir()
	t.Setenv("XDG_RUNTIME_DIR", runtimeDir)

	configDir := filepath.Join(t.TempDir(), "qml")
	if err := os.Mkdir(configDir, 0o755); err != nil {
		t.Fatal(err)
	}
	logDir := filepath.Join(runtimeDir, "quickshell", "by-id", "stale")
	if err := os.MkdirAll(logDir, 0o755); err != nil {
		t.Fatal(err)
	}
	text := "INFO: Launching config: \"" + filepath.Join(configDir, "shell.qml") + "\"\nERROR: stale failure\n"
	logPath := filepath.Join(logDir, "log.log")
	if err := os.WriteFile(logPath, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
	stale := time.Now().Add(-2 * time.Second)
	if err := os.Chtimes(logPath, stale, stale); err != nil {
		t.Fatal(err)
	}

	if err := WriteExit(255, 500*time.Millisecond, "stderr detail", configDir); err != nil {
		t.Fatalf("WriteExit: %v", err)
	}
	report, err := Read()
	if err != nil {
		t.Fatalf("Read: %v", err)
	}
	if strings.Contains(report.Text, "stale failure") {
		t.Fatalf("report includes a pre-launch log:\n%s", report.Text)
	}
	if !strings.Contains(report.Text, "stderr detail") {
		t.Fatalf("report omits stderr fallback:\n%s", report.Text)
	}
}
