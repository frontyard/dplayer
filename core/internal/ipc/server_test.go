package ipc

import (
	"testing"

	"github.com/frontyard/dplayer/core/internal/state"
)

func TestPlayerActionMapsPreviousToUIVocabulary(t *testing.T) {
	if got := playerAction("player.previous"); got != "prev" {
		t.Fatalf("player.previous action = %q, want prev", got)
	}
	if got := playerAction("player.next"); got != "next" {
		t.Fatalf("player.next action = %q, want next", got)
	}
}

func TestDecodeReportMarksDetailsOnlyWhenPresent(t *testing.T) {
	report, err := decodeReport(map[string]any{"position": 12.5})
	if err != nil {
		t.Fatal(err)
	}
	if report.snapshot.Position != 12.5 {
		t.Fatalf("position = %v, want 12.5", report.snapshot.Position)
	}
	if report.hasPlaylist || report.hasTrackList {
		t.Fatalf("omitted details marked present: playlist=%v trackList=%v", report.hasPlaylist, report.hasTrackList)
	}
}

func TestDecodeReportDecodesDetailsWhenPresent(t *testing.T) {
	report, err := decodeReport(map[string]any{
		"playlist":  []any{},
		"trackList": []any{map[string]any{"id": 2}},
	})
	if err != nil {
		t.Fatal(err)
	}
	if !report.hasPlaylist || !report.hasTrackList {
		t.Fatalf("present details not marked: playlist=%v trackList=%v", report.hasPlaylist, report.hasTrackList)
	}
	if len(report.playlist) != 0 {
		t.Fatalf("playlist was not decoded as empty: %#v", report.playlist)
	}
	if len(report.trackList) != 1 || report.trackList[0]["id"] != float64(2) {
		t.Fatalf("trackList was not decoded: %#v", report.trackList)
	}
}

func TestStoreDetailsPreserveOmittedLists(t *testing.T) {
	store := state.New()
	store.UpdateDetails(
		[]map[string]any{{"filename": "a.mp4"}},
		[]map[string]any{{"id": float64(1)}},
		true, true,
	)
	store.UpdateDetails(nil, nil, false, false)
	details := store.Details()
	if len(details.Playlist) != 1 || details.Playlist[0]["filename"] != "a.mp4" {
		t.Fatalf("playlist was not preserved: %#v", details.Playlist)
	}
	if len(details.TrackList) != 1 {
		t.Fatalf("trackList was not preserved: %#v", details.TrackList)
	}
}
