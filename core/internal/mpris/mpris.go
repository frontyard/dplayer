// Package mpris exposes the running player on the session bus as
// org.mpris.MediaPlayer2.dplayer, so DMS, playerctl, and desktop widgets
// can see and control playback.
package mpris

import (
	"fmt"
	"math"
	"path/filepath"
	"strings"
	"time"

	"github.com/duxlabs-dev/dux-go/log"
	"github.com/frontyard/dplayer/core/internal/ipc"
	"github.com/frontyard/dplayer/core/internal/state"
	"github.com/godbus/dbus/v5"
	"github.com/godbus/dbus/v5/introspect"
	"github.com/godbus/dbus/v5/prop"
)

const (
	BusName   = "org.mpris.MediaPlayer2.dplayer"
	Path      = dbus.ObjectPath("/org/mpris/MediaPlayer2")
	IfRoot    = "org.mpris.MediaPlayer2"
	IfPlayer  = "org.mpris.MediaPlayer2.Player"
	trackBase = "/org/mpris/MediaPlayer2/dplayer/track/"
)

var uriSchemes = []string{"file", "http", "https", "ftp", "smb", "nfs", "webdav", "rtsp", "rtmp", "sftp"}

var mimeTypes = []string{
	"audio/mpeg", "audio/mp4", "audio/ogg", "audio/flac", "audio/wav", "audio/x-wav",
	"audio/x-m4a", "audio/aac", "audio/webm", "audio/opus", "audio/x-ms-wma",
	"video/mp4", "video/x-matroska", "video/webm", "video/x-msvideo", "video/mpeg",
	"video/quicktime", "video/x-ms-wmv", "video/x-flv", "video/3gpp", "video/mp2t",
	"application/ogg", "audio/x-mpegurl", "application/vnd.apple.mpegurl",
	"application/x-mpegURL", "audio/x-scpls", "audio/x-ms-asx",
}

type Service struct {
	conn  *dbus.Conn
	props *prop.Properties
	deps  *ipc.Deps
	store *state.Store
}

// New claims the MPRIS bus name and starts serving. It returns nil (not an
// error) when the session bus or the name is unavailable.
func New(deps *ipc.Deps) (*Service, error) {
	conn, err := dbus.ConnectSessionBus()
	if err != nil {
		return nil, fmt.Errorf("session bus: %w", err)
	}
	reply, err := conn.RequestName(BusName, dbus.NameFlagDoNotQueue)
	if err != nil {
		conn.Close()
		return nil, fmt.Errorf("request name: %w", err)
	}
	if reply != dbus.RequestNameReplyPrimaryOwner {
		conn.Close()
		return nil, fmt.Errorf("name %s already owned", BusName)
	}

	s := &Service{conn: conn, deps: deps, store: deps.Store}
	if err := s.export(); err != nil {
		conn.ReleaseName(BusName)
		conn.Close()
		return nil, err
	}

	deps.Store.OnChange(s.onStateChange)
	log.Infof("mpris: serving %s", BusName)
	return s, nil
}

func (s *Service) Close() {
	if s.conn == nil {
		return
	}
	s.conn.ReleaseName(BusName)
	s.conn.Close()
	s.conn = nil
}

func (s *Service) export() error {
	s.props = prop.New(s.conn, Path, map[string]map[string]*prop.Prop{
		IfRoot: {
			"CanQuit":             {Value: true, Writable: false, Emit: prop.EmitFalse},
			"CanRaise":            {Value: true, Writable: false, Emit: prop.EmitFalse},
			"CanSetFullscreen":    {Value: false, Writable: false, Emit: prop.EmitFalse},
			"Fullscreen":          {Value: false, Writable: false, Emit: prop.EmitFalse},
			"HasTrackList":        {Value: false, Writable: false, Emit: prop.EmitFalse},
			"Identity":            {Value: "Dux Player", Writable: false, Emit: prop.EmitFalse},
			"DesktopEntry":        {Value: "co.frontyard.dplayer", Writable: false, Emit: prop.EmitFalse},
			"SupportedUriSchemes": {Value: uriSchemes, Writable: false, Emit: prop.EmitFalse},
			"SupportedMimeTypes":  {Value: mimeTypes, Writable: false, Emit: prop.EmitFalse},
		},
		IfPlayer: {
			"PlaybackStatus": {Value: "Stopped", Writable: false, Emit: prop.EmitTrue},
			"LoopStatus":     {Value: "None", Writable: true, Emit: prop.EmitTrue, Callback: s.setLoopStatus},
			"Rate":           {Value: 1.0, Writable: true, Emit: prop.EmitTrue, Callback: s.setRate},
			"Shuffle":        {Value: false, Writable: true, Emit: prop.EmitTrue, Callback: s.setShuffle},
			"Metadata":       {Value: map[string]dbus.Variant{}, Writable: false, Emit: prop.EmitTrue},
			"Volume":         {Value: 1.0, Writable: true, Emit: prop.EmitFalse, Callback: s.setVolume},
			"Position":       {Value: int64(0), Writable: false, Emit: prop.EmitFalse},
			"MinimumRate":    {Value: 1.0, Writable: false, Emit: prop.EmitFalse},
			"MaximumRate":    {Value: 1.0, Writable: false, Emit: prop.EmitFalse},
			"CanGoNext":      {Value: false, Writable: false, Emit: prop.EmitTrue},
			"CanGoPrevious":  {Value: false, Writable: false, Emit: prop.EmitTrue},
			"CanPlay":        {Value: false, Writable: false, Emit: prop.EmitTrue},
			"CanPause":       {Value: false, Writable: false, Emit: prop.EmitTrue},
			"CanSeek":        {Value: false, Writable: false, Emit: prop.EmitTrue},
			"CanControl":     {Value: true, Writable: false, Emit: prop.EmitFalse},
		},
	})
	// Position is computed from the last report, so keep it fresh on reads.
	s.props.SetMust(IfPlayer, "Position", s.position())

	if err := s.conn.Export(s, Path, IfRoot); err != nil {
		return err
	}
	if err := s.conn.Export(s, Path, IfPlayer); err != nil {
		return err
	}
	s.conn.Export(introspect.Introspectable(introspectXML), Path,
		"org.freedesktop.DBus.Introspectable")
	return nil
}

// ---- org.mpris.MediaPlayer2 -------------------------------------------------

func (s *Service) Raise() *dbus.Error {
	s.deps.Publish(ipc.TopicUI, map[string]any{"action": "show"})
	return nil
}

func (s *Service) Quit() *dbus.Error {
	s.deps.Publish(ipc.TopicCmd, map[string]any{"action": "quit"})
	if s.deps.Quit != nil {
		go s.deps.Quit()
	}
	return nil
}

// ---- org.mpris.MediaPlayer2.Player ------------------------------------------

func (s *Service) Play() *dbus.Error      { return s.cmd("play") }
func (s *Service) Pause() *dbus.Error     { return s.cmd("pause") }
func (s *Service) PlayPause() *dbus.Error { return s.cmd("toggle") }
func (s *Service) Stop() *dbus.Error      { return s.cmd("stop") }
func (s *Service) Next() *dbus.Error      { return s.cmd("next") }
func (s *Service) Previous() *dbus.Error  { return s.cmd("prev") }
func (s *Service) OpenUri(uri string) *dbus.Error {
	return s.cmdData(map[string]any{"action": "open", "urls": []string{uri}})
}

func (s *Service) Seek(offsetUs int64) *dbus.Error {
	return s.cmdData(map[string]any{"action": "seek", "offset": float64(offsetUs) / 1e6})
}

func (s *Service) SetPosition(_ dbus.ObjectPath, posUs int64) *dbus.Error {
	return s.cmdData(map[string]any{"action": "seekTo", "position": float64(posUs) / 1e6})
}

func (s *Service) cmd(action string) *dbus.Error {
	return s.cmdData(map[string]any{"action": action})
}

func (s *Service) cmdData(data map[string]any) *dbus.Error {
	s.deps.Publish(ipc.TopicCmd, data)
	return nil
}

// ---- property setters --------------------------------------------------------

func (s *Service) setLoopStatus(c *prop.Change) *dbus.Error {
	mode, _ := c.Value.(string)
	deps := map[string]string{"None": "no", "Track": "file", "Playlist": "playlist"}[mode]
	if deps == "" {
		return dbus.MakeFailedError(fmt.Errorf("invalid LoopStatus %q", mode))
	}
	s.deps.Publish(ipc.TopicCmd, map[string]any{"action": "loop", "mode": deps})
	return nil
}

func (s *Service) setRate(c *prop.Change) *dbus.Error {
	rate, ok := c.Value.(float64)
	if !ok || rate <= 0 || math.IsNaN(rate) || math.IsInf(rate, 0) {
		return dbus.MakeFailedError(fmt.Errorf("invalid rate"))
	}
	s.deps.Publish(ipc.TopicCmd, map[string]any{"action": "speed", "value": rate})
	return nil
}

func (s *Service) setShuffle(c *prop.Change) *dbus.Error {
	v, _ := c.Value.(bool)
	s.deps.Publish(ipc.TopicCmd, map[string]any{"action": "shuffle", "value": v})
	return nil
}

func (s *Service) setVolume(c *prop.Change) *dbus.Error {
	v, ok := c.Value.(float64)
	if !ok {
		return dbus.MakeFailedError(fmt.Errorf("invalid volume"))
	}
	s.deps.Publish(ipc.TopicCmd, map[string]any{"action": "volume", "value": v * 100})
	return nil
}

// ---- state -> properties ------------------------------------------------------

func (s *Service) position() int64 {
	snap, at := s.store.Get()
	return snap.EstPosition(time.Now(), at)
}

func (s *Service) onStateChange(old, cur state.Snapshot) {
	if old.PlaybackStatus() != cur.PlaybackStatus() {
		s.emitProp("PlaybackStatus", cur.PlaybackStatus())
	}
	if old.LoopMode() != cur.LoopMode() {
		s.emitProp("LoopStatus", cur.LoopMode())
	}
	if old.Speed != cur.Speed {
		s.emitProp("Rate", cur.Speed)
	}
	if old.Shuffle != cur.Shuffle {
		s.emitProp("Shuffle", cur.Shuffle)
	}
	if old.Volume != cur.Volume || old.Muted != cur.Muted {
		vol := cur.Volume / 100
		if cur.Muted {
			vol = 0
		}
		s.emitProp("Volume", vol)
	}
	canPlay := cur.Loaded()
	canNav := cur.PlaylistCount > 1
	if old.Loaded() != canPlay {
		s.emitProp("CanPlay", canPlay)
		s.emitProp("CanPause", canPlay)
	}
	if (old.PlaylistCount > 1) != canNav {
		s.emitProp("CanGoNext", canNav)
		s.emitProp("CanGoPrevious", canNav)
	}
	canSeek := cur.Loaded() && cur.Duration > 0
	if (old.Loaded() && old.Duration > 0) != canSeek {
		s.emitProp("CanSeek", canSeek)
	}
	if old.Path != cur.Path || old.MediaTitle != cur.MediaTitle || old.Duration != cur.Duration ||
		!metadataEqual(old.Metadata, cur.Metadata) {
		s.emitProp("Metadata", metadata(cur))
	}
	// Seeked fires on any discontinuous position jump (>2s between reports).
	if cur.Loaded() && old.Loaded() && math.Abs(cur.Position-old.Position) > 2 {
		s.conn.Emit(Path, IfPlayer+".Seeked", s.position())
	}
	s.props.SetMust(IfPlayer, "Position", s.position())
}

// emitProp updates the stored value and emits PropertiesChanged. Exported
// props.Emit is unexported in godbus, so the signal goes out by hand.
func (s *Service) emitProp(name string, value any) {
	s.props.SetMust(IfPlayer, name, value)
	s.conn.Emit(Path, "org.freedesktop.DBus.Properties.PropertiesChanged",
		IfPlayer, map[string]dbus.Variant{name: dbus.MakeVariant(value)}, []string{})
}

func metadataEqual(a, b map[string]any) bool {
	if len(a) != len(b) {
		return false
	}
	for k, va := range a {
		if fmt.Sprint(va) != fmt.Sprint(b[k]) {
			return false
		}
	}
	return true
}

// metadata builds the MPRIS Metadata dict from the snapshot.
func metadata(snap state.Snapshot) map[string]dbus.Variant {
	m := map[string]dbus.Variant{}
	track := int64(0)
	if snap.PlaylistPos >= 0 {
		track = snap.PlaylistPos
	}
	m["mpris:trackid"] = dbus.MakeVariant(dbus.ObjectPath(fmt.Sprintf("%s%d", trackBase, track)))
	if snap.Duration > 0 {
		m["mpris:length"] = dbus.MakeVariant(int64(snap.Duration * 1e6))
	}
	title := snap.MediaTitle
	if title == "" && snap.Path != "" {
		title = filepath.Base(strings.TrimPrefix(snap.Path, "file://"))
	}
	if title != "" {
		m["xesam:title"] = dbus.MakeVariant(title)
	}
	if snap.Path != "" {
		m["xesam:url"] = dbus.MakeVariant(snap.Path)
	}
	for k, v := range snap.Metadata {
		str, _ := v.(string)
		switch strings.ToLower(k) {
		case "artist":
			m["xesam:artist"] = dbus.MakeVariant([]string{str})
		case "album":
			m["xesam:album"] = dbus.MakeVariant(str)
		case "genre":
			m["xesam:genre"] = dbus.MakeVariant([]string{str})
		case "date":
			m["xesam:contentCreated"] = dbus.MakeVariant(str)
		case "comment":
			m["xesam:comment"] = dbus.MakeVariant([]string{str})
		case "icy-title", "title":
			m["xesam:title"] = dbus.MakeVariant(str)
		}
	}
	return m
}

const introspectXML = `<node>
  <interface name="org.freedesktop.DBus.Introspectable">
    <method name="Introspect"><arg name="out" type="s" direction="out"/></method>
  </interface>
  <interface name="org.freedesktop.DBus.Properties">
    <method name="Get"><arg name="interface" type="s" direction="in"/><arg name="property" type="s" direction="in"/><arg name="value" type="v" direction="out"/></method>
    <method name="Set"><arg name="interface" type="s" direction="in"/><arg name="property" type="s" direction="in"/><arg name="value" type="v" direction="in"/></method>
    <method name="GetAll"><arg name="interface" type="s" direction="in"/><arg name="properties" type="a{sv}" direction="out"/></method>
    <signal name="PropertiesChanged"><arg name="interface" type="s"/><arg name="changed_properties" type="a{sv}"/><arg name="invalidated_properties" type="as"/></signal>
  </interface>
  <interface name="org.mpris.MediaPlayer2">
    <method name="Raise"/><method name="Quit"/>
    <property name="CanQuit" type="b" access="read"/>
    <property name="CanRaise" type="b" access="read"/>
    <property name="HasTrackList" type="b" access="read"/>
    <property name="Identity" type="s" access="read"/>
    <property name="DesktopEntry" type="s" access="read"/>
    <property name="SupportedUriSchemes" type="as" access="read"/>
    <property name="SupportedMimeTypes" type="as" access="read"/>
  </interface>
  <interface name="org.mpris.MediaPlayer2.Player">
    <method name="Next"/><method name="Previous"/><method name="Pause"/>
    <method name="PlayPause"/><method name="Stop"/><method name="Play"/>
    <method name="Seek"><arg name="Offset" type="x" direction="in"/></method>
    <method name="SetPosition"><arg name="TrackId" type="o" direction="in"/><arg name="Position" type="x" direction="in"/></method>
    <method name="OpenUri"><arg name="Uri" type="s" direction="in"/></method>
    <signal name="Seeked"><arg name="Position" type="x"/></signal>
    <property name="PlaybackStatus" type="s" access="read"/>
    <property name="LoopStatus" type="s" access="readwrite"/>
    <property name="Rate" type="d" access="readwrite"/>
    <property name="Shuffle" type="b" access="readwrite"/>
    <property name="Metadata" type="a{sv}" access="read"/>
    <property name="Volume" type="d" access="readwrite"/>
    <property name="Position" type="x" access="read"/>
    <property name="MinimumRate" type="d" access="read"/>
    <property name="MaximumRate" type="d" access="read"/>
    <property name="CanGoNext" type="b" access="read"/>
    <property name="CanGoPrevious" type="b" access="read"/>
    <property name="CanPlay" type="b" access="read"/>
    <property name="CanPause" type="b" access="read"/>
    <property name="CanSeek" type="b" access="read"/>
    <property name="CanControl" type="b" access="read"/>
  </interface>
</node>`
