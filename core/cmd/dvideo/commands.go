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
	"sort"
	"strings"
	"time"

	"github.com/spf13/cobra"

	"github.com/duxlabs-dev/dux-go/ipc"
	"github.com/frontyard/dvideo/core/internal/uistartup"
)

const ipcHelp = `
IPC:
  Use dvideo ipc <method> key=value. Values that parse as JSON become JSON
  values; everything else is sent as a string. Player control is asynchronous:
  a successful reply means accepted/queued, not already executed by the player.
  dvideo ipc describe returns the machine-readable method list.

Playback and opening:
  player.open               urls='["file:///a.mp4"]' or path=..., append=true|false
  player.play, player.pause, player.toggle, player.stop
  player.next, player.previous, player.quit
  player.seek               offset=SECONDS (relative)
  player.seekTo             position=SECONDS (absolute)
  player.setPosition        position=SECONDS (absolute alias)
  player.seekPercent        percent=0..100
  player.volume             value=0..100
  player.mute               value=true|false
  player.speed              value=RATE
  player.loop               mode=no|file|playlist
  player.shuffle            value=true|false
  player.frameStep, player.frameBackStep
  player.command            args='["seek",5,"relative"]' (raw mpv command)

Playlist:
  player.playlistPlayIndex  index=N
  player.playlistRemove     index=N
  player.playlistClear
  player.playlistMove       from=N to=M
  player.playlist           cached playlist entries

Tracks and subtitles:
  player.cycleAudio, player.cycleSubtitle, player.cycleSubVisibility
  player.setAudioId         id=N
  player.setSubtitleId      id=N
  player.screenshot
  subs.cues                 path=... track=N, optional externalPath=...
                            (track is the subtitle-stream index in that source)

Window, state, and meta:
  ui.show, ui.hide, ui.toggle
  ui.started                internal shell startup notification
  ui.ready                  internal startup readiness probe
  app.quit
  player.status             compact playback/window snapshot
  player.trackList          cached audio/subtitle/video tracks
  player.report             UI-internal state upload
  system.colorScheme.get
  version, describe, ping, subscribe, unsubscribe

Events:
  subscribe                 topics='["player","player.trackList","player.playlist"]'
  Topics: player, player.trackList, player.playlist, system, files:<watchId>.
  player.cmd and ui are internal bridge topics.

File-browser service used by the picker:
  files.list, files.watch, files.unwatch       directory listing and watches
  files.stat, files.count, files.thumbnail     metadata and thumbnails
  files.icon, files.userDirs                   icons and standard directories
  files.size, files.sizeCancel                 recursive size calculation
  files.mkdir, files.rename, files.trash       mutations
  files.resolveLocation, files.preview         picker navigation/text preview
  files.imageSize                              image dimensions

Environment overrides:
  DVIDEO_SOCKET=PATH            daemon socket override for dvideo ipc
  DVIDEO_SHELL_DIR=DIR          UI config directory (same as --config)
  DVIDEO_QML_DIR=DIR            preferred DuxVideo QML plugin directory
  DVIDEO_QS_CHILD=1             use upstream qs instead of the bundled runtime
  DVIDEO_ENABLE_HOTRELOAD=1     hot-reload QML while developing
  DVIDEO_START_HIDDEN=1         start hidden (normally set by run --hidden)
  DVIDEO_HWDEC=MODE             mpv hardware decoding override (default auto)
  DVIDEO_AO=AO                  mpv audio output override (default pulse)
  DVIDEO_LOG_LEVEL=LEVEL        debug, info, warn, error, or fatal
  DVIDEO_LOG_FILE=PATH          append logs to a file as well as stderr
  DVIDEO_LOG_NO_COLOR=1         disable colored logs`

var rootCmd = &cobra.Command{
	Use:   "dvideo [files...]",
	Short: "Dux Video — audio/video player",
	Long: `dvideo plays one audio or video file at a time through mpv,
with a quickshell UI.

Examples:
  dvideo file.mp4                     open a file in the running instance (starts it)
  dvideo                              show the window
  dvideo run                          launch backend + UI in the foreground
  dvideo status --watch               stream playback state
  dvideo ipc player.seekPercent percent=50
` + ipcHelp,
	Args:                  cobra.ArbitraryArgs,
	DisableFlagsInUseLine: true,
	RunE: func(cmd *cobra.Command, args []string) error {
		var err error
		if len(args) == 0 {
			err = callOrLaunch("ui.show", nil)
		} else {
			err = callOrLaunch("player.open", map[string]any{"urls": expandArgs(args)})
		}
		return silenceRuntimeError(cmd, err)
	},
}

var openCmd = &cobra.Command{
	Use:   "open <uri...>",
	Short: "Open a file or URL in the running player",
	Args:  cobra.MinimumNArgs(1),
	RunE: func(cmd *cobra.Command, args []string) error {
		append, _ := cmd.Flags().GetBool("append")
		err := callOrLaunch("player.open", map[string]any{"urls": expandArgs(args), "append": append})
		return silenceRuntimeError(cmd, err)
	},
}

var versionCmd = &cobra.Command{
	Use:   "version",
	Short: "Show version information",
	Run: func(cmd *cobra.Command, _ []string) {
		fmt.Fprintf(cmd.OutOrStdout(), "dvideo %s (commit %s, built %s)\n", Version, Commit, BuildTime)
	},
}

var statusCmd = &cobra.Command{
	Use:   "status",
	Short: "Print the last reported playback state",
	RunE: func(cmd *cobra.Command, _ []string) error {
		watch, _ := cmd.Flags().GetBool("watch")
		socketPath, err := ipc.FindRunningSocketAny("dvideo")
		if err != nil {
			return fmt.Errorf("dvideo daemon not running: %w", err)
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
	Short: "Send an IPC request to the running dvideo daemon",
	Long:  "Send an IPC request to the running dvideo daemon." + ipcHelp,
	Example: `  dvideo ipc player.toggle
  dvideo ipc player.volume value=75
  dvideo ipc player.cycleSubtitle
  dvideo ipc subscribe topics='["player"]'`,
	Args:                  cobra.MinimumNArgs(1),
	DisableFlagsInUseLine: true,
	RunE: func(_ *cobra.Command, args []string) error {
		params, err := parseParams(args[1:])
		if err != nil {
			return err
		}
		socketPath := os.Getenv("DVIDEO_SOCKET")
		if socketPath == "" {
			socketPath, err = ipc.FindRunningSocketAny("dvideo")
			if err != nil {
				return fmt.Errorf("dvideo daemon not running: %w", err)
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
	rootCmd.PersistentFlags().StringVarP(shellApp.CustomConfigVar(), "config", "c", "", "Path to a UI config dir (containing shell.qml) (env: DVIDEO_SHELL_DIR)")
	openCmd.Flags().Bool("append", false, "Append to playlist instead of replacing")
	statusCmd.Flags().BoolP("watch", "w", false, "Stream player state changes")
	rootCmd.AddCommand(openCmd, versionCmd, statusCmd, ipcCmd)
	rootCmd.AddCommand(shellApp.Commands()...)
}

const (
	uiReadyTimeout = 15 * time.Second
	uiReadyPoll    = 200 * time.Millisecond
)

func silenceRuntimeError(cmd *cobra.Command, err error) error {
	if err == nil {
		return nil
	}
	cmd.SilenceUsage = true
	cmd.SilenceErrors = true
	return err
}

// callOrLaunch resolves the UI config before CallOrLaunch so a cold start
// with unresolvable config (dev build without -c/DVIDEO_SHELL_DIR) fails
// here with the real error — the spawned daemon-child would otherwise exit
// silently and the caller only sees "timed out waiting".
func callOrLaunch(method string, params map[string]any) error {
	if err := shellApp.ResolveConfig(nil, nil); err != nil {
		return err
	}
	startedAt := time.Now()
	if err := shellApp.CallOrLaunch(method, params); err != nil {
		return withStartupReport(err, startedAt)
	}
	return waitForUIReady(startedAt)
}

func waitForUIReady(since time.Time) error {
	deadline := time.Now().Add(uiReadyTimeout)
	for {
		if report, ok := freshStartupReport(since); ok {
			return errors.New(startupReportMessage(report))
		}
		ready, err := queryUIReady()
		switch {
		case err == nil && ready:
			return nil
		case time.Now().After(deadline):
			return errors.New("timed out waiting for dvideo UI to start; run `dvideo run` in the foreground for live UI output")
		default:
			time.Sleep(uiReadyPoll)
		}
	}
}

func queryUIReady() (bool, error) {
	socketPath, err := ipc.FindRunningSocketAny("dvideo")
	if err != nil {
		return false, err
	}
	conn, err := net.DialTimeout("unix", socketPath, 500*time.Millisecond)
	if err != nil {
		return false, err
	}
	defer conn.Close()
	if err := conn.SetDeadline(time.Now().Add(time.Second)); err != nil {
		return false, err
	}

	r := bufio.NewReader(conn)
	if _, err := r.ReadBytes('\n'); err != nil {
		return false, err
	}
	req, err := json.Marshal(ipc.Request{ID: 1, Method: "ui.ready"})
	if err != nil {
		return false, err
	}
	if _, err := conn.Write(append(req, '\n')); err != nil {
		return false, err
	}
	line, err := r.ReadBytes('\n')
	if err != nil {
		return false, err
	}

	var resp ipc.Response[any]
	if err := json.Unmarshal(line, &resp); err != nil {
		return false, err
	}
	if resp.Error != "" {
		if strings.HasPrefix(resp.Error, "unknown method:") {
			return true, nil
		}
		return false, errors.New(resp.Error)
	}
	if resp.Result == nil {
		return false, errors.New("ui.ready returned no result")
	}
	result, ok := (*resp.Result).(map[string]any)
	if !ok {
		return false, fmt.Errorf("unexpected ui.ready result type %T", *resp.Result)
	}
	ready, _ := result["ready"].(bool)
	return ready, nil
}

func freshStartupReport(since time.Time) (uistartup.Report, bool) {
	report, err := uistartup.Read()
	if err != nil || !report.Fresh(since) {
		return uistartup.Report{}, false
	}
	return report, true
}

func withStartupReport(err error, since time.Time) error {
	report, ok := freshStartupReport(since)
	if !ok {
		return err
	}
	return fmt.Errorf("%w\n\n%s", err, startupReportMessage(report))
}

func startupReportMessage(report uistartup.Report) string {
	details := report.Excerpt(1600)
	if details == "" {
		details = "No diagnostic output was captured."
	}
	return fmt.Sprintf("ui failed during startup:\n\n%s\n\nfull UI crash report: %s", details, report.Path)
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

// videoExts are the file extensions expanded when a directory is opened.
// Sorted alphabetically; matched case-insensitively.
var videoExts = map[string]bool{
	".3gp": true, ".avi": true, ".flv": true, ".m2ts": true, ".m4v": true,
	".mkv": true, ".mov": true, ".mp4": true, ".mpeg": true, ".mpg": true,
	".mts": true, ".ogv": true, ".ts": true, ".vob": true, ".webm": true,
	".wmv": true,
}

// expandArgs turns file arguments into URLs, expanding directories into the
// naturally sorted list of video files they contain.
func expandArgs(args []string) []string {
	urls := make([]string, 0, len(args))
	for _, a := range args {
		if u, err := url.Parse(a); err == nil && u.Scheme != "" && len(u.Scheme) > 1 {
			urls = append(urls, a)
			continue
		}
		info, err := os.Stat(a)
		if err != nil || !info.IsDir() {
			urls = append(urls, toURL(a))
			continue
		}
		entries, err := os.ReadDir(a)
		if err != nil {
			urls = append(urls, toURL(a))
			continue
		}
		names := make([]string, 0, len(entries))
		for _, e := range entries {
			if e.IsDir() {
				continue
			}
			if videoExts[strings.ToLower(filepath.Ext(e.Name()))] {
				names = append(names, e.Name())
			}
		}
		sort.SliceStable(names, func(i, j int) bool { return naturalLess(names[i], names[j]) })
		for _, n := range names {
			urls = append(urls, toURL(filepath.Join(a, n)))
		}
	}
	return urls
}

// naturalLess orders strings so embedded numbers compare numerically
// ("ep2" before "ep10").
func naturalLess(a, b string) bool {
	ai, bi := 0, 0
	for ai < len(a) && bi < len(b) {
		ac, bc := a[ai], b[bi]
		aDigit, bDigit := ac >= '0' && ac <= '9', bc >= '0' && bc <= '9'
		if aDigit && bDigit {
			as, bs := ai, bi
			for ai < len(a) && a[ai] >= '0' && a[ai] <= '9' {
				ai++
			}
			for bi < len(b) && b[bi] >= '0' && b[bi] <= '9' {
				bi++
			}
			an, bn := strings.TrimLeft(a[as:ai], "0"), strings.TrimLeft(b[bs:bi], "0")
			if len(an) != len(bn) {
				return len(an) < len(bn)
			}
			if an != bn {
				return an < bn
			}
			continue
		}
		if ac != bc {
			return ac < bc
		}
		ai++
		bi++
	}
	return len(a)-ai < len(b)-bi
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
