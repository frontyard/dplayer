package tray

import (
	"encoding/json"
	"os"
	"path/filepath"
	"time"

	"github.com/duxlabs-dev/dux-go/log"
	"github.com/fsnotify/fsnotify"
)

const dmsColorsFile = "dms-colors.json"

func hostCacheDir() string {
	if os.Getenv("FLATPAK_ID") != "" {
		if host := os.Getenv("HOST_XDG_CACHE_HOME"); host != "" {
			return host
		}
		if home, err := os.UserHomeDir(); err == nil {
			return filepath.Join(home, ".cache")
		}
	}
	cache, err := os.UserCacheDir()
	if err != nil {
		return ""
	}
	return cache
}

func dmsColorsPaths(cacheDir string) []string {
	return []string{
		filepath.Join(cacheDir, "dms", dmsColorsFile),
		filepath.Join(cacheDir, "DankMaterialShell", dmsColorsFile),
	}
}

func dmsMode(cacheDir string) string {
	for _, path := range dmsColorsPaths(cacheDir) {
		if mode := dmsModeFile(path); mode != "" {
			return mode
		}
	}
	return ""
}

func dmsModeFile(path string) string {
	data, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	var payload struct {
		Mode string `json:"mode"`
	}
	if err := json.Unmarshal(data, &payload); err != nil {
		return ""
	}
	switch payload.Mode {
	case "light", "dark":
		return payload.Mode
	default:
		return ""
	}
}

func existingDMSDirs(cacheDir string) []string {
	dirs := make([]string, 0, 2)
	for _, path := range dmsColorsPaths(cacheDir) {
		dir := filepath.Dir(path)
		st, err := os.Stat(dir)
		if err == nil && st.IsDir() {
			dirs = append(dirs, dir)
		}
	}
	return dirs
}

func (s *Service) startDMSModeWatch() {
	cacheDir := hostCacheDir()
	if cacheDir == "" {
		return
	}
	s.setDMSMode(dmsMode(cacheDir))
	dirs := existingDMSDirs(cacheDir)
	if len(dirs) == 0 {
		return
	}
	watcher, err := fsnotify.NewWatcher()
	if err != nil {
		log.Debugf("tray: dms mode watch unavailable: %v", err)
		return
	}
	watched := false
	for _, dir := range dirs {
		if err := watcher.Add(dir); err != nil {
			log.Debugf("tray: dms mode watch %s: %v", dir, err)
			continue
		}
		watched = true
	}
	if !watched {
		_ = watcher.Close()
		return
	}
	s.dmsWatcher = watcher
	go s.watchDMSModeEvents(watcher, cacheDir)
}

func (s *Service) watchDMSModeEvents(watcher *fsnotify.Watcher, cacheDir string) {
	var debounce *time.Timer
	for {
		select {
		case event, ok := <-watcher.Events:
			if !ok {
				return
			}
			if filepath.Base(event.Name) != dmsColorsFile {
				continue
			}
			if debounce != nil {
				debounce.Stop()
			}
			debounce = time.AfterFunc(100*time.Millisecond, func() {
				s.setDMSMode(dmsMode(cacheDir))
			})
		case err, ok := <-watcher.Errors:
			if !ok {
				return
			}
			log.Debugf("tray: dms mode watch: %v", err)
		}
	}
}
