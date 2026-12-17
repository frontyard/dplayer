// Package uistartup records bounded UI startup failures for the launching CLI.
package uistartup

import (
	"bytes"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"

	"github.com/duxlabs-dev/dux-go/paths"
)

const (
	fileName       = "ui-crash.log"
	outputMarker   = "--- output ---\n"
	maxOutputBytes = 8192
)

var (
	ansiRE         = regexp.MustCompile(`\x1b\[[0-9;]*[A-Za-z]`)
	quickshellTSRE = regexp.MustCompile(`^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3}\s+(?:INFO|WARN|WARNING|ERROR):\s?`)
)

type Report struct {
	Path    string
	ModTime time.Time
	Text    string
}

func Path() string {
	return filepath.Join(paths.XDGStateHome(), "dvideo", fileName)
}

func WriteExit(exitCode int, uptime time.Duration, stderrTail, configDir string) error {
	if exitCode == 0 {
		return nil
	}
	details := strings.TrimSpace(stderrTail)
	if qsLog := quickshellOutput(uptime, configDir); qsLog != "" {
		if details != "" {
			details += "\n\n"
		}
		details += qsLog
	}
	if details == "" {
		details = "The UI exited without writing diagnostic output."
	}
	header := fmt.Sprintf("exitCode: %d\nuptime: %s\n", exitCode, uptime.Round(time.Millisecond))
	return write(header, details)
}

func WriteFailure(reason string) error {
	reason = strings.TrimSpace(reason)
	if reason == "" {
		reason = "The UI did not become ready."
	}
	return write("reason: "+reason+"\n", reason)
}

func Read() (Report, error) {
	path := Path()
	data, err := os.ReadFile(path)
	if err != nil {
		return Report{}, err
	}
	info, err := os.Stat(path)
	if err != nil {
		return Report{}, err
	}
	return Report{Path: path, ModTime: info.ModTime(), Text: string(data)}, nil
}

func (r Report) Fresh(since time.Time) bool {
	return !r.ModTime.Before(since)
}

func (r Report) Excerpt(limit int) string {
	if limit <= 0 {
		limit = 1600
	}
	text := ansiRE.ReplaceAllString(r.Text, "")
	text = strings.ReplaceAll(text, "\r", "")
	if i := strings.Index(text, outputMarker); i >= 0 {
		text = text[i+len(outputMarker):]
	}
	text = stripQuickshellPrefixes(failureBlock(strings.TrimSpace(text)))
	if len(text) <= limit {
		return text
	}
	text = text[len(text)-limit:]
	if i := strings.IndexByte(text, '\n'); i >= 0 && i+1 < len(text) {
		text = text[i+1:]
	}
	return "...\n" + strings.TrimSpace(text)
}

func stripQuickshellPrefixes(text string) string {
	lines := strings.Split(text, "\n")
	for i, line := range lines {
		lines[i] = quickshellTSRE.ReplaceAllString(line, "")
	}
	return strings.Join(lines, "\n")
}

func failureBlock(text string) string {
	lines := strings.Split(text, "\n")
	failedLoad := -1
	for i, line := range lines {
		if strings.Contains(line, "Failed to load configuration") {
			failedLoad = i
		}
	}
	if failedLoad >= 0 {
		return strings.Join(lines[failedLoad:], "\n")
	}

	lastError := -1
	for i, line := range lines {
		if errorLine(line) {
			lastError = i
		}
	}
	if lastError < 0 {
		return text
	}
	start := lastError
	for start > 0 && errorLine(lines[start-1]) {
		start--
	}
	return strings.Join(lines[start:lastError+1], "\n")
}

func errorLine(line string) bool {
	return strings.Contains(line, "ERROR:") || strings.Contains(line, " ERROR ")
}

func quickshellOutput(uptime time.Duration, configDir string) string {
	runtimeDir := os.Getenv("XDG_RUNTIME_DIR")
	if runtimeDir == "" || configDir == "" {
		return ""
	}
	needle := []byte("Launching config: \"" + filepath.Join(configDir, "shell.qml") + "\"")
	startedAt := time.Now().Add(-uptime - 250*time.Millisecond)

	entries, err := os.ReadDir(filepath.Join(runtimeDir, "quickshell", "by-id"))
	if err != nil {
		return ""
	}
	var best string
	var bestTime time.Time
	for _, entry := range entries {
		if !entry.IsDir() {
			continue
		}
		logPath := filepath.Join(runtimeDir, "quickshell", "by-id", entry.Name(), "log.log")
		info, err := os.Stat(logPath)
		if err != nil || info.ModTime().Before(startedAt) {
			continue
		}
		text, err := matchingQuickshellLog(logPath, needle)
		if err != nil || text == "" {
			continue
		}
		if bestTime.IsZero() || info.ModTime().After(bestTime) {
			best, bestTime = text, info.ModTime()
		}
	}
	return best
}

func matchingQuickshellLog(path string, needle []byte) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()

	head := make([]byte, 8192)
	n, err := f.Read(head)
	if err != nil && err != io.EOF {
		return "", err
	}
	if !bytes.Contains(head[:n], needle) {
		return "", nil
	}

	info, err := f.Stat()
	if err != nil {
		return "", err
	}
	start := int64(0)
	if info.Size() > maxOutputBytes {
		start = info.Size() - maxOutputBytes
	}
	buf := make([]byte, info.Size()-start)
	if _, err := f.ReadAt(buf, start); err != nil && err != io.EOF {
		return "", err
	}
	if start > 0 {
		if i := bytes.IndexByte(buf, '\n'); i >= 0 && i+1 < len(buf) {
			buf = buf[i+1:]
		}
	}
	return strings.TrimSpace(string(buf)), nil
}

func write(header, details string) error {
	details = strings.TrimSpace(details)
	if len(details) > maxOutputBytes {
		details = details[len(details)-maxOutputBytes:]
		if i := strings.IndexByte(details, '\n'); i >= 0 && i+1 < len(details) {
			details = details[i+1:]
		}
		details = strings.TrimSpace(details)
	}

	var body strings.Builder
	body.WriteString("dvideo UI startup failure\n")
	body.WriteString("time: " + time.Now().Format(time.RFC3339) + "\n")
	body.WriteString(strings.TrimSpace(header))
	body.WriteString("\n\n" + outputMarker + details + "\n")
	return writeAtomic(Path(), []byte(body.String()))
}

func writeAtomic(path string, data []byte) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	tmp, err := os.CreateTemp(filepath.Dir(path), ".ui-crash-*")
	if err != nil {
		return err
	}
	tmpPath := tmp.Name()
	defer os.Remove(tmpPath)
	if _, err := tmp.Write(data); err != nil {
		_ = tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	return os.Rename(tmpPath, path)
}
