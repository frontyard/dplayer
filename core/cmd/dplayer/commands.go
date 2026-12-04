package main

import (
	"bufio"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"net/url"
	"os"
	"path/filepath"
	"strings"

	"github.com/spf13/cobra"

	"github.com/duxlabs-dev/dux-go/ipc"
)

const ipcHelp = `
IPC:
  Use dplayer ipc <method> key=value. Values that parse as JSON become JSON
  values; everything else is sent as a string. Player control is asynchronous:
  a successful reply means accepted/queued, not that mpv already executed it.
  dplayer ipc describe returns the machine-readable method list.

Playback and opening:
  player.open               urls='["file:///a.mp4"]' or path=..., append=true|false
  player.play, player.pause, player.toggle, player.stop
  player.next, player.previous, player.quit
  player.seek               offset=SECONDS (relative)
  player.seekTo             position=SECONDS (absolute)
  player.setPosition        position=SECONDS (absolute alias)
  player.seekPercent        percent=0..100
  player.frameStep, player.frameBackStep
  player.volume             value=0..100
  player.mute               value=true|false
  player.speed              value=RATE
  player.loop               mode=no|file|playlist
  player.shuffle            value=true|false
  player.command            args='["mpv-command","arg"]' (raw mpv escape hatch)

Playlist, tracks, and subtitles:
  player.playlistPlayIndex  index=N
  player.playlistRemove     index=N
  player.playlistMove       from=N to=M
  player.playlistClear
  player.cycleAudio, player.cycleSubtitle, player.cycleSubVisibility
  player.setAudioId         id=N
  player.setSubtitleId      id=N
  player.screenshot

Window, state, and meta:
  ui.show, ui.hide, ui.toggle
  app.quit
  player.status             compact playback/window snapshot
  player.playlist           cached playlist entries
  player.trackList          cached audio/subtitle/video tracks
  player.report             UI-internal state upload
  system.colorScheme.get
  version, describe, ping, subscribe, unsubscribe

Events:
  subscribe                 topics='["player","player.playlist","player.trackList"]'
  Topics: player, player.playlist, player.trackList, system, tray,
  files:<watchId>. player.cmd and ui are internal bridge topics.

File-browser service used by the picker:
  files.list, files.watch, files.unwatch       directory listing and watches
  files.stat, files.count, files.thumbnail     metadata and thumbnails
  files.icon, files.userDirs                   icons and standard directories
  files.size, files.sizeCancel                 recursive size calculation
  files.mkdir, files.rename, files.trash       mutations
  files.resolveLocation, files.preview         picker navigation/text preview
  files.imageSize                              image dimensions

Environment overrides:
  DPLAYER_SOCKET=PATH            daemon socket override for dplayer ipc
  DPLAYER_SHELL_DIR=DIR          UI config directory (same as --config)
  DPLAYER_QML_DIR=DIR            preferred DuxPlayer QML plugin directory
  DPLAYER_QS_CHILD=1             use upstream qs instead of the bundled runtime
  DPLAYER_ENABLE_HOTRELOAD=1     hot-reload QML while developing
  DPLAYER_START_HIDDEN=1         start hidden (normally set by run --hidden)
  DPLAYER_HWDEC=MODE             mpv hardware decoding override (default auto)
  DPLAYER_AO=AO                  mpv audio output override (default pulse)
  DPLAYER_LOG_LEVEL=LEVEL        debug, info, warn, error, or fatal
  DPLAYER_LOG_FILE=PATH          append logs to a file as well as stderr
  DPLAYER_LOG_NO_COLOR=1         disable colored logs`

var rootCmd = &cobra.Command{
	Use:   "dplayer [files...]",
	Short: "Dux Player — mpv-based audio/video player",
	Long: `dplayer plays audio and video through mpv, with a quickshell UI.

Examples:
  dplayer file.mp4                     open files in the running instance (starts it)
  dplayer                              show the window
  dplayer open --append a.mp3 b.mp3    append files to the playlist
  dplayer run                          launch backend + UI in the foreground
  dplayer status --watch               stream playback state
  dplayer ipc player.seekPercent percent=50
` + ipcHelp,
	Args:                  cobra.ArbitraryArgs,
	DisableFlagsInUseLine: true,
	RunE: func(_ *cobra.Command, args []string) error {
		if len(args) == 0 {
			return callOrLaunch("ui.show", nil)
		}
		urls := make([]string, 0, len(args))
		for _, a := range args {
			urls = append(urls, toURL(a))
		}
		return callOrLaunch("player.open", map[string]any{"urls": urls})
	},
}

var openCmd = &cobra.Command{
	Use:   "open <uri...>",
	Short: "Open files or URLs in the running player",
	Args:  cobra.MinimumNArgs(1),
	RunE: func(cmd *cobra.Command, args []string) error {
		urls := make([]string, 0, len(args))
		for _, a := range args {
			urls = append(urls, toURL(a))
		}
		append, _ := cmd.Flags().GetBool("append")
		return callOrLaunch("player.open", map[string]any{"urls": urls, "append": append})
	},
}

var statusCmd = &cobra.Command{
	Use:   "status",
	Short: "Print the last reported playback state",
	RunE: func(cmd *cobra.Command, _ []string) error {
		watch, _ := cmd.Flags().GetBool("watch")
		socketPath, err := ipc.FindRunningSocketAny("dplayer")
		if err != nil {
			return fmt.Errorf("dplayer daemon not running: %w", err)
		}
		client, err := ipc.Dial(socketPath)
		if err != nil {
			return err
		}
		defer client.Close()

		if !watch {
			resp, err := client.Call(ipc.Request{ID: 1, Method: "player.status"})
			if err != nil {
				return err
			}
			if resp.Error != "" {
				return errors.New(resp.Error)
			}
			return printJSON(resp.Result)
		}
		return watchEvents(socketPath)
	},
}

var ipcCmd = &cobra.Command{
	Use:   "ipc <method> [key=value...]",
	Short: "Send an IPC request to the running dplayer daemon",
	Long:  "Send an IPC request to the running dplayer daemon." + ipcHelp,
	Example: `  dplayer ipc player.toggle
  dplayer ipc player.volume value=75
  dplayer ipc player.playlistMove from=0 to=2
  dplayer ipc player.command args='["cycle","sub-visibility"]'
  dplayer ipc subscribe topics='["player","player.playlist"]'`,
	Args:                  cobra.MinimumNArgs(1),
	DisableFlagsInUseLine: true,
	RunE: func(_ *cobra.Command, args []string) error {
		params, err := parseParams(args[1:])
		if err != nil {
			return err
		}
		socketPath := os.Getenv("DPLAYER_SOCKET")
		if socketPath == "" {
			socketPath, err = ipc.FindRunningSocketAny("dplayer")
			if err != nil {
				return fmt.Errorf("dplayer daemon not running: %w", err)
			}
		}
		client, err := ipc.Dial(socketPath)
		if err != nil {
			return err
		}
		defer client.Close()

		resp, err := client.Call(ipc.Request{ID: 1, Method: args[0], Params: params})
		if err != nil {
			return err
		}
		if resp.Error != "" {
			return errors.New(resp.Error)
		}
		return printJSON(resp.Result)
	},
}

func init() {
	rootCmd.PersistentFlags().StringVarP(shellApp.CustomConfigVar(), "config", "c", "", "Path to a UI config dir (containing shell.qml) (env: DPLAYER_SHELL_DIR)")
	openCmd.Flags().Bool("append", false, "Append to playlist instead of replacing")
	statusCmd.Flags().BoolP("watch", "w", false, "Stream player state changes")
	rootCmd.AddCommand(openCmd, statusCmd, ipcCmd)
	rootCmd.AddCommand(shellApp.Commands()...)
}

// callOrLaunch resolves the UI config before CallOrLaunch so a cold start
// with unresolvable config (dev build without -c/DPLAYER_SHELL_DIR) fails
// here with the real error — the spawned daemon-child would otherwise exit
// silently and the caller only sees "timed out waiting".
func callOrLaunch(method string, params map[string]any) error {
	if err := shellApp.ResolveConfig(nil, nil); err != nil {
		return err
	}
	return shellApp.CallOrLaunch(method, params)
}

func toURL(arg string) string {
	if u, err := url.Parse(arg); err == nil && u.Scheme != "" && len(u.Scheme) > 1 {
		return arg
	}
	abs, err := filepath.Abs(arg)
	if err != nil {
		return arg
	}
	return "file://" + abs
}

// watchEvents subscribes to the "player" topic and prints each snapshot.
func watchEvents(socketPath string) error {
	conn, err := net.Dial("unix", socketPath)
	if err != nil {
		return err
	}
	defer conn.Close()
	r := bufio.NewReader(conn)
	if _, err := r.ReadBytes('\n'); err != nil { // capabilities banner
		return err
	}
	req, _ := json.Marshal(ipc.Request{ID: 1, Method: "subscribe",
		Params: map[string]any{"topics": []string{"player"}}})
	if _, err := conn.Write(append(req, '\n')); err != nil {
		return err
	}
	line, err := r.ReadBytes('\n') // subscribe ack
	if err != nil {
		return err
	}
	var resp ipc.Response[any]
	if err := json.Unmarshal(line, &resp); err != nil {
		return err
	}
	if resp.Error != "" {
		return errors.New(resp.Error)
	}
	for {
		line, err := r.ReadBytes('\n')
		if err != nil {
			return err
		}
		var ev struct {
			Topic string `json:"event"`
			Data  any    `json:"data"`
		}
		if err := json.Unmarshal(line, &ev); err != nil {
			continue
		}
		if err := printJSON(ev.Data); err != nil {
			return err
		}
	}
}

func printJSON(v any) error {
	out, err := json.MarshalIndent(v, "", "  ")
	if err != nil {
		return err
	}
	_, err = fmt.Println(string(out))
	return err
}

// parseParams turns key=value pairs into a params map; JSON values decode.
func parseParams(args []string) (map[string]any, error) {
	params := map[string]any{}
	for _, arg := range args {
		key, val, ok := strings.Cut(arg, "=")
		if !ok || key == "" {
			return nil, fmt.Errorf("invalid param %q (want key=value)", arg)
		}
		var decoded any
		if err := json.Unmarshal([]byte(val), &decoded); err == nil {
			val = ""
			params[key] = decoded
			continue
		}
		if prev, dup := params[key]; dup {
			if list, ok := prev.([]any); ok {
				params[key] = append(list, val)
			} else {
				params[key] = []any{prev, val}
			}
			continue
		}
		params[key] = val
	}
	return params, nil
}
