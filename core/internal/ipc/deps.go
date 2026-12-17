// Package ipc wires the unix-socket JSON protocol between the dvideo
// daemon and its Quickshell UI, CLI invocations, and any other subscriber.
package ipc

import (
	"sync"
	"sync/atomic"

	duxfiles "github.com/duxlabs-dev/dux-go/files"
	"github.com/duxlabs-dev/dux-go/ipc"
	"github.com/frontyard/dvideo/core/internal/state"
)

// TopicCmd carries command events from the daemon to the UI
// ({action: "open"|"play"|"seek"|..., ...}).
const TopicCmd = "player.cmd"

// TopicPlayer broadcasts state snapshots to interested subscribers
// (the CLI `status` stream, a DMS plugin, ...).
const TopicPlayer = "player"

// TopicPlaylist and TopicTrackList broadcast the large media lists only when
// the UI reports a change. The same names are query methods for the cached copy.
const TopicPlaylist = "player.playlist"
const TopicTrackList = "player.trackList"

// TopicUI carries window actions ({action: "show"|"hide"|"toggle"}).
const TopicUI = "ui"

// TopicSystem broadcasts desktop appearance changes
// ({available, colorScheme, accentColor}) from the xdg portal watch.
const TopicSystem = "system"

const APIVersion = 1

type Deps struct {
	Version string
	Store   *state.Store
	Bus     *ipc.EventBus

	// Files serves the files.* protocol behind the picker's file browser.
	Files *duxfiles.Service

	// Quit asks the daemon to shut down (window closed / app.quit).
	Quit func()

	mu      sync.Mutex
	pending []ipc.Event
	uiReady atomic.Bool
}

func (d *Deps) markUIReady() {
	d.uiReady.Store(true)
}

func (d *Deps) ShellReady() bool {
	return d.uiReady.Load() && d.Bus != nil && d.Bus.HasSubscriber(TopicCmd) && d.Bus.HasSubscriber(TopicUI)
}

// Publish emits an event now, or queues it for delivery once the first
// subscriber for that topic connects (UI still starting up).
func (d *Deps) Publish(topic string, data any) {
	if d.Bus.HasSubscriber(topic) {
		d.Bus.Publish(topic, data)
		return
	}
	d.mu.Lock()
	d.pending = append(d.pending, ipc.Event{Topic: topic, Data: data})
	d.mu.Unlock()
}

// FlushPending pushes queued events for topics that now have subscribers.
func (d *Deps) FlushPending() {
	d.mu.Lock()
	rest := d.pending[:0]
	for _, ev := range d.pending {
		if d.Bus.HasSubscriber(ev.Topic) {
			d.Bus.Publish(ev.Topic, ev.Data)
		} else {
			rest = append(rest, ev)
		}
	}
	d.pending = rest
	d.mu.Unlock()
}
