// Package app boots the dvideo daemon half: the unix-socket IPC server the
// UI and CLI talk to, and the MPRIS session-bus service.
package app

import (
	"context"
	"fmt"
	"time"

	"github.com/duxlabs-dev/dux-go/log"
	dankipc "github.com/frontyard/dvideo/core/internal/ipc"
	"github.com/frontyard/dvideo/core/internal/mpris"
	"github.com/frontyard/dvideo/core/internal/state"
	"github.com/frontyard/dvideo/core/internal/uistartup"
)

type Backend struct {
	srv    *dankipc.Server
	mpris  *mpris.Service
	deps   *dankipc.Deps
	cancel context.CancelFunc
	done   chan error
}

// shellReadyDeadline is how long the UI child may take to connect and
// subscribe before the daemon treats the launch as stalled. The shell
// normally subscribes within 2-4s of backend boot; a shell process that
// never gets there is alive but windowless, and without this watchdog the
// daemon would keep answering IPC with no UI forever.
const shellReadyDeadline = 12 * time.Second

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

	dankipc.WatchAppearance(deps)

	b := &Backend{srv: srv, mpris: svc, deps: deps, cancel: cancel, done: make(chan error, 1)}
	go b.watchShellReady(ctx)
	return b, nil
}

func (b *Backend) SocketPath() string { return b.srv.SocketPath() }

// Done lets the shellapp supervisor tear everything down when the backend
// fails fatally — here that means the UI never came up.
func (b *Backend) Done() <-chan error { return b.done }

// watchShellReady fails the daemon when the UI child does not finish its
// startup handshake in time; without it the daemon would keep serving IPC
// while no window can ever appear.
func (b *Backend) watchShellReady(ctx context.Context) {
	deadline := time.NewTimer(shellReadyDeadline)
	defer deadline.Stop()
	tick := time.NewTicker(250 * time.Millisecond)
	defer tick.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
			if b.deps.ShellReady() {
				return
			}
		case <-deadline.C:
			err := fmt.Errorf("ui did not become ready within %s, shutting down instead of running windowless", shellReadyDeadline)
			log.Errorf("%v", err)
			if reportErr := uistartup.WriteFailure(err.Error()); reportErr != nil {
				log.Warnf("failed to write UI startup report: %v", reportErr)
			}
			b.done <- err
			b.cancel()
			return
		}
	}
}

func (b *Backend) Close() {
	if b.deps.Files != nil {
		b.deps.Files.Close()
	}
	if b.mpris != nil {
		b.mpris.Close()
	}
	b.srv.Close()
	b.cancel()
}
