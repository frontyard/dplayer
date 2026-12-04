package ipc

import (
	"bufio"
	"encoding/json"
	"image"
	"image/png"
	"net"
	"os"
	"path/filepath"
	"testing"
	"time"

	dankipc "github.com/duxlabs-dev/dux-go/ipc"
)

func roundTrip(t *testing.T, method string, params map[string]any) map[string]any {
	t.Helper()
	client, server := net.Pipe()
	defer client.Close()

	w := dankipc.NewConnWriter(server)
	req := dankipc.Request{ID: 1, Method: method, Params: params}
	done := make(chan struct{})
	go func() {
		defer close(done)
		switch method {
		case "files.resolveLocation":
			handleResolveLocation(w, req)
		case "files.preview":
			handlePreview(w, req)
		case "files.imageSize":
			handleImageSize(w, req)
		}
	}()

	// json.Decoder does not drain a net.Pipe write fully, which would block
	// the writer; bufio reads the whole line in one go.
	_ = client.SetReadDeadline(time.Now().Add(2 * time.Second))
	line, err := bufio.NewReader(client).ReadBytes('\n')
	if err != nil {
		t.Fatalf("read response: %v", err)
	}
	var resp map[string]any
	if err := json.Unmarshal(line, &resp); err != nil {
		t.Fatalf("decode response: %v", err)
	}
	<-done
	return resp
}

func resultOf(t *testing.T, resp map[string]any) map[string]any {
	t.Helper()
	if errText, ok := resp["error"].(string); ok {
		t.Fatalf("unexpected error response: %v (code %v)", errText, resp["code"])
	}
	result, ok := resp["result"].(map[string]any)
	if !ok {
		t.Fatalf("missing result in %v", resp)
	}
	return result
}

func TestResolveLocation(t *testing.T) {
	dir := t.TempDir()
	sub := filepath.Join(dir, "sub")
	if err := os.Mkdir(sub, 0o755); err != nil {
		t.Fatal(err)
	}
	file := filepath.Join(dir, "notes.txt")
	if err := os.WriteFile(file, []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}
	home := t.TempDir()
	t.Setenv("HOME", home)

	cases := []struct {
		name       string
		text       string
		base       string
		wantPath   string
		wantSelect string
		wantCode   string
	}{
		{"absolute dir", sub, "", sub, "", ""},
		{"absolute file selects in parent", file, "", dir, file, ""},
		{"relative joins base", "sub", dir, sub, "", ""},
		{"relative without base", "sub", "", "", "", "EINVAL"},
		{"missing", filepath.Join(dir, "nope"), "", "", "", "ENOENT"},
		{"empty", "", "", "", "", "EINVAL"},
		{"remote unsupported", "sftp://host/x", "", "", "", "NOTSUPPORTED"},
		{"other home", "~bob/docs", "", "", "", "EOTHERHOME"},
		{"tilde expands", "~", "", home, "", ""},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			resp := roundTrip(t, "files.resolveLocation", map[string]any{"text": tc.text, "path": tc.base})
			if tc.wantCode != "" {
				if resp["code"] != tc.wantCode {
					t.Fatalf("want code %q, got %v (%v)", tc.wantCode, resp["code"], resp["error"])
				}
				return
			}
			location := resultOf(t, resp)["location"].(map[string]any)
			if location["path"] != tc.wantPath {
				t.Fatalf("want path %q, got %v", tc.wantPath, location["path"])
			}
			sel, _ := location["select"].([]any)
			switch {
			case tc.wantSelect == "" && len(sel) != 0:
				t.Fatalf("unexpected select %v", sel)
			case tc.wantSelect != "" && (len(sel) != 1 || sel[0] != tc.wantSelect):
				t.Fatalf("want select [%q], got %v", tc.wantSelect, sel)
			}
		})
	}
}

func TestPreview(t *testing.T) {
	dir := t.TempDir()
	text := filepath.Join(dir, "notes.txt")
	if err := os.WriteFile(text, []byte("hello\nworld\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	bin := filepath.Join(dir, "bin.dat")
	if err := os.WriteFile(bin, []byte{'a', 0, 'b'}, 0o644); err != nil {
		t.Fatal(err)
	}

	resp := roundTrip(t, "files.preview", map[string]any{"path": text, "bytes": 8192})
	result := resultOf(t, resp)
	if result["text"] != "hello\nworld\n" || result["binary"] != false {
		t.Fatalf("bad text preview: %v", result)
	}

	resp = roundTrip(t, "files.preview", map[string]any{"path": bin, "bytes": 8192})
	result = resultOf(t, resp)
	if result["binary"] != true || result["text"] != "" {
		t.Fatalf("binary file should report binary with no text: %v", result)
	}

	resp = roundTrip(t, "files.preview", map[string]any{"path": text, "bytes": 4})
	result = resultOf(t, resp)
	if result["truncated"] != true || result["text"] != "hell" {
		t.Fatalf("truncation not detected: %v", result)
	}

	resp = roundTrip(t, "files.preview", map[string]any{"path": filepath.Join(dir, "nope")})
	if resp["code"] != "ENOENT" {
		t.Fatalf("want ENOENT, got %v", resp)
	}

	resp = roundTrip(t, "files.preview", map[string]any{})
	if resp["code"] != "EINVAL" {
		t.Fatalf("want EINVAL for missing path, got %v", resp)
	}
}

func TestImageSize(t *testing.T) {
	dir := t.TempDir()
	img := filepath.Join(dir, "pic.png")
	file, err := os.Create(img)
	if err != nil {
		t.Fatal(err)
	}
	if err := png.Encode(file, image.NewRGBA(image.Rect(0, 0, 2, 3))); err != nil {
		t.Fatal(err)
	}
	file.Close()

	resp := roundTrip(t, "files.imageSize", map[string]any{"path": img})
	result := resultOf(t, resp)
	if result["width"] != float64(2) || result["height"] != float64(3) {
		t.Fatalf("bad dimensions: %v", result)
	}

	text := filepath.Join(dir, "notes.txt")
	if err := os.WriteFile(text, []byte("not an image"), 0o644); err != nil {
		t.Fatal(err)
	}
	resp = roundTrip(t, "files.imageSize", map[string]any{"path": text})
	if resp["error"] == nil {
		t.Fatalf("text file should not decode as an image: %v", resp)
	}
}
