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

var rootCmd = &cobra.Command{
	Use:   "dplayer [files...]",
	Short: "Dux Player — mpv-based audio/video player",
	Long: `dplayer plays audio and video through mpv, with a quickshell UI.

  dplayer file.mp4            open files in the running instance (starts it)
  dplayer                     show the window
  dplayer run                 launch backend + UI in the foreground
  dplayer ipc <method> [k=v]  send a raw IPC request`,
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
	Use:                   "ipc <method> [key=value...]",
	Short:                 "Send an IPC request to the running dplayer daemon",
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
