package ipc

import (
	"bytes"
	"context"
	"errors"
	"image"
	_ "image/gif"
	_ "image/jpeg"
	_ "image/png"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"unicode/utf8"

	"github.com/duxlabs-dev/dux-go/ipc/params"
)

// The bulk of the files protocol (list/watch/page/stat/count/thumbnails/
// mkdir/rename/trash/size) is served by dux-go/files.Service. The handlers
// below are the picker extras the library does not cover: typed-location
// resolution for the path bar and the preview pane's text/image reads.

func filesServiceReady(w *ConnWriter, req Request, deps *Deps) bool {
	if deps.Files != nil {
		return true
	}
	respondFilesError(w, req.ID, "UNAVAILABLE", "files service unavailable")
	return false
}

func respondFilesError(w *ConnWriter, id int, code, msg string) {
	_ = w.WriteResponse(map[string]any{"id": id, "error": msg, "code": code})
}

func filesErrorCode(err error) string {
	switch {
	case errors.Is(err, fs.ErrNotExist):
		return "ENOENT"
	case errors.Is(err, fs.ErrPermission):
		return "EACCES"
	default:
		return "EIO"
	}
}

// resolveLocation turns text typed into the picker's path bar into a
// navigable location: folders navigate, files reveal in their parent.
func handleResolveLocation(w *ConnWriter, req Request) {
	text := strings.TrimSpace(params.StringOpt(req.Params, "text", ""))
	if text == "" {
		respondFilesError(w, req.ID, "EINVAL", "empty location")
		return
	}
	if strings.Contains(text, "://") {
		respondFilesError(w, req.ID, "NOTSUPPORTED", "remote locations are not supported")
		return
	}

	var target string
	switch {
	case text == "~" || strings.HasPrefix(text, "~/"):
		home, err := os.UserHomeDir()
		if err != nil {
			respondFilesError(w, req.ID, "EINVAL", "no home directory")
			return
		}
		target = home + strings.TrimPrefix(text, "~")
	case strings.HasPrefix(text, "~"):
		respondFilesError(w, req.ID, "EOTHERHOME", "other users' homes are not supported")
		return
	case filepath.IsAbs(text):
		target = text
	default:
		base := params.StringOpt(req.Params, "path", "")
		if !filepath.IsAbs(base) {
			respondFilesError(w, req.ID, "EINVAL", "relative location without a base path")
			return
		}
		target = filepath.Join(base, text)
	}
	target = filepath.Clean(target)

	info, err := os.Stat(target)
	if err != nil {
		respondFilesError(w, req.ID, filesErrorCode(err), err.Error())
		return
	}
	location := map[string]any{"kind": "folder", "path": target, "select": []string{}}
	if !info.IsDir() {
		location["path"] = filepath.Dir(target)
		location["select"] = []string{target}
	}
	w.Respond(req.ID, map[string]any{"location": location})
}

// handlePreview reads the head of a text file for the preview pane.
func handlePreview(w *ConnWriter, req Request) {
	path := params.StringOpt(req.Params, "path", "")
	if path == "" {
		respondFilesError(w, req.ID, "EINVAL", "files.preview requires a path")
		return
	}
	maxBytes := params.IntOpt(req.Params, "bytes", 8192)
	if maxBytes <= 0 {
		maxBytes = 8192
	}

	info, err := os.Stat(path)
	if err != nil {
		respondFilesError(w, req.ID, filesErrorCode(err), err.Error())
		return
	}
	file, err := os.Open(path)
	if err != nil {
		respondFilesError(w, req.ID, filesErrorCode(err), err.Error())
		return
	}
	defer file.Close()

	buf := make([]byte, maxBytes)
	n, _ := io.ReadFull(file, buf)
	buf = buf[:n]

	binary := !utf8.Valid(buf) || bytes.IndexByte(buf, 0) >= 0
	out := map[string]any{
		"binary":    binary,
		"truncated": info.Size() > int64(n),
		"size":      info.Size(),
		"text":      "",
	}
	if !binary {
		out["text"] = string(buf)
	}
	w.Respond(req.ID, out)
}

// handleImageSize decodes just the header of an image for the preview pane.
func handleImageSize(w *ConnWriter, req Request) {
	path := params.StringOpt(req.Params, "path", "")
	if path == "" {
		respondFilesError(w, req.ID, "EINVAL", "files.imageSize requires a path")
		return
	}
	file, err := os.Open(path)
	if err != nil {
		respondFilesError(w, req.ID, filesErrorCode(err), err.Error())
		return
	}
	defer file.Close()

	cfg, _, err := image.DecodeConfig(file)
	if err != nil {
		respondFilesError(w, req.ID, "NOTSUPPORTED", "not a decodable image: "+err.Error())
		return
	}
	w.Respond(req.ID, map[string]any{"width": cfg.Width, "height": cfg.Height})
}

// routeFiles dispatches files.* methods: picker extras first, everything
// else to the dux-go files service.
func routeFiles(ctx context.Context, w *ConnWriter, req Request, deps *Deps) {
	switch req.Method {
	case "files.resolveLocation":
		handleResolveLocation(w, req)
	case "files.preview":
		handlePreview(w, req)
	case "files.imageSize":
		handleImageSize(w, req)
	default:
		if filesServiceReady(w, req, deps) {
			deps.Files.Handle(ctx, w, req)
		}
	}
}
