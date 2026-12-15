# Dux Video

<p align="center">
  <img src="assets/icon.svg" width="128" alt="Dux Video icon">
</p>

A lightweight, fast video player built on **libmpv** with a **Quickshell/QML**
interface. It follows the Dux Modular Shell design language — including live
DMS/matugen theming — and exposes a standard **MPRIS** interface, so it works
with Dux Modular Shell as well as any Linux desktop.

## Screenshots

<table>
  <tr>
    <td width="50%"><img src="assets/screenshots/Screenshot%20from%202026-12-12%2022-20-59.png" alt="Dux Video playback controls with a green DMS theme"></td>
    <td width="50%"><img src="assets/screenshots/Screenshot%20from%202026-12-12%2022-21-42.png" alt="Dux Video playback controls with a blue DMS theme"></td>
  </tr>
  <tr>
    <td align="center">Playback controls with live DMS/matugen theming</td>
    <td align="center">Automatic color-scheme adaptation</td>
  </tr>
  <tr>
    <td width="50%"><img src="assets/screenshots/Screenshot%20from%202026-12-12%2022-22-45.png" alt="Dux Video media information panel"></td>
    <td width="50%"><img src="assets/screenshots/Screenshot%20from%202026-12-12%2022-23-15.png" alt="Dux Video playlist panel"></td>
  </tr>
  <tr>
    <td align="center">Media information and hardware-decoding details</td>
    <td align="center">Playlist management</td>
  </tr>
</table>

## Architecture

```
        ┌──────────────┐   unix socket   ┌────────────────────────┐
        │  qs (QML UI) │◄── JSON lines ─►│  dvideo daemon (Go)    │
        │  MpvItem     │  req/rep + pub/ │  IPC + MPRIS + state   │
        │  (libmpv GL) │  sub topics     │                        │
        └──────────────┘                 └────────────────────────┘
               ▲                                  ▲
               │ QML2_IMPORT_PATH                 │ org.mpris.MediaPlayer2.dvideo
     qml-plugin/libdvideo.so         playerctl / DMS media widget / desktop
```

- **`qml-plugin/`** — C++ Qt plugin exposing `MpvItem`, a
  `QQuickFramebufferObject` driven by the mpv render API. Hardware decoding is
  enabled via `hwdec=auto` (mpv picks a zero-copy interop mode like
  vaapi/dmabuf-wayland, falling back to copy/software where unavailable);
  override with `DVIDEO_HWDEC` (`auto`, `vaapi`, `no`, ...). Loaded into `qs` through
  `QML2_IMPORT_PATH`.
- **`core/`** — Go daemon (`dvideo`). Supervises the `qs` UI process, serves
  a JSON-lines IPC socket in `$XDG_RUNTIME_DIR`, owns the MPRIS name, and
  relays commands (`player.cmd` events to the UI) and state
  (`player.report`/`player` topic back). The UI runs on the bundled
  `libdux-qt-base` Quickshell runtime when present (packaged builds), or on
  a system `qs` from PATH as fallback (`--qs-child` forces the fallback).
- **`quickshell/`** — the QML UI. Uses `dux-qml-common` (DCommon widgets,
  `DCommon -> ../dux-qml-common/DCommon` symlink) plus a trimmed copy of the
  dux-files `Common/` theme layer, which auto-loads
  `~/.cache/dms/dms-colors.json` when DMS is present.
## Building

Requirements: Go ≥ 1.27 (older toolchains auto-download it), Qt6 base +
declarative dev packages, libmpv dev headers, `moc`.

```sh
# Fedora
sudo dnf install golang make gcc-c++ pkgconf-pkg-config \
  qt6-qtbase-devel qt6-qtdeclarative-devel mpv-devel
# Debian/Ubuntu
sudo apt install golang-go make g++ pkg-config \
  qt6-base-dev qt6-base-dev-tools qt6-declarative-dev libmpv-dev
# Arch
sudo pacman -S --needed go base-devel qt6-base qt6-declarative mpv
```

The shared QML widgets live in the `dux-qml-common` submodule. Clone with
`git clone --recursive`; `make` fetches it on first build otherwise.

Then build and install:

```sh
make
sudo make install                 # PREFIX=/usr/local by default
make install PREFIX=$HOME/.local  # or per-user, no sudo
```

`make` builds the player with the QML tree embedded plus the qml plugin;
`make install` only copies, so nothing gets compiled as root. `make dev` is
the fast build without the embedded UI, for running against the repo with
`-c quickshell`.

`make` first runs `shell-embed`: `cp -aL` copies `quickshell/` into
`core/internal/shellembed/dist`, dereferencing the `DCommon` symlink since
`go:embed` rejects symlinks.

### Distro packages

```sh
make package-deb     # .deb  (needs dpkg-dev, on Debian/Ubuntu)
make package-rpm     # .rpm  (needs rpm-build, on Fedora)
make package-arch    # .pkg.tar.zst (needs makepkg, on Arch)
```

#### Containerized package builds

These Docker commands need no development packages on the host. They mount
the checkout, install dependencies inside a container matching the target
distro, and fix ownership of generated files. Network access is required
for distro packages, the Go toolchain and the `dux-qt-base` source.

Debian `.deb`:

```sh
docker run --rm \
  -v "$PWD:/src" \
  -w /src \
  -e HOST_UID="$(id -u)" \
  -e HOST_GID="$(id -g)" \
  debian:trixie \
  sh -c '
    set -e
    export DEBIAN_FRONTEND=noninteractive
    printf "Types: deb\nURIs: http://deb.debian.org/debian\nSuites: trixie-backports\nComponents: main\n" \
      > /etc/apt/sources.list.d/trixie-backports.sources
    apt-get update
    apt-get install -y --no-install-recommends \
      git ca-certificates golang-go make g++ pkg-config dpkg-dev \
      qt6-base-dev qt6-base-dev-tools qt6-declarative-dev libmpv-dev \
      cmake ninja-build libcli11-dev spirv-tools libdrm-dev \
      libxkbcommon-dev libwayland-dev wayland-protocols/trixie-backports \
      qt6-base-private-dev qt6-declarative-private-dev \
      qt6-wayland-dev qt6-wayland-private-dev qt6-shadertools-dev \
      libgbm-dev libegl-dev libvulkan-dev libunwind-dev
    git config --system --add safe.directory /src
    GOTOOLCHAIN=auto make package-deb
    chown -R "$HOST_UID:$HOST_GID" \
      /src/build /src/core/bin /src/core/internal/shellembed/dist \
      /src/qml-plugin/build
  '
```

Fedora `.rpm` — must be built on Fedora (or a Fedora container): the spec
uses Fedora `BuildRequires` package names and the bundled runtime links
private Qt APIs:

```sh
docker run --rm \
  -v "$PWD:/src" \
  -w /src \
  -e HOST_UID="$(id -u)" \
  -e HOST_GID="$(id -g)" \
  fedora:latest \
  sh -c '
    set -e
    dnf install -y golang make gcc-c++ pkgconf-pkg-config \
      qt6-qtbase-devel qt6-qtdeclarative-devel mpv-devel rpm-build \
      ca-certificates cmake ninja-build cli11-devel spirv-tools \
      libdrm-devel libxkbcommon-devel wayland-devel \
      wayland-protocols-devel qt6-qtbase-private-devel \
      qt6-qtdeclarative-private-devel qt6-qtwayland-devel \
      qt6-qtshadertools-devel mesa-libgbm-devel mesa-libEGL-devel \
      vulkan-headers libunwind-devel git tar gzip findutils
    git config --system --add safe.directory /src
    GOTOOLCHAIN=auto make package-rpm
    chown -R "$HOST_UID:$HOST_GID" /src/build
  '
```

Replace `fedora:latest` with a versioned image such as `fedora:42` when
targeting a specific Fedora release.

Arch `.pkg.tar.zst`:

```sh
docker run --rm \
  -v "$PWD:/src" \
  -w /src \
  -e HOST_UID="$(id -u)" \
  -e HOST_GID="$(id -g)" \
  archlinux:latest \
  sh -c '
    set -e
    pacman -Syu --noconfirm --needed \
      git sudo go base-devel qt6-base qt6-declarative mpv ca-certificates \
      cmake ninja cli11 spirv-tools qt6-wayland qt6-shadertools \
      libdrm libxkbcommon wayland-protocols mesa vulkan-headers libunwind
    useradd -m builder
    echo "builder ALL=(ALL) NOPASSWD: ALL" >> /etc/sudoers
    git config --system --add safe.directory /src
    GOTOOLCHAIN=auto make package-arch
    chown -R "$HOST_UID:$HOST_GID" /src/build
  '
```

Artifacts land in `build/`. Each builds `dvideo`, the QML plugin and a
bundled copy of `libdux-qt-base.so.0` (the Quickshell runtime compiled as a
shared library, from `packaging/build-qtbase.sh`, pinned via
`QTBASE_VERSION`), and installs to `/usr`. Fedora additionally uses
`%{_libdir}` for the plugin (`/usr/lib64/dvideo/qml`); the runtime always
lands in `/usr/lib/dvideo/` because the daemon's locator probes
`<exe>/../lib/<exe>` literally.

Since the runtime is bundled, **installed packages need no quickshell
binary** — Qt6/mpv are the only distro deps. Building the runtime pulls
private Qt headers and must match the target's Qt release, which is why
each package build compiles it inside its own distro container. Dev builds
straight from the repo still use `qs` from PATH (or `DVIDEO_QS_CHILD=1`
on packaged installs).

CI (`.github/workflows/ci.yml`) runs gofmt/vet/build on every push/PR and
builds all three packages in matching containers on `v*` tag pushes and
manual `workflow_dispatch` runs, attaching them to a GitHub release on tags.
`.github/workflows/release.yml` drives the release: version bump →
CHANGELOG fold → tag → dispatch ci.yml on the tag.

## Running

```sh
dvideo video.mp4            # open in the running instance (cold-starts it)
dvideo run                  # foreground daemon + UI
dvideo run -d               # daemonized
dvideo -c quickshell run    # dev: QML straight from the repo (hot-reloadable)
dvideo status               # last reported state (incl. hwdecCurrent)
dvideo status -w            # stream state changes
dvideo ipc player.seek offset=-30
dvideo open --append a.mp3 b.mp3
```

Player keys (mpv-style): `space`/`k` play-pause, `←→` ±5 s (`shift` ±1 s),
`↑↓` ±60 s, `wheel`/`m` volume/mute, `f` fullscreen, `l` loop, `b` playlist,
`a` aspect cycle (original/16:9/4:3/2.35:1/stretch), `+`/`-`/`0` zoom/reset,
`ctrl`+`wheel` zoom, `,`/`.` frame step, `[`/`]` speed, `o` open file dialog,
`q` quit, `esc` leave fullscreen / close panels / hide window. The fit button resizes the
window to the video aspect (floating) or crop-fills (tiled). Drag-and-drop of
files/URLs onto the window replaces the playlist with the dropped items.

### niri

On niri the window opens tiled by default — tiled windows are compositor-sized
so client resizes are ignored and "fit to video" falls back to crop-fill.
`assets/niri.kdl` ships a ready rule (`open-floating` for `dev.duxlabs.video`);
`make install` drops it at `$(PREFIX)/share/dvideo/niri.kdl`. Include it from
`config.kdl`, copy it into `windows.kdl`, or add the same rule through
DMS Settings → Window Rules — niri live-reloads config, no restart needed.

## IPC

Socket: `$XDG_RUNTIME_DIR/dvideo-<pid>.sock` — JSON lines
`{"id","method","params"}` → `{"id","result"|"error"}`; events arrive as
`{"event": topic, "data": ...}` after `{"method":"subscribe"}`.

Player control methods are asynchronous: the daemon publishes them on
`player.cmd` and the UI executes them against mpv, so a successful reply means
accepted/queued rather than executed.

| method | params | effect |
|---|---|---|
| `player.open` | `urls`/`path`, `append` | open media, replacing or appending to the playlist |
| `player.play/pause/toggle/stop/next/previous/quit` | — | transport and playlist navigation |
| `player.seek` / `player.seekTo` / `player.setPosition` | `offset` / `position` seconds | relative/absolute seek |
| `player.seekPercent` | `percent` | percent seek |
| `player.volume` `player.mute` `player.speed` `player.loop` `player.shuffle` | `value` / `mode` | audio, rate, loop and shuffle control |
| `player.frameStep/frameBackStep` | — | frame stepping |
| `player.playlistPlayIndex` `player.playlistRemove` `player.playlistMove` | `index` / `from`,`to` | playlist entry control |
| `player.playlistClear` | — | clear playlist |
| `player.cycleAudio` `player.cycleSubtitle` `player.cycleSubVisibility` | — | cycle tracks/subtitle visibility |
| `player.setAudioId` `player.setSubtitleId` | `id` | select tracks |
| `player.screenshot` | — | mpv screenshot |
| `player.command` | `args:[...]` raw mpv cmd | escape hatch for other mpv commands |
| `player.report` | snapshot | UI state report (broadcast on `player`) |
| `player.status` | — | last reported playback, track-id and window state |
| `player.playlist` / `player.trackList` | — | cached playlist / track list (also broadcast on same-named topics when they change) |
| `ui.show` `ui.hide` `ui.toggle` | — | window visibility |
| `system.colorScheme.get` | — | portal color-scheme |
| `app.quit`, `version`, `describe`, `ping` | — | lifecycle/meta |
| `files.*` | file-browser params | list/watch/stat/thumbnails plus mkdir/rename/trash for the picker |

MPRIS: `org.mpris.MediaPlayer2.dvideo` (PlaybackStatus, LoopStatus, Rate,
Shuffle, Volume, Position, Metadata, Seeked, OpenUri, Raise/Quit).

## DMS integration

The UI theme follows `~/.cache/dms/dms-colors.json` automatically when DMS is
running, and the MPRIS interface means DMS's built-in media widget controls
the player out of the box — no extra plugin needed.

## Layout

```
core/           Go daemon (cmd/dvideo, internal/{app,ipc,mpris,state,shellembed,tray})
qml-plugin/     C++ MpvItem plugin → build/qml/DuxVideo/libdvideo.so
quickshell/     QML UI (shell.qml, Common/ theme, Modules/, Services/, DCommon→)
assets/         .desktop, icons, AppStream metainfo, D-Bus activation service,
                niri rule, KDE servicemenu, screenshots
```

## License

Dux Video is licensed under the MIT License; see [LICENSE](LICENSE).
Third-party components are inventoried in
[THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md), with canonical license
texts under [licenses/](licenses/).

Bundled and embedded components keep their own licenses. Notably,
`dux-qml-common` is MIT-licensed, packaged builds bundle the LGPLv3-licensed
`dux-qt-base` runtime, and that runtime's vendored crash-reporting code also
statically includes LGPLv2.1-licensed libdwarf. The embedded QML assets
include Apache-2.0, OFL-1.1 and BSD-3-Clause material. System-provided Qt and
libmpv remain covered by their respective licenses; libmpv is GPLv2+ in
default GPL builds and LGPLv2.1+ in LGPL builds. The Go binary statically
includes modules under MIT, Apache-2.0, BSD-2-Clause and BSD-3-Clause
licenses.
