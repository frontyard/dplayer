package ipc

import (
	"context"
	"encoding/json"
	"os"
	"strings"

	duxfiles "github.com/duxlabs-dev/dux-go/files"
	dankipc "github.com/duxlabs-dev/dux-go/ipc"
	"github.com/duxlabs-dev/dux-go/ipc/params"
	"github.com/frontyard/dplayer/core/internal/state"
	"github.com/godbus/dbus/v5"
)

type Server = dankipc.Server
type Request = dankipc.Request
type ConnWriter = dankipc.ConnWriter
type Subscriber = dankipc.Subscriber

func NewServer(deps *Deps) *Server {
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
		AppName:    "dplayer",
		APIVersion: APIVersion,
		Bus:        deps.Bus,
		Capabilities: []string{
			"subscribe", "ui", "player", "files",
		},
		OnSubscribe: func(topics []string, _ *Subscriber) {
			deps.Files.Attach(topics)
			deps.FlushPending()
		},
	}

	return dankipc.NewServer(cfg, func(ctx context.Context, w *ConnWriter, req Request, _ *Subscriber) {
		route(ctx, w, req, deps)
	})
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
	case "player.open":
		handleOpen(w, req, deps)
	case "player.play", "player.pause", "player.toggle", "player.stop",
		"player.next", "player.previous", "player.quit":
		simpleCmd(w, req, deps)
	case "player.seek", "player.seekTo", "player.setPosition",
		"player.volume", "player.mute", "player.speed",
		"player.loop", "player.shuffle", "player.command":
		paramCmd(w, req, deps)
	case "ui.show":
		deps.Publish(TopicUI, map[string]any{"action": "show"})
		w.Respond(req.ID, map[string]any{"ok": true})
	case "system.colorScheme.get":
		w.Respond(req.ID, readColorScheme())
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
	"player.report", "player.status", "player.open",
	"player.play", "player.pause", "player.toggle", "player.stop",
	"player.next", "player.previous", "player.quit",
	"player.seek", "player.seekTo", "player.setPosition",
	"player.volume", "player.mute", "player.speed",
	"player.loop", "player.shuffle", "player.command",
	"ui.show", "app.quit", "system.colorScheme.get",
	"files.list", "files.watch", "files.unwatch", "files.stat",
	"files.count", "files.thumbnail", "files.icon", "files.userDirs",
	"files.size", "files.sizeCancel", "files.mkdir", "files.rename",
	"files.trash", "files.resolveLocation", "files.preview", "files.imageSize",
}

// readColorScheme queries the xdg-desktop-portal Settings interface for the
// org.freedesktop.appearance color-scheme (0 none, 1 dark, 2 light).
func readColorScheme() map[string]any {
	out := map[string]any{"available": false, "colorScheme": 0}
	conn, err := dbus.ConnectSessionBus()
	if err != nil {
		return out
	}
	defer conn.Close()

	var result dbus.Variant
	obj := conn.Object("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop")
	call := obj.Call("org.freedesktop.portal.Settings.Read", 0,
		"org.freedesktop.appearance", "color-scheme")
	if call.Err != nil {
		return out
	}
	if err := call.Store(&result); err != nil {
		return out
	}
	var inner dbus.Variant
	if err := result.Store(&inner); err != nil {
		return out
	}
	if v, ok := inner.Value().(uint32); ok {
		out["available"] = true
		out["colorScheme"] = v
	}
	return out
}

// handleReport ingests the state snapshot the UI pushes.
func handleReport(w *ConnWriter, req Request, deps *Deps) {
	raw, err := json.Marshal(req.Params)
	if err != nil {
		w.RespondError(req.ID, "bad params")
		return
	}
	var snap state.Snapshot
	if err := json.Unmarshal(raw, &snap); err != nil {
		w.RespondError(req.ID, "bad snapshot: "+err.Error())
		return
	}
	deps.Store.Update(snap)
	w.Respond(req.ID, map[string]any{"ok": true})
	// Fan the state out to `player` subscribers (CLI watchers, plugins).
	deps.Bus.Publish(TopicPlayer, snap)
}

func handleStatus(w *ConnWriter, req Request, deps *Deps) {
	snap, _ := deps.Store.Get()
	w.Respond(req.ID, snap)
}

// handleOpen accepts `dplayer open <uri...>` and turns them into UI events.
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

// simpleCmd forwards a no-argument player command to the UI.
func simpleCmd(w *ConnWriter, req Request, deps *Deps) {
	action := req.Method[len("player."):]
	deps.Publish(TopicCmd, map[string]any{"action": action})
	w.Respond(req.ID, map[string]any{"ok": true})
}

// paramCmd forwards a command with its params verbatim.
func paramCmd(w *ConnWriter, req Request, deps *Deps) {
	action := req.Method[len("player."):]
	data := map[string]any{"action": action}
	for k, v := range req.Params {
		data[k] = v
	}
	deps.Publish(TopicCmd, data)
	w.Respond(req.ID, map[string]any{"ok": true})
}
