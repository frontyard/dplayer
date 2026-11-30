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
	Position        float64        `json:"position"` // seconds
	Duration        float64        `json:"duration"`
	Paused          bool           `json:"paused"`
	IdleActive      bool           `json:"idleActive"`
	EofReached      bool           `json:"eofReached"`
	Volume          float64        `json:"volume"` // 0-100
	Muted           bool           `json:"muted"`
	Speed           float64        `json:"speed"`
	MediaTitle      string         `json:"mediaTitle"`
	Path            string         `json:"path"`
	Metadata        map[string]any `json:"metadata"`
	PlaylistPos     int64          `json:"playlistPos"`
	PlaylistCount   int64          `json:"playlistCount"`
	LoopFile        string         `json:"loopFile"`
	LoopPlaylist    string         `json:"loopPlaylist"`
	Shuffle         bool           `json:"shuffle"`
	HasVideo        bool           `json:"hasVideo"`
	HwdecCurrent    string         `json:"hwdecCurrent"`
	HwdecConfigured string         `json:"hwdecConfigured"`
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

type Store struct {
	mu         sync.RWMutex
	snap       Snapshot
	reportedAt time.Time
	onChange   func(old, cur Snapshot)
	UICounter  int64 // bumped on every report, so readers can detect UI liveness
}

func New() *Store { return &Store{} }

// Update stores a fresh snapshot and invokes onChange when anything
// user-visible differed.
func (st *Store) Update(s Snapshot) {
	st.mu.Lock()
	old := st.snap
	st.snap = s
	st.reportedAt = time.Now()
	st.UICounter++
	cb := st.onChange
	st.mu.Unlock()
	if cb != nil && !reflect.DeepEqual(old, s) {
		cb(old, s)
	}
}

func (st *Store) Get() (Snapshot, time.Time) {
	st.mu.RLock()
	defer st.mu.RUnlock()
	return st.snap, st.reportedAt
}

func (st *Store) OnChange(cb func(old, cur Snapshot)) {
	st.mu.Lock()
	st.onChange = cb
	st.mu.Unlock()
}
