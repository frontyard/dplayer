// Package tray exposes the player as a StatusNotifierItem on the session
// bus so the desktop's tray (DMS panel, KDE, ayatana hosts) shows an icon
// with a basic control menu: show/hide, play-pause, prev/next, quit.
//
// Registration follows org.kde.StatusNotifierWatcher: when a watcher is
// present the item registers itself; when the watcher vanishes or appears
// the tray state is republished on the "tray" IPC topic so the UI can fall
// back to quit-on-close when no tray is hosting the icon.
package tray

import (
	"fmt"
	"os"
	"path/filepath"
	"sync"

	"github.com/duxlabs-dev/dux-go/log"
	"github.com/frontyard/dplayer/core/internal/ipc"
	"github.com/frontyard/dplayer/core/internal/state"
	"github.com/fsnotify/fsnotify"
	"github.com/godbus/dbus/v5"
	"github.com/godbus/dbus/v5/introspect"
	"github.com/godbus/dbus/v5/prop"
)

const (
	watcherName   = "org.kde.StatusNotifierWatcher"
	watcherPath   = dbus.ObjectPath("/StatusNotifierWatcher")
	watcherIf     = "org.kde.StatusNotifierWatcher"
	sniPath       = dbus.ObjectPath("/StatusNotifierItem")
	sniIf         = "org.kde.StatusNotifierItem"
	menuPath      = dbus.ObjectPath("/MenuBar")
	menuIf        = "com.canonical.dbusmenu"
	menuVersion   = 3
	menuRevisions = uint32(1)
)

// Menu item ids.
const (
	idShow = iota + 1
	idSep1
	idPlay
	idPrev
	idNext
	idSep2
	idQuit
)

type Service struct {
	conn       *dbus.Conn
	deps       *ipc.Deps
	store      *state.Store
	props      *prop.Properties
	dmsWatcher *fsnotify.Watcher
	busName    string
	active     bool
	iconMu     sync.Mutex
	appearance ipc.Appearance
	dmsMode    string
	lightIcon  bool
}

// New exports the SNI and its menu, then registers with the watcher when
// present. Returns nil (no error) when the session bus is unavailable.
func New(deps *ipc.Deps) (*Service, error) {
	conn, err := dbus.ConnectSessionBus()
	if err != nil {
		return nil, fmt.Errorf("session bus: %w", err)
	}
	s := &Service{
		conn:      conn,
		deps:      deps,
		store:     deps.Store,
		busName:   fmt.Sprintf("org.kde.StatusNotifierItem-%d-1", os.Getpid()),
		lightIcon: true,
	}
	reply, err := conn.RequestName(s.busName, dbus.NameFlagDoNotQueue)
	if err != nil || reply != dbus.RequestNameReplyPrimaryOwner {
		conn.Close()
		return nil, fmt.Errorf("request name %s: %v", s.busName, err)
	}
	if err := s.export(); err != nil {
		conn.ReleaseName(s.busName)
		conn.Close()
		return nil, err
	}
	s.startDMSModeWatch()
	s.watchWatcher()
	s.register()
	deps.Store.OnChange(s.onStateChange)
	log.Infof("tray: exported %s", s.busName)
	return s, nil
}

func (s *Service) Close() {
	if s.dmsWatcher != nil {
		_ = s.dmsWatcher.Close()
		s.dmsWatcher = nil
	}
	s.iconMu.Lock()
	conn := s.conn
	s.conn = nil
	s.iconMu.Unlock()
	if conn == nil {
		return
	}
	conn.ReleaseName(s.busName)
	conn.Close()
}

// ---- watcher lifecycle ------------------------------------------------------

func (s *Service) register() {
	obj := s.conn.Object(watcherName, watcherPath)
	call := obj.Call(watcherIf+".RegisterStatusNotifierItem", 0, s.busName)
	s.setActive(call.Err == nil)
	if call.Err != nil {
		log.Infof("tray: no notifier watcher (%v)", call.Err)
	}
}

func (s *Service) setActive(v bool) {
	if s.active == v {
		return
	}
	s.active = v
	s.deps.Publish(ipc.TopicTray, map[string]any{"active": v})
}

// watchWatcher re-registers when a notifier watcher (re)appears and marks
// the tray inactive when it goes away.
func (s *Service) watchWatcher() {
	_ = s.conn.BusObject().Call("org.freedesktop.DBus.AddMatch", 0,
		"type='signal',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0='"+watcherName+"'").Err
	ch := make(chan *dbus.Signal, 8)
	s.conn.Signal(ch)
	go func() {
		for sig := range ch {
			if sig.Name != "org.freedesktop.DBus.NameOwnerChanged" || len(sig.Body) < 3 {
				continue
			}
			newOwner, _ := sig.Body[2].(string)
			if newOwner != "" {
				s.register()
			} else {
				s.setActive(false)
			}
		}
	}()
}

func trayIconThemePath() string {
	exe, err := os.Executable()
	if err != nil {
		return ""
	}
	return findIconThemePath(exe)
}

func findIconThemePath(exe string) string {
	exeDir := filepath.Dir(exe)
	candidates := []string{
		filepath.Join(exeDir, "..", "..", "assets"),
		filepath.Join(exeDir, "..", "share", "dplayer", "icons"),
	}
	for _, dir := range candidates {
		if !isRegularFile(filepath.Join(dir, "systray.svg")) {
			continue
		}
		abs, err := filepath.Abs(dir)
		if err != nil {
			return ""
		}
		return abs
	}
	return ""
}

func isRegularFile(path string) bool {
	st, err := os.Stat(path)
	return err == nil && !st.IsDir()
}

// ---- org.kde.StatusNotifierItem ----------------------------------------------

func (s *Service) export() error {
	pixmaps, iconName := iconForAppearance(ipc.Appearance{})
	properties, err := prop.Export(s.conn, sniPath, map[string]map[string]*prop.Prop{
		sniIf: {
			"Category":      {Value: "ApplicationStatus", Writable: false, Emit: prop.EmitFalse},
			"Id":            {Value: "dplayer", Writable: false, Emit: prop.EmitFalse},
			"Title":         {Value: "Dux Player", Writable: false, Emit: prop.EmitFalse},
			"Status":        {Value: "Active", Writable: false, Emit: prop.EmitFalse},
			"IconThemePath": {Value: trayIconThemePath(), Writable: false, Emit: prop.EmitFalse},
			"IconName":      {Value: iconName, Writable: false, Emit: prop.EmitFalse},
			"IconPixmap":    {Value: pixmaps, Writable: false, Emit: prop.EmitFalse},
			"Menu":          {Value: menuPath, Writable: false, Emit: prop.EmitFalse},
			"ItemIsMenu":    {Value: false, Writable: false, Emit: prop.EmitFalse},
			"WindowId":      {Value: uint32(0), Writable: false, Emit: prop.EmitFalse},
		},
		menuIf: {
			"Version":       {Value: uint32(menuVersion), Writable: false, Emit: prop.EmitFalse},
			"TextDirection": {Value: "ltr", Writable: false, Emit: prop.EmitFalse},
			"Status":        {Value: "normal", Writable: false, Emit: prop.EmitFalse},
			"IconThemePath": {Value: []string{}, Writable: false, Emit: prop.EmitFalse},
		},
	})
	if err != nil {
		return err
	}
	s.props = properties
	if err := s.conn.Export(s, sniPath, sniIf); err != nil {
		return err
	}
	if err := s.conn.Export(s, menuPath, menuIf); err != nil {
		return err
	}
	s.conn.Export(introspect.Introspectable(introspectXML), sniPath,
		"org.freedesktop.DBus.Introspectable")
	s.conn.Export(introspect.Introspectable(menuIntrospectXML), menuPath,
		"org.freedesktop.DBus.Introspectable")
	return nil
}

func (s *Service) SetAppearance(appearance ipc.Appearance) {
	s.iconMu.Lock()
	s.appearance = appearance
	s.iconMu.Unlock()
	s.updateIcon()
}

func (s *Service) setDMSMode(mode string) {
	s.iconMu.Lock()
	if s.dmsMode == mode {
		s.iconMu.Unlock()
		return
	}
	s.dmsMode = mode
	s.iconMu.Unlock()
	s.updateIcon()
}

func effectiveTrayAppearance(portal ipc.Appearance, mode string) ipc.Appearance {
	switch mode {
	case "light":
		portal.Available = true
		portal.ColorScheme = ipc.ColorSchemeLight
	case "dark":
		portal.Available = true
		portal.ColorScheme = ipc.ColorSchemeDark
	}
	return portal
}

func (s *Service) updateIcon() {
	s.iconMu.Lock()
	defer s.iconMu.Unlock()
	appearance := effectiveTrayAppearance(s.appearance, s.dmsMode)
	useLight := useLightIcon(appearance)
	if s.lightIcon == useLight {
		return
	}
	s.lightIcon = useLight
	if s.props == nil || s.conn == nil {
		return
	}
	pixmaps, iconName := iconForAppearance(appearance)
	s.props.SetMust(sniIf, "IconPixmap", pixmaps)
	s.props.SetMust(sniIf, "IconName", iconName)
	_ = s.conn.Emit(sniPath, sniIf+".NewIcon")
}

// Activate is a left click on the icon: toggle the window.
func (s *Service) Activate(_, _ int32) *dbus.Error {
	s.deps.Publish(ipc.TopicUI, map[string]any{"action": "toggle"})
	return nil
}

func (s *Service) SecondaryActivate(_, _ int32) *dbus.Error { return s.Activate(0, 0) }
func (s *Service) ContextMenu(_, _ int32) *dbus.Error       { return nil }
func (s *Service) Scroll(_, _ string) *dbus.Error           { return nil }

// ---- com.canonical.dbusmenu ---------------------------------------------------

type layoutItem struct {
	ID         int32
	Properties map[string]dbus.Variant
	Children   []dbus.Variant
}

type itemProps struct {
	ID         int32
	Properties map[string]dbus.Variant
}

func (s *Service) items() []itemProps {
	snap, _ := s.store.Get()
	playing := snap.Loaded() && !snap.Paused
	canNav := snap.PlaylistCount > 1
	return []itemProps{
		{idShow, props(map[string]any{"label": "Show Player"})},
		{idSep1, props(map[string]any{"type": "separator"})},
		{idPlay, props(map[string]any{
			"label":   map[bool]string{true: "Pause", false: "Play"}[playing],
			"enabled": snap.Loaded(),
		})},
		{idPrev, props(map[string]any{
			"label":   "Previous",
			"enabled": canNav,
		})},
		{idNext, props(map[string]any{
			"label":   "Next",
			"enabled": canNav,
		})},
		{idSep2, props(map[string]any{"type": "separator"})},
		{idQuit, props(map[string]any{"label": "Quit"})},
	}
}

// props fills in the defaults every item shares: standard type, enabled and
// visible unless overridden.
func props(m map[string]any) map[string]dbus.Variant {
	out := map[string]dbus.Variant{
		"type":    dbus.MakeVariant("standard"),
		"enabled": dbus.MakeVariant(true),
		"visible": dbus.MakeVariant(true),
	}
	for k, v := range m {
		out[k] = dbus.MakeVariant(v)
	}
	return out
}

func (s *Service) GetLayout(parentID int32, _ int32, _ []string) (uint32, layoutItem, *dbus.Error) {
	items := s.items()
	if parentID != 0 {
		for _, it := range items {
			if it.ID == parentID {
				return menuRevisions, layoutItem{ID: it.ID, Properties: it.Properties}, nil
			}
		}
		return menuRevisions, layoutItem{}, dbus.MakeFailedError(fmt.Errorf("no menu item %d", parentID))
	}
	children := make([]dbus.Variant, 0, len(items))
	for _, it := range items {
		children = append(children, dbus.MakeVariant(layoutItem{ID: it.ID, Properties: it.Properties}))
	}
	root := layoutItem{
		ID:         0,
		Properties: props(map[string]any{"children-display": "submenu"}),
		Children:   children,
	}
	return menuRevisions, root, nil
}

func (s *Service) GetGroupProperties(ids []int32, _ []string) ([]itemProps, *dbus.Error) {
	items := s.items()
	if len(ids) == 0 {
		return items, nil
	}
	var out []itemProps
	for _, want := range ids {
		for _, it := range items {
			if it.ID == want {
				out = append(out, it)
			}
		}
	}
	return out, nil
}

func (s *Service) GetProperty(id int32, name string) (dbus.Variant, *dbus.Error) {
	for _, it := range s.items() {
		if it.ID == id {
			if v, ok := it.Properties[name]; ok {
				return v, nil
			}
			return dbus.Variant{}, dbus.MakeFailedError(fmt.Errorf("no property %s on item %d", name, id))
		}
	}
	return dbus.Variant{}, dbus.MakeFailedError(fmt.Errorf("no menu item %d", id))
}

func (s *Service) Event(id int32, eventID string, _ dbus.Variant, _ uint32) *dbus.Error {
	if eventID != "clicked" {
		return nil
	}
	switch id {
	case idShow:
		s.deps.Publish(ipc.TopicUI, map[string]any{"action": "toggle"})
	case idPlay:
		s.deps.Publish(ipc.TopicCmd, map[string]any{"action": "toggle"})
	case idPrev:
		s.deps.Publish(ipc.TopicCmd, map[string]any{"action": "prev"})
	case idNext:
		s.deps.Publish(ipc.TopicCmd, map[string]any{"action": "next"})
	case idQuit:
		s.deps.Publish(ipc.TopicCmd, map[string]any{"action": "quit"})
		if s.deps.Quit != nil {
			go s.deps.Quit()
		}
	}
	return nil
}

func (s *Service) EventGroup(events []struct {
	ID      int32
	EventID string
	Data    dbus.Variant
	Time    uint32
}) *dbus.Error {
	for _, e := range events {
		_ = s.Event(e.ID, e.EventID, e.Data, e.Time)
	}
	return nil
}

// AboutToShow reports whether the layout changed since the host last fetched
// it. Labels depend on live state, so we always ask for a refresh.
func (s *Service) AboutToShow(int32) (bool, *dbus.Error) { return true, nil }

func (s *Service) AboutToShowGroup(ids []int32) ([]int32, []int32, *dbus.Error) {
	return ids, []int32{}, nil
}

// Menu labels track playback state; ask hosts to refetch when it changes.
func (s *Service) onStateChange(old, cur state.Snapshot) {
	if old.Paused == cur.Paused && old.PlaylistCount == cur.PlaylistCount &&
		old.Loaded() == cur.Loaded() {
		return
	}
	s.conn.Emit(menuPath, menuIf+".LayoutUpdated", menuRevisions, int32(0))
}

const introspectXML = `<node>
  <interface name="org.kde.StatusNotifierItem">
    <method name="Activate"><arg name="x" type="i" direction="in"/><arg name="y" type="i" direction="in"/></method>
    <method name="SecondaryActivate"><arg name="x" type="i" direction="in"/><arg name="y" type="i" direction="in"/></method>
    <method name="ContextMenu"><arg name="x" type="i" direction="in"/><arg name="y" type="i" direction="in"/></method>
    <method name="Scroll"><arg name="delta" type="i" direction="in"/><arg name="orientation" type="s" direction="in"/></method>
    <signal name="NewIcon"/>
    <property name="Category" type="s" access="read"/>
    <property name="Id" type="s" access="read"/>
    <property name="Title" type="s" access="read"/>
    <property name="Status" type="s" access="read"/>
    <property name="IconThemePath" type="s" access="read"/>
    <property name="IconName" type="s" access="read"/>
    <property name="IconPixmap" type="a(iiay)" access="read"/>
    <property name="Menu" type="o" access="read"/>
    <property name="ItemIsMenu" type="b" access="read"/>
    <property name="WindowId" type="u" access="read"/>
  </interface>
</node>`

const menuIntrospectXML = `<node>
  <interface name="com.canonical.dbusmenu">
    <method name="GetLayout"><arg name="parentId" type="i" direction="in"/><arg name="recursionDepth" type="i" direction="in"/><arg name="propertyNames" type="as" direction="in"/><arg name="revision" type="u" direction="out"/><arg name="layout" type="(ia{sv}av)" direction="out"/></method>
    <method name="GetGroupProperties"><arg name="ids" type="ai" direction="in"/><arg name="propertyNames" type="as" direction="in"/><arg name="properties" type="a(ia{sv})" direction="out"/></method>
    <method name="GetProperty"><arg name="id" type="i" direction="in"/><arg name="name" type="s" direction="in"/><arg name="value" type="v" direction="out"/></method>
    <method name="Event"><arg name="id" type="i" direction="in"/><arg name="eventId" type="s" direction="in"/><arg name="data" type="v" direction="in"/><arg name="timestamp" type="u" direction="in"/></method>
    <method name="EventGroup"><arg name="events" type="a(isvu)" direction="in"/></method>
    <method name="AboutToShow"><arg name="id" type="i" direction="in"/><arg name="needUpdate" type="b" direction="out"/></method>
    <method name="AboutToShowGroup"><arg name="ids" type="ai" direction="in"/><arg name="updatesNeeded" type="ai" direction="out"/><arg name="idErrors" type="ai" direction="out"/></method>
    <signal name="ItemsPropertiesUpdated"><arg name="updatedProps" type="a(ia{sv})"/><arg name="removedProps" type="a(ias)"/></signal>
    <signal name="LayoutUpdated"><arg name="revision" type="u"/><arg name="parent" type="i"/></signal>
    <signal name="ItemActivationRequested"><arg name="id" type="i"/><arg name="timestamp" type="u"/></signal>
    <property name="Version" type="u" access="read"/>
    <property name="TextDirection" type="s" access="read"/>
    <property name="Status" type="s" access="read"/>
    <property name="IconThemePath" type="as" access="read"/>
  </interface>
</node>`
