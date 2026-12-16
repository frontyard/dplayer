// Package subs extracts subtitle tracks from media or external subtitle
// files with the ffmpeg CLI and parses them into cues. The player renders
// subtitles itself from these cues in a themed overlay instead of using the
// engine's own subtitle compositing.
package subs

import (
	"context"
	"fmt"
	"os/exec"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"
)

type Cue struct {
	Start float64 `json:"start"`
	End   float64 `json:"end"`
	Text  string  `json:"text"`
}

var (
	ffmpegPath string
	ffmpegOnce sync.Once

	mu    sync.Mutex
	cache = map[string][]Cue{}
)

func ffmpeg() (string, error) {
	ffmpegOnce.Do(func() {
		ffmpegPath, _ = exec.LookPath("ffmpeg")
	})
	if ffmpegPath == "" {
		return "", fmt.Errorf("ffmpeg binary not found in PATH")
	}
	return ffmpegPath, nil
}

// Invalidate drops cached cues for a file (e.g. when a different file opens).
func Invalidate(path string) {
	mu.Lock()
	defer mu.Unlock()
	for key := range cache {
		if strings.HasPrefix(key, path+"|") {
			delete(cache, key)
		}
	}
}

// InvalidateAll drops every cached track; called when playback target changes.
func InvalidateAll() {
	mu.Lock()
	defer mu.Unlock()
	cache = map[string][]Cue{}
}

// Extract returns the cues of the source file's index-th subtitle stream
// (per-type index, matching ffmpeg's -map 0:s:N). The source can be the
// media itself or an external subtitle file. Bitmap formats come back as
// an empty cue list with an error.
func Extract(ctx context.Context, path string, index int) ([]Cue, error) {
	key := fmt.Sprintf("%s|%d", path, index)
	mu.Lock()
	if cues, ok := cache[key]; ok {
		mu.Unlock()
		return cues, nil
	}
	mu.Unlock()

	bin, err := ffmpeg()
	if err != nil {
		return nil, err
	}

	ctx, cancel := context.WithTimeout(ctx, 20*time.Second)
	defer cancel()

	// 0:s:N uses the per-type stream order inside whichever source file
	// path names.
	cmd := exec.CommandContext(ctx, bin, "-v", "error", "-i", path,
		"-map", fmt.Sprintf("0:s:%d", index), "-f", "srt", "-")
	out, err := cmd.Output()
	if err != nil {
		return nil, fmt.Errorf("ffmpeg extraction failed: %w", err)
	}

	cues := ParseSRT(string(out))
	mu.Lock()
	cache[key] = cues
	mu.Unlock()
	return cues, nil
}

var (
	cueTiming = regexp.MustCompile(`^(\d+):(\d+):(\d+),(\d+)\s+-->\s+(\d+):(\d+):(\d+),(\d+)`)
	htmlTag   = regexp.MustCompile(`</?[a-zA-Z][^>]*>`)
)

// ParseSRT parses the plain-text srt ffmpeg prints to stdout. Tags are
// stripped: the overlay renders plain text only.
func ParseSRT(data string) []Cue {
	var cues []Cue
	blocks := strings.Split(strings.ReplaceAll(data, "\r\n", "\n"), "\n\n")
	for _, block := range blocks {
		lines := strings.Split(strings.Trim(block, "\n"), "\n")
		if len(lines) < 2 {
			continue
		}
		timingIdx := 0
		if _, err := strconv.Atoi(strings.TrimSpace(lines[0])); err == nil {
			timingIdx = 1
		}
		if timingIdx >= len(lines) {
			continue
		}
		m := cueTiming.FindStringSubmatch(strings.TrimSpace(lines[timingIdx]))
		if m == nil {
			continue
		}
		start := srtTime(m[1], m[2], m[3], m[4])
		end := srtTime(m[5], m[6], m[7], m[8])
		text := strings.Join(lines[timingIdx+1:], "\n")
		text = htmlTag.ReplaceAllString(text, "")
		text = strings.TrimSpace(text)
		if text == "" {
			continue
		}
		cues = append(cues, Cue{Start: start, End: end, Text: text})
	}
	return cues
}

func srtTime(h, m, s, ms string) float64 {
	hi, _ := strconv.Atoi(h)
	mi, _ := strconv.Atoi(m)
	si, _ := strconv.Atoi(s)
	msi, _ := strconv.Atoi(ms)
	return float64(hi*3600+mi*60+si) + float64(msi)/1000
}
