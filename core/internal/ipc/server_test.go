package ipc

import (
	"bufio"
	"context"
	"encoding/json"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
	"time"

	dankipc "github.com/duxlabs-dev/dux-go/ipc"
	"github.com/frontyard/dvideo/core/internal/state"
	"github.com/frontyard/dvideo/core/internal/subs"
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
	initial := store.Details()
	if initial.Playlist == nil || initial.TrackList == nil {
		t.Fatalf("initial details should be empty lists, got %#v", initial)
	}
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

func TestSubscribeReplaysCachedPlayerState(t *testing.T) {
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
	t.Setenv("XDG_CACHE_HOME", t.TempDir())

	deps := &Deps{Version: "test", Store: state.New()}
	deps.Store.Update(state.Snapshot{
		Position:   42,
		Duration:   100,
		Path:       "file:///tmp/a.mp4",
		MediaTitle: "a.mp4",
	})
	deps.Store.UpdateDetails(
		[]map[string]any{{"filename": "a.mp4"}},
		[]map[string]any{{"id": float64(1), "type": "sub"}},
		true, true,
	)

	srv := NewServer(deps)
	t.Cleanup(func() { deps.Files.Close() })
	if err := srv.Listen(); err != nil {
		t.Fatalf("listen: %v", err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() { done <- srv.Serve(ctx) }()
	t.Cleanup(func() {
		cancel()
		_ = srv.Close()
		select {
		case err := <-done:
			if err != nil {
				t.Errorf("serve: %v", err)
			}
		case <-time.After(2 * time.Second):
			t.Error("server did not stop")
		}
	})

	conn, err := net.Dial("unix", srv.SocketPath())
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(2 * time.Second))

	decoder := json.NewDecoder(conn)
	var capabilities map[string]any
	if err := decoder.Decode(&capabilities); err != nil {
		t.Fatalf("read capabilities: %v", err)
	}
	request := map[string]any{
		"id":     1,
		"method": "subscribe",
		"params": map[string]any{"topics": []string{TopicPlayer, TopicPlaylist, TopicTrackList}},
	}
	if err := json.NewEncoder(conn).Encode(request); err != nil {
		t.Fatalf("write subscribe: %v", err)
	}
	var subscribeResponse struct {
		Error string `json:"error"`
	}
	if err := decoder.Decode(&subscribeResponse); err != nil {
		t.Fatalf("read subscribe response: %v", err)
	}
	if subscribeResponse.Error != "" {
		t.Fatalf("subscribe error: %s", subscribeResponse.Error)
	}

	events := map[string]json.RawMessage{}
	for len(events) < 3 {
		var event struct {
			Topic string          `json:"event"`
			Data  json.RawMessage `json:"data"`
		}
		if err := decoder.Decode(&event); err != nil {
			t.Fatalf("read replayed event: %v", err)
		}
		events[event.Topic] = event.Data
	}

	var snap state.Snapshot
	if err := json.Unmarshal(events[TopicPlayer], &snap); err != nil {
		t.Fatalf("decode player replay: %v", err)
	}
	if snap.Position != 42 || snap.MediaTitle != "a.mp4" {
		t.Fatalf("bad player replay: %+v", snap)
	}

	var playlist struct {
		Playlist []map[string]any `json:"playlist"`
	}
	if err := json.Unmarshal(events[TopicPlaylist], &playlist); err != nil {
		t.Fatalf("decode playlist replay: %v", err)
	}
	if len(playlist.Playlist) != 1 || playlist.Playlist[0]["filename"] != "a.mp4" {
		t.Fatalf("bad playlist replay: %+v", playlist.Playlist)
	}

	var tracks struct {
		TrackList []map[string]any `json:"trackList"`
	}
	if err := json.Unmarshal(events[TopicTrackList], &tracks); err != nil {
		t.Fatalf("decode trackList replay: %v", err)
	}
	if len(tracks.TrackList) != 1 || tracks.TrackList[0]["type"] != "sub" {
		t.Fatalf("bad trackList replay: %+v", tracks.TrackList)
	}
}

func TestSubsCuesUsesExternalPath(t *testing.T) {
	if _, err := exec.LookPath("ffmpeg"); err != nil {
		t.Skip("ffmpeg not available")
	}
	path := filepath.Join(t.TempDir(), "sidecar.srt")
	data := "1\n00:00:01,250 --> 00:00:03,500\nExternal cue\n"
	if err := os.WriteFile(path, []byte(data), 0o600); err != nil {
		t.Fatal(err)
	}
	subs.InvalidateAll()

	client, serverConn := net.Pipe()
	defer client.Close()
	defer serverConn.Close()
	_ = client.SetDeadline(time.Now().Add(5 * time.Second))
	writer := dankipc.NewConnWriter(serverConn)

	type cue struct {
		Start float64 `json:"start"`
		End   float64 `json:"end"`
		Text  string  `json:"text"`
	}
	type response struct {
		Result struct {
			Cues         []cue  `json:"cues"`
			ExternalPath string `json:"externalPath"`
		} `json:"result"`
		Error string `json:"error"`
	}
	responses := make(chan response, 1)
	go func() {
		var resp response
		if err := json.NewDecoder(client).Decode(&resp); err != nil {
			resp.Error = err.Error()
		}
		responses <- resp
	}()

	handleSubsCues(context.Background(), writer, Request{
		ID:     1,
		Method: "subs.cues",
		Params: map[string]any{
			"path":         "media-that-does-not-exist.mp4",
			"track":        float64(0),
			"externalPath": path,
		},
	})

	select {
	case resp := <-responses:
		if resp.Error != "" {
			t.Fatalf("subs.cues error: %s", resp.Error)
		}
		if resp.Result.ExternalPath != path {
			t.Fatalf("externalPath = %q, want %q", resp.Result.ExternalPath, path)
		}
		if len(resp.Result.Cues) != 1 || resp.Result.Cues[0].Text != "External cue" {
			t.Fatalf("bad cues: %+v", resp.Result.Cues)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("timed out waiting for subs.cues response")
	}
}

func routeRoundTrip(t *testing.T, deps *Deps, method string) map[string]any {
	t.Helper()
	client, serverConn := net.Pipe()
	defer client.Close()
	defer serverConn.Close()

	done := make(chan struct{})
	go func() {
		defer close(done)
		route(context.Background(), dankipc.NewConnWriter(serverConn), Request{ID: 1, Method: method}, deps)
	}()

	_ = client.SetReadDeadline(time.Now().Add(2 * time.Second))
	line, err := bufio.NewReader(client).ReadBytes('\n')
	if err != nil {
		t.Fatalf("read %s response: %v", method, err)
	}
	<-done

	var resp map[string]any
	if err := json.Unmarshal(line, &resp); err != nil {
		t.Fatalf("decode %s response: %v", method, err)
	}
	return resp
}

func TestUIReadyRequiresStartedShellAndSubscriptions(t *testing.T) {
	deps := &Deps{Store: state.New(), Bus: dankipc.NewEventBus()}

	readyResult := func() bool {
		t.Helper()
		resp := routeRoundTrip(t, deps, "ui.ready")
		if errText, ok := resp["error"].(string); ok {
			t.Fatalf("ui.ready error: %s", errText)
		}
		result, ok := resp["result"].(map[string]any)
		if !ok {
			t.Fatalf("ui.ready missing result: %v", resp)
		}
		ready, _ := result["ready"].(bool)
		return ready
	}

	if readyResult() {
		t.Fatal("ui.ready is true before the shell subscribes")
	}

	subClient, subServer := net.Pipe()
	defer subClient.Close()
	defer subServer.Close()
	subscriber := deps.Bus.NewSubscriber(context.Background(), dankipc.NewConnWriter(subServer))
	defer subscriber.Close()

	subscriber.Subscribe(TopicCmd)
	if readyResult() {
		t.Fatal("ui.ready is true with only the command subscription")
	}
	subscriber.Subscribe(TopicUI)
	if readyResult() {
		t.Fatal("ui.ready is true before the shell startup notification")
	}

	resp := routeRoundTrip(t, deps, "ui.started")
	if errText, ok := resp["error"].(string); ok {
		t.Fatalf("ui.started error: %s", errText)
	}
	if !readyResult() {
		t.Fatal("ui.ready is false after startup notification and subscriptions")
	}
}
