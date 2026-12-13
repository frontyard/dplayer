package ipc

import (
	"context"
	"fmt"
	"sync"
	"time"

	"github.com/duxlabs-dev/dux-go/log"
	"github.com/godbus/dbus/v5"
)

// appearance.go reads and watches the xdg-desktop-portal Settings service
// (org.freedesktop.appearance): color-scheme everywhere, accent-color on
// GNOME 47+/KDE Plasma 6. The Qt platform theme can't be trusted for either
// — gtk3 widgets don't honor color-scheme and nothing surfaces the accent —
// so the portal is queried directly, same authority GNOME/KDE apps use.

var (
	portalOnce sync.Once
	portalConn *dbus.Conn
	portalErr  error
)

const (
	ColorSchemeNone  uint32 = 0
	ColorSchemeDark  uint32 = 1
	ColorSchemeLight uint32 = 2
)

type Appearance struct {
	Available   bool   `json:"available"`
	ColorScheme uint32 `json:"colorScheme"`
	AccentColor string `json:"accentColor"`
}

func portalBus() (*dbus.Conn, error) {
	portalOnce.Do(func() {
		portalConn, portalErr = dbus.ConnectSessionBus()
	})
	return portalConn, portalErr
}

// readAppearance queries color-scheme (0 none, 1 dark, 2 light) and
// accent-color (hex or empty when the desktop exposes no preference).
func readAppearance() Appearance {
	out := Appearance{}
	conn, err := portalBus()
	if err != nil {
		return out
	}
	obj := conn.Object("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop")
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()

	var scheme uint32
	if err := obj.CallWithContext(ctx, "org.freedesktop.portal.Settings.ReadOne", 0,
		"org.freedesktop.appearance", "color-scheme").Store(&scheme); err == nil {
		out.Available = true
		out.ColorScheme = scheme
	}
	var v dbus.Variant
	if err := obj.CallWithContext(ctx, "org.freedesktop.portal.Settings.ReadOne", 0,
		"org.freedesktop.appearance", "accent-color").Store(&v); err == nil {
		if hex := accentHex(v.Value()); hex != "" {
			out.AccentColor = hex
		}
	}
	return out
}

// accentHex renders the portal accent variant as #RRGGBB. The value is an
// (r,g,b) struct of doubles in [0,1]; anything else means no preference.
func accentHex(value any) string {
	rgb, ok := value.([]any)
	if !ok || len(rgb) != 3 {
		return ""
	}
	ch := func(i int) (int, bool) {
		f, ok := rgb[i].(float64)
		if !ok || f < 0 || f > 1 {
			return 0, false
		}
		return int(f*255 + 0.5), true
	}
	r, ok1 := ch(0)
	g, ok2 := ch(1)
	b, ok3 := ch(2)
	if !ok1 || !ok2 || !ok3 {
		return ""
	}
	return fmt.Sprintf("#%02X%02X%02X", r, g, b)
}

// WatchAppearance re-reads the portal appearance when the desktop toggles
// dark mode or the accent and publishes the result on TopicSystem.
func WatchAppearance(deps *Deps, callbacks ...func(Appearance)) {
	conn, err := portalBus()
	if err != nil {
		return
	}
	if err := conn.AddMatchSignal(
		dbus.WithMatchObjectPath("/org/freedesktop/portal/desktop"),
		dbus.WithMatchInterface("org.freedesktop.portal.Settings"),
		dbus.WithMatchMember("SettingChanged"),
	); err != nil {
		log.Warnf("portal appearance watch: %v", err)
		return
	}
	ch := make(chan *dbus.Signal, 8)
	conn.Signal(ch)
	notify := func(appearance Appearance, publish bool) {
		if publish {
			deps.Publish(TopicSystem, appearance)
		}
		for _, callback := range callbacks {
			if callback != nil {
				callback(appearance)
			}
		}
	}
	go func() {
		notify(readAppearance(), false)
		fire := make(chan struct{}, 1)
		var debounce *time.Timer
		for {
			select {
			case s, ok := <-ch:
				if !ok {
					return
				}
				// SettingChanged(namespace string, key string, value variant)
				if len(s.Body) != 3 || s.Body[0] != "org.freedesktop.appearance" {
					continue
				}
				if k := s.Body[1]; k != "color-scheme" && k != "accent-color" {
					continue
				}
				if debounce != nil {
					debounce.Stop()
				}
				debounce = time.AfterFunc(300*time.Millisecond, func() {
					select {
					case fire <- struct{}{}:
					default:
					}
				})
			case <-fire:
				debounce = nil
				notify(readAppearance(), true)
			}
		}
	}()
}
