# Changelog

All notable changes to dplayer are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Dev binaries at `core/bin/dplayer` auto-detect the repo's `quickshell/`
  dir, so `./bin/dplayer` works without `-c`/`DPLAYER_SHELL_DIR`

### Fixed

- Tray context menu items no longer carry icons — hosts whose icon theme
  lacks the `media-playback-*`/`application-exit` names drew broken
  placeholders; the menu is text-only now
- `dplayer <files>` cold start fails with the real config error instead of
  "timed out waiting for dplayer to start" when no shell dir resolves
- Package builds: vendored cpptrace (unpackaged on several distros),
  source-tarball symlink preservation, staging-dir creation, unused
  Quickshell services disabled (no polkit/pipewire/pam/xcb/DBus runtime
  deps), Mesa/EGL/GBM/Vulkan + qt6-wayland-private build deps,
  wayland-protocols from trixie-backports, Wayland render control off
  when building against Qt < 6.9

## [0.1.0] - 2026-11-30

### Added

- mpv-backed audio/video playback through a C++ `MpvItem` Quickshell plugin
- Playlist panel with shuffle (mpv `playlist-shuffle`), loop modes and seek
- Controls bar: play/pause, previous/next, scrubber, volume, speed, loop,
  shuffle, file-open and view controls
- View controls: aspect-ratio cycle (original/16:9/4:3/2.35:1/stretch),
  continuous zoom (keys, Ctrl+wheel, buttons), fit-to-video window resize
  with crop-fill fallback for tiled windows, auto-fit on file load
- Info panel with media metadata/codec stats
- File open dialog (`o`), drag & drop of files/URLs onto the window
- Bidirectional volume sync with the system mixer (`ao-volume` polling on
  `ao=pulse`)
- MPRIS (`org.mpris.MediaPlayer2.dplayer`) with D-Bus activation service
- System tray (StatusNotifierItem + dbusmenu): show/hide, play/pause,
  previous/next, quit; close-to-tray; icon shipped as real `IconPixmap`
  pixels so it works without the icon theme installed
- Desktop integration: freedesktop entry with MimeType, KDE servicemenu
  (Play with / Enqueue in), DMS-compatible styling via dux-qml-common
- IPC CLI: `dplayer open|status|ipc` for scripting and the DMS plugin
- Bundled `libdux-qt-base` Quickshell runtime in all packages — installed
  builds need no external `qs` and run the UI inside the `dplayer` binary;
  `dplayer run --qs-child` falls back to a system quickshell
- Packaging: `.deb`, `.rpm` and Arch `PKGBUILD` builds driven by
  `make package-{deb,rpm,arch}`, plus a shipped `niri.kdl` window-rule snippet
- GitHub CI: gofmt/vet/build check on push/PR; per-distro container package
  builds on tag pushes and manual runs; manual release workflow
  (bump → CHANGELOG → tag → build → GitHub release)

[Unreleased]: https://github.com/frontyard/dplayer/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/frontyard/dplayer/releases/tag/v0.1.0
