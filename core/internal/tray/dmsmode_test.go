package tray

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/frontyard/dplayer/core/internal/ipc"
)

func TestDMSMode(t *testing.T) {
	cache := t.TempDir()
	writeColors := func(dir, body string) {
		t.Helper()
		fullDir := filepath.Join(cache, dir)
		if err := os.MkdirAll(fullDir, 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(fullDir, dmsColorsFile), []byte(body), 0o644); err != nil {
			t.Fatal(err)
		}
	}

	if got := dmsMode(cache); got != "" {
		t.Errorf("missing colors mode is %q, want empty", got)
	}

	writeColors("DankMaterialShell", `{"mode":"dark"}`)
	if got := dmsMode(cache); got != "dark" {
		t.Errorf("legacy colors mode is %q, want dark", got)
	}

	writeColors("dms", `{"mode":"light"}`)
	if got := dmsMode(cache); got != "light" {
		t.Errorf("primary colors mode is %q, want light", got)
	}

	writeColors("dms", `{"mode":"unknown"}`)
	if got := dmsMode(cache); got != "dark" {
		t.Errorf("unknown primary mode fallback is %q, want legacy dark", got)
	}
}

func TestExistingDMSDirs(t *testing.T) {
	cache := t.TempDir()
	if got := existingDMSDirs(cache); len(got) != 0 {
		t.Fatalf("missing cache dirs are %v, want none", got)
	}
	for _, dir := range []string{"dms", "DankMaterialShell"} {
		if err := os.Mkdir(filepath.Join(cache, dir), 0o755); err != nil {
			t.Fatal(err)
		}
	}
	got := existingDMSDirs(cache)
	want := []string{filepath.Join(cache, "dms"), filepath.Join(cache, "DankMaterialShell")}
	if len(got) != len(want) || got[0] != want[0] || got[1] != want[1] {
		t.Errorf("cache dirs are %v, want %v", got, want)
	}
}

func TestEffectiveTrayAppearance(t *testing.T) {
	portal := ipc.Appearance{Available: true, ColorScheme: ipc.ColorSchemeDark, AccentColor: "#3584E4"}
	if got := effectiveTrayAppearance(portal, "light"); got.ColorScheme != ipc.ColorSchemeLight {
		t.Errorf("dms light scheme is %d, want %d", got.ColorScheme, ipc.ColorSchemeLight)
	}
	if got := effectiveTrayAppearance(portal, "dark"); got.ColorScheme != ipc.ColorSchemeDark {
		t.Errorf("dms dark scheme is %d, want %d", got.ColorScheme, ipc.ColorSchemeDark)
	}
	if got := effectiveTrayAppearance(portal, ""); got != portal {
		t.Errorf("empty dms mode is %+v, want portal %+v", got, portal)
	}
}
