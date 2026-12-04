// Package state holds the last playback state reported by the UI, shared
// between the IPC router (writers) and the MPRIS service (readers).
package state

import (
	"reflect"
	"sync"
	"time"
)

// Snapshot is the player state the UI reports over IPC. Field names match the
// JSON keys the QML side sends in player.report params.
type Snapshot struct {
	Position            float64        `json:"position"` // seconds
	Duration            float64        `json:"duration"`
	Paused              bool           `json:"paused"`
	IdleActive          bool           `json:"idleActive"`
	EofReached          bool           `json:"eofReached"`
	Volume              float64        `json:"volume"` // 0-100
	Muted               bool           `json:"muted"`
	Speed               float64        `json:"speed"`
	MediaTitle          string         `json:"mediaTitle"`
	Path                string         `json:"path"`
	Metadata            map[string]any `json:"metadata"`
	PlaylistPos         int64          `json:"playlistPos"`
	PlaylistCount       int64          `json:"playlistCount"`
	VideoParams         map[string]any `json:"videoParams"`
	LoopFile            string         `json:"loopFile"`
	LoopPlaylist        string         `json:"loopPlaylist"`
	Shuffle             bool           `json:"shuffle"`
	HasVideo            bool           `json:"hasVideo"`
	Seeking             bool           `json:"seeking"`
	PausedForCache      bool           `json:"pausedForCache"`
	CacheBufferingState int            `json:"cacheBufferingState"`
	AudioID             int            `json:"audioId"`
	SubtitleID          int            `json:"subtitleId"`
	SubVisibility       bool           `json:"subVisibility"`
	HwdecCurrent        string         `json:"hwdecCurrent"`
	HwdecConfigured     string         `json:"hwdecConfigured"`
	WindowVisible       bool           `json:"windowVisible"`
	Fullscreen          bool           `json:"fullscreen"`
	PlaylistPanelOpen   bool           `json:"playlistPanelOpen"`
	InfoPanelOpen       bool           `json:"infoPanelOpen"`
	ZoomFactor          float64        `json:"zoomFactor"`
	AspectMode          string         `json:"aspectMode"`
}

// Loaded reports whether a file is actually loaded (vs. idle).
func (s Snapshot) Loaded() bool {
	return !s.IdleActive && s.Path != ""
}

// LoopMode maps mpv's loop properties onto an MPRIS LoopStatus value.
func (s Snapshot) LoopMode() string {
	switch {
	case s.LoopFile != "" && s.LoopFile != "no":
		return "Track"
	case s.LoopPlaylist != "" && s.LoopPlaylist != "no":
		return "Playlist"
	default:
		return "None"
	}
}

// PlaybackStatus maps onto MPRIS PlaybackStatus.
func (s Snapshot) PlaybackStatus() string {
	switch {
	case !s.Loaded():
		return "Stopped"
	case s.Paused:
		return "Paused"
	default:
		return "Playing"
	}
}

// EstPosition estimates the current position in µs using the report
// timestamp and speed.
func (s Snapshot) EstPosition(now time.Time, reportedAt time.Time) int64 {
	pos := s.Position
	if s.PlaybackStatus() == "Playing" {
		pos += now.Sub(reportedAt).Seconds() * s.Speed
	}
	return int64(pos * 1e6)
}

// Details are the potentially large media lists reported only when they
// change. They are kept out of Snapshot so the once-per-second state update
// does not deep-compare or rebroadcast whole playlists.
type Details struct {
	Playlist  []map[string]any `json:"playlist"`
	TrackList []map[string]any `json:"trackList"`
}

type Store struct {
	mu         sync.RWMutex
	snap       Snapshot
	details    Details
	reportedAt time.Time
	onChange   []func(old, cur Snapshot)
	UICounter  int64 // bumped on every report, so readers can detect UI liveness
}

func New() *Store {
	return &Store{details: Details{
		Playlist:  []map[string]any{},
		TrackList: []map[string]any{},
	}}
}

// Update stores a fresh snapshot and invokes onChange when anything
// user-visible differed.
func (st *Store) Update(s Snapshot) {
	st.mu.Lock()
	old := st.snap
	st.snap = s
	st.reportedAt = time.Now()
	st.UICounter++
	callbacks := append([]func(old, cur Snapshot){}, st.onChange...)
	st.mu.Unlock()
	if reflect.DeepEqual(old, s) {
		return
	}
	for _, cb := range callbacks {
		cb(old, s)
	}
}

func (st *Store) UpdateDetails(playlist, trackList []map[string]any, hasPlaylist, hasTrackList bool) {
	st.mu.Lock()
	if hasPlaylist {
		st.details.Playlist = playlist
	}
	if hasTrackList {
		st.details.TrackList = trackList
	}
	st.mu.Unlock()
}

func (st *Store) Details() Details {
	st.mu.RLock()
	defer st.mu.RUnlock()
	return st.details
}

func (st *Store) Get() (Snapshot, time.Time) {
	st.mu.RLock()
	defer st.mu.RUnlock()
	return st.snap, st.reportedAt
}

func (st *Store) OnChange(cb func(old, cur Snapshot)) {
	st.mu.Lock()
	st.onChange = append(st.onChange, cb)
	st.mu.Unlock()
}
