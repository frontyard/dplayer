package subs

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

func TestParseSRT(t *testing.T) {
	in := `1
00:00:06,715 --> 00:00:12,544
First line
second line

2
00:00:15,000 --> 00:00:17,250
<i>Italic tagged</i>

3
00:01:00,500 --> 00:01:02,000

`
	cues := ParseSRT(in)
	if len(cues) != 2 {
		t.Fatalf("expected 2 cues (empty text dropped), got %d", len(cues))
	}
	if cues[0].Start != 6.715 || cues[0].End != 12.544 {
		t.Fatalf("bad timing: %+v", cues[0])
	}
	if cues[0].Text != "First line\nsecond line" {
		t.Fatalf("bad multiline text: %q", cues[0].Text)
	}
	if cues[1].Text != "Italic tagged" {
		t.Fatalf("tags not stripped: %q", cues[1].Text)
	}
}

func TestParseSRTGarbage(t *testing.T) {
	if cues := ParseSRT("not a subtitle file\n\nat all"); len(cues) != 0 {
		t.Fatalf("expected no cues, got %d", len(cues))
	}
	if cues := ParseSRT(""); len(cues) != 0 {
		t.Fatalf("expected no cues for empty input")
	}
}

func TestExtractSRTFile(t *testing.T) {
	if _, err := exec.LookPath("ffmpeg"); err != nil {
		t.Skip("ffmpeg not available")
	}
	path := filepath.Join(t.TempDir(), "sidecar.srt")
	data := "1\n00:00:01,250 --> 00:00:03,500\nExternal cue\n"
	if err := os.WriteFile(path, []byte(data), 0o600); err != nil {
		t.Fatal(err)
	}
	InvalidateAll()
	cues, err := Extract(context.Background(), path, 0)
	if err != nil {
		t.Fatal(err)
	}
	if len(cues) != 1 {
		t.Fatalf("expected 1 cue, got %d", len(cues))
	}
	if cues[0].Start != 1.25 || cues[0].End != 3.5 || cues[0].Text != "External cue" {
		t.Fatalf("bad cue: %+v", cues[0])
	}
}
