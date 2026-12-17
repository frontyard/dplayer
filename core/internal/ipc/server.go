package ipc

import (
	"context"
	"encoding/json"
	"os"
	"slices"
	"strings"

	duxfiles "github.com/duxlabs-dev/dux-go/files"
	dankipc "github.com/duxlabs-dev/dux-go/ipc"
	"github.com/duxlabs-dev/dux-go/ipc/params"
	"github.com/frontyard/dvideo/core/internal/state"
	"github.com/frontyard/dvideo/core/internal/subs"
)

type Server = dankipc.Server
type Request = dankipc.Request
type ConnWriter = dankipc.ConnWriter
type Subscriber = dankipc.Subscriber

func NewServer(deps *Deps) *Server {
	if deps.Store == nil {
		deps.Store = state.New()
	}
	if deps.Bus == nil {
		deps.Bus = dankipc.NewEventBus()
	}
	if deps.Files == nil {
		cacheHome, err := os.UserCacheDir()
		if err != nil {
			cacheHome = os.TempDir()
		}
		deps.Files = duxfiles.NewService(deps.Bus, cacheHome, nil)
	}

	cfg := dankipc.Config{
		AppName:    "dvideo",
		APIVersion: APIVersion,
		Bus:        deps.Bus,
		Capabilities: []string{
			"subscribe", "ui", "player", "files",
		},
		OnSubscribe: func(topics []string, _ *Subscriber) {
			replayState(topics, deps)
			deps.Files.Attach(topics)
			deps.FlushPending()
		},
	}

	return dankipc.NewServer(cfg, func(ctx context.Context, w *ConnWriter, req Request, _ *Subscriber) {
		route(ctx, w, req, deps)
	})
}

// replayState gives late subscribers the same current snapshot they would
// have seen had they connected before the last player.report.
func replayState(topics []string, deps *Deps) {
	if slices.Contains(topics, TopicPlayer) {
		snap, _ := deps.Store.Get()
		deps.Bus.Publish(TopicPlayer, snap)
	}
	details := deps.Store.Details()
	if slices.Contains(topics, TopicPlaylist) {
		deps.Bus.Publish(TopicPlaylist, map[string]any{"playlist": details.Playlist})
	}
	if slices.Contains(topics, TopicTrackList) {
		deps.Bus.Publish(TopicTrackList, map[string]any{"trackList": details.TrackList})
	}
}

func route(ctx context.Context, w *ConnWriter, req Request, deps *Deps) {
	if strings.HasPrefix(req.Method, "files.") {
		routeFiles(ctx, w, req, deps)
		return
	}
	switch req.Method {
	case "version":
		w.Respond(req.ID, map[string]any{"version": deps.Version, "apiVersion": APIVersion})
	case "describe":
		w.Respond(req.ID, map[string]any{"apiVersion": APIVersion, "methods": methods})
	case "player.report":
		handleReport(w, req, deps)
	case "player.status":
		handleStatus(w, req, deps)
	case TopicPlaylist:
		w.Respond(req.ID, map[string]any{"playlist": deps.Store.Details().Playlist})
	case TopicTrackList:
		w.Respond(req.ID, map[string]any{"trackList": deps.Store.Details().TrackList})
	case "player.open":
		subs.InvalidateAll()
		handleOpen(w, req, deps)
	case "subs.cues":
		handleSubsCues(ctx, w, req)
	case "player.play", "player.pause", "player.toggle", "player.stop", "player.quit",
		"player.next", "player.previous", "player.playlistClear",
		"player.cycleAudio", "player.cycleSubtitle", "player.cycleSubVisibility",
		"player.frameStep", "player.frameBackStep", "player.screenshot":
		simpleCmd(w, req, deps)
	case "player.seek", "player.seekTo", "player.setPosition", "player.seekPercent",
		"player.volume", "player.mute", "player.speed",
		"player.loop", "player.shuffle", "player.setAudioId", "player.setSubtitleId",
		"player.playlistPlayIndex", "player.playlistRemove", "player.playlistMove",
		"player.command":
		paramCmd(w, req, deps)
	case "ui.show", "ui.hide", "ui.toggle":
		action := req.Method[len("ui."):]
		deps.Publish(TopicUI, map[string]any{"action": action})
		w.Respond(req.ID, map[string]any{"ok": true})
	case "ui.started":
		deps.markUIReady()
		w.Respond(req.ID, map[string]any{"ok": true})
	case "ui.ready":
		w.Respond(req.ID, map[string]any{"ready": deps.ShellReady()})
	case "system.colorScheme.get":
		w.Respond(req.ID, readAppearance())
	case "app.quit":
		deps.Publish(TopicCmd, map[string]any{"action": "quit"})
		w.Respond(req.ID, map[string]any{"ok": true})
		if deps.Quit != nil {
			go deps.Quit()
		}
	default:
		w.RespondError(req.ID, "unknown method: "+req.Method)
	}
}

var methods = []string{
	"version", "describe", "subscribe", "unsubscribe", "ping",
	"player.report", "player.status", "player.trackList", "player.open",
	"player.play", "player.pause", "player.toggle", "player.stop", "player.quit",
	"player.seek", "player.seekTo", "player.setPosition", "player.seekPercent",
	"player.volume", "player.mute", "player.speed",
	"player.loop", "player.cycleAudio", "player.cycleSubtitle", "player.cycleSubVisibility",
	"player.setAudioId", "player.setSubtitleId", "player.screenshot",
	"player.frameStep", "player.frameBackStep", "player.command",
	"player.next", "player.previous", "player.playlist",
	"player.playlistPlayIndex", "player.playlistRemove", "player.playlistMove",
	"player.playlistClear", "player.shuffle",
	"subs.cues",
	"ui.show", "ui.hide", "ui.toggle", "ui.started", "ui.ready", "app.quit", "system.colorScheme.get",
	"files.list", "files.watch", "files.unwatch", "files.stat",
	"files.count", "files.thumbnail", "files.icon", "files.userDirs",
	"files.size", "files.sizeCancel", "files.mkdir", "files.rename",
	"files.trash", "files.resolveLocation", "files.preview", "files.imageSize",
}

func Methods() []string {
	return append([]string(nil), methods...)
}

type decodedReport struct {
	snapshot     state.Snapshot
	playlist     []map[string]any
	trackList    []map[string]any
	hasPlaylist  bool
	hasTrackList bool
}

func decodeReport(params map[string]any) (decodedReport, error) {
	raw, err := json.Marshal(params)
	if err != nil {
		return decodedReport{}, err
	}
	var report decodedReport
	if err := json.Unmarshal(raw, &report.snapshot); err != nil {
		return decodedReport{}, err
	}
	var details state.Details
	if err := json.Unmarshal(raw, &details); err != nil {
		return decodedReport{}, err
	}
	_, report.hasPlaylist = params["playlist"]
	_, report.hasTrackList = params["trackList"]
	report.playlist = details.Playlist
	report.trackList = details.TrackList
	return report, nil
}

// handleReport ingests the state snapshot the UI pushes.
func handleReport(w *ConnWriter, req Request, deps *Deps) {
	report, err := decodeReport(req.Params)
	if err != nil {
		w.RespondError(req.ID, "bad snapshot: "+err.Error())
		return
	}
	deps.Store.UpdateDetails(report.playlist, report.trackList, report.hasPlaylist, report.hasTrackList)
	deps.Store.Update(report.snapshot)
	w.Respond(req.ID, map[string]any{"ok": true})
	// Fan the state out to `player` subscribers (CLI watchers, plugins).
	deps.Bus.Publish(TopicPlayer, report.snapshot)
	if report.hasPlaylist {
		deps.Bus.Publish(TopicPlaylist, map[string]any{"playlist": report.playlist})
	}
	if report.hasTrackList {
		deps.Bus.Publish(TopicTrackList, map[string]any{"trackList": report.trackList})
	}
}

func handleStatus(w *ConnWriter, req Request, deps *Deps) {
	snap, _ := deps.Store.Get()
	w.Respond(req.ID, snap)
}

// handleOpen accepts `dvideo open <uri...>` and turns them into UI events.
func handleOpen(w *ConnWriter, req Request, deps *Deps) {
	urls := params.StringSlice(req.Params, "urls")
	if single := params.StringOpt(req.Params, "path", ""); single != "" {
		urls = append([]string{single}, urls...)
	}
	if len(urls) == 0 {
		w.RespondError(req.ID, "player.open needs urls")
		return
	}
	append := params.BoolOpt(req.Params, "append", false)
	deps.Publish(TopicCmd, map[string]any{
		"action": "open",
		"urls":   urls,
		"append": append,
	})
	// Also raise the window.
	deps.Publish(TopicUI, map[string]any{"action": "show"})
	w.Respond(req.ID, map[string]any{"ok": true, "count": len(urls)})
}

func playerAction(method string) string {
	action := strings.TrimPrefix(method, "player.")
	if action == "previous" {
		return "prev"
	}
	return action
}

// simpleCmd forwards a no-argument player command to the UI.
func simpleCmd(w *ConnWriter, req Request, deps *Deps) {
	deps.Publish(TopicCmd, map[string]any{"action": playerAction(req.Method)})
	w.Respond(req.ID, map[string]any{"ok": true})
}

// paramCmd forwards a command with its params verbatim.
func paramCmd(w *ConnWriter, req Request, deps *Deps) {
	data := map[string]any{"action": playerAction(req.Method)}
	for k, v := range req.Params {
		data[k] = v
	}
	deps.Publish(TopicCmd, data)
	w.Respond(req.ID, map[string]any{"ok": true})
}

// handleSubsCues extracts the index-th subtitle stream of a media file or
// external subtitle file with the ffmpeg CLI and returns parsed cues.
func handleSubsCues(ctx context.Context, w *ConnWriter, req Request) {
	path := params.StringOpt(req.Params, "path", "")
	track := params.IntOpt(req.Params, "track", -1)
	externalPath := params.StringOpt(req.Params, "externalPath", "")
	if path == "" || track < 0 {
		w.RespondError(req.ID, "subs.cues needs path and track")
		return
	}
	sourcePath := path
	if externalPath != "" {
		sourcePath = externalPath
	}
	cues, err := subs.Extract(ctx, sourcePath, track)
	if err != nil {
		w.RespondError(req.ID, err.Error())
		return
	}
	w.Respond(req.ID, map[string]any{
		"cues":         cues,
		"path":         path,
		"track":        track,
		"externalPath": externalPath,
	})
}
