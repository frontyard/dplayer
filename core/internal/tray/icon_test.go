package tray

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/frontyard/dplayer/core/internal/ipc"
	"github.com/godbus/dbus/v5"
)

func TestFindIconThemePath(t *testing.T) {
	root := t.TempDir()
	writeSystray := func(dir string) {
		t.Helper()
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(dir, "systray.svg"), []byte("<svg/>"), 0o644); err != nil {
			t.Fatal(err)
		}
	}

	repo := filepath.Join(root, "repo")
	writeSystray(filepath.Join(repo, "assets"))
	repoExe := filepath.Join(repo, "core", "bin", "dplayer")
	if got, want := findIconThemePath(repoExe), filepath.Join(repo, "assets"); got != want {
		t.Errorf("repo icon theme path is %q, want %q", got, want)
	}

	prefix := filepath.Join(root, "prefix")
	writeSystray(filepath.Join(prefix, "share", "dplayer", "icons"))
	installedExe := filepath.Join(prefix, "bin", "dplayer")
	if got, want := findIconThemePath(installedExe), filepath.Join(prefix, "share", "dplayer", "icons"); got != want {
		t.Errorf("installed icon theme path is %q, want %q", got, want)
	}

	if got := findIconThemePath(filepath.Join(root, "missing", "bin", "dplayer")); got != "" {
		t.Errorf("missing icon theme path is %q, want empty", got)
	}
}

func TestIconPixmapSets(t *testing.T) {
	light, dark := pixmapSets()
	wantSizes := []int{16, 22, 24, 32, 48, 64}
	for name, pixmaps := range map[string][]sniPixmap{"light": light, "dark": dark} {
		t.Run(name, func(t *testing.T) {
			if len(pixmaps) != len(wantSizes) {
				t.Fatalf("got %d pixmaps, want %d", len(pixmaps), len(wantSizes))
			}
			for i, want := range wantSizes {
				pm := pixmaps[i]
				if pm.W != int32(want) || pm.H != int32(want) {
					t.Errorf("pixmap %d is %dx%d, want %dx%d", i, pm.W, pm.H, want, want)
				}
				if len(pm.Data) != want*want*4 {
					t.Fatalf("pixmap %d has %d bytes, want %d", i, len(pm.Data), want*want*4)
				}
				for px := 0; px < len(pm.Data); px += 4 {
					a, r, g, b := pm.Data[px], pm.Data[px+1], pm.Data[px+2], pm.Data[px+3]
					if a == 0 && (r != 0 || g != 0 || b != 0) {
						t.Fatalf("pixmap %d pixel %d has color under zero alpha", i, px/4)
					}
					if r != g || g != b {
						t.Fatalf("pixmap %d pixel %d is not monochrome: %d,%d,%d", i, px/4, r, g, b)
					}
					if r > a {
						t.Fatalf("pixmap %d pixel %d is not premultiplied: rgb=%d alpha=%d", i, px/4, r, a)
					}
				}
			}
		})
	}
}

func TestIconForAppearance(t *testing.T) {
	cases := []struct {
		name       string
		appearance ipc.Appearance
		wantName   string
		wantGray   byte
	}{
		{"portal unavailable", ipc.Appearance{}, "systray", 0xee},
		{"dark scheme", ipc.Appearance{Available: true, ColorScheme: ipc.ColorSchemeDark}, "systray", 0xee},
		{"light scheme", ipc.Appearance{Available: true, ColorScheme: ipc.ColorSchemeLight}, "", 0x33},
		{"no preference", ipc.Appearance{Available: true, ColorScheme: ipc.ColorSchemeNone}, "", 0x33},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			pixmaps, iconName := iconForAppearance(tc.appearance)
			if iconName != tc.wantName {
				t.Errorf("icon name is %q, want %q", iconName, tc.wantName)
			}
			if got := opaqueGray(t, pixmaps[len(pixmaps)-1]); got != tc.wantGray {
				t.Errorf("opaque icon gray is %#x, want %#x", got, tc.wantGray)
			}
		})
	}
}

func TestIconForAppearanceCopiesPixmaps(t *testing.T) {
	darkDesktop := ipc.Appearance{Available: true, ColorScheme: ipc.ColorSchemeDark}
	lightDesktop := ipc.Appearance{Available: true, ColorScheme: ipc.ColorSchemeLight}
	stored, _ := iconForAppearance(darkDesktop)
	lightDesktopCopy, _ := iconForAppearance(lightDesktop)
	if err := dbus.Store([]any{lightDesktopCopy}, &stored); err != nil {
		t.Fatal(err)
	}
	fresh, _ := iconForAppearance(darkDesktop)
	if got := opaqueGray(t, fresh[len(fresh)-1]); got != 0xee {
		t.Errorf("cached dark-desktop icon gray is %#x after storing a light-desktop copy, want %#x", got, 0xee)
	}
}

func opaqueGray(t *testing.T, pm sniPixmap) byte {
	t.Helper()
	for px := 0; px < len(pm.Data); px += 4 {
		if pm.Data[px] == 0xff {
			return pm.Data[px+1]
		}
	}
	t.Fatal("pixmap has no fully opaque pixel")
	return 0
}

func TestRenderIconGeometry(t *testing.T) {
	img := renderIcon(64, lightIconColor)
	alphaAt := func(x, y int) uint8 {
		return img.Pix[img.PixOffset(x, y)+3]
	}

	for name, tc := range map[string]struct {
		x, y  int
		alpha uint8
	}{
		"top left outside":     {0, 0, 0},
		"bottom right outside": {63, 63, 0},
		"ring opening":         {11, 20, 0},
		"inside ring":          {32, 15, 0},
		"progress ring":        {32, 7, 255},
		"scrubber knob":        {9, 43, 255},
		"play glyph":           {32, 32, 255},
	} {
		if got := alphaAt(tc.x, tc.y); got != tc.alpha {
			t.Errorf("%s alpha at (%d,%d) is %d, want %d", name, tc.x, tc.y, got, tc.alpha)
		}
	}

	for i := 0; i < len(img.Pix); i += 4 {
		if img.Pix[i+3] == 0 {
			continue
		}
		for channel := range 3 {
			if diff := int(img.Pix[i+channel]) - 0xee; diff < -1 || diff > 1 {
				t.Fatalf("pixel %d is not systray gray: %d,%d,%d", i/4, img.Pix[i], img.Pix[i+1], img.Pix[i+2])
			}
		}
	}
}
