// Package app boots the dplayer daemon half: the unix-socket IPC server the
// UI and CLI talk to, and the MPRIS session-bus service.
package app

import (
	"context"
	"time"

	"github.com/duxlabs-dev/dux-go/log"
	dankipc "github.com/frontyard/dplayer/core/internal/ipc"
	"github.com/frontyard/dplayer/core/internal/mpris"
	"github.com/frontyard/dplayer/core/internal/state"
	"github.com/frontyard/dplayer/core/internal/tray"
)

type Backend struct {
	srv    *dankipc.Server
	mpris  *mpris.Service
	tray   *tray.Service
	deps   *dankipc.Deps
	cancel context.CancelFunc
}

// Boot is the shellapp.Boot entry point.
func Boot(ctx context.Context, version string) (*Backend, error) {
	ctx, cancel := context.WithCancel(ctx)

	deps := &dankipc.Deps{
		Version: version,
		Store:   state.New(),
		// Let the UI consume the quit event before the ctx cancel kills it.
		Quit: func() {
			go func() {
				time.Sleep(300 * time.Millisecond)
				cancel()
			}()
		},
	}

	srv := dankipc.NewServer(deps)
	if err := srv.Listen(); err != nil {
		cancel()
		return nil, err
	}
	deps.Bus = srv.Bus()
	go func() { _ = srv.Serve(ctx) }()

	var svc *mpris.Service
	if m, err := mpris.New(deps); err != nil {
		log.Warnf("mpris unavailable: %v", err)
	} else {
		svc = m
	}

	var tr *tray.Service
	if t, err := tray.New(deps); err != nil {
		log.Warnf("tray unavailable: %v", err)
	} else {
		tr = t
	}

	var appearanceCallbacks []func(dankipc.Appearance)
	if tr != nil {
		appearanceCallbacks = append(appearanceCallbacks, tr.SetAppearance)
	}
	dankipc.WatchAppearance(deps, appearanceCallbacks...)

	return &Backend{srv: srv, mpris: svc, tray: tr, deps: deps, cancel: cancel}, nil
}

func (b *Backend) SocketPath() string { return b.srv.SocketPath() }

func (b *Backend) Close() {
	if b.deps.Files != nil {
		b.deps.Files.Close()
	}
	if b.tray != nil {
		b.tray.Close()
	}
	if b.mpris != nil {
		b.mpris.Close()
	}
	b.srv.Close()
	b.cancel()
}
