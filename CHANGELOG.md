# Changelog

All notable changes to Dux Video are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Arabic interface translation with right-to-left layout mirroring across
  the player chrome; the seek timeline and media transport order stay
  left-to-right following media-player convention

### Changed

- The aspect-ratio playback-menu action now opens a submenu with every mode
  for direct selection instead of cycling one mode per click
- The Shuffle playback-menu row now appears only when the playlist contains
  more than one entry
- The fit-window header button now appears only when window resizing is
  enabled instead of staying visible with a disabled-state hint
- Playlist previous/next buttons now appear only when the playlist contains
  more than one entry; the control bar no longer reserves their space in its
  responsive width tiers for a single-entry or empty playlist
- The audio track and subtitle buttons are now hidden instead of disabled
  when they have no use: the audio button only appears with more than one
  audio track, the subtitle button only when subtitles exist. Their
  overflow-menu rows follow the same rule, and the control bar no longer
  reserves their space in its responsive width tiers
- The audio track button moved from the left end of the control bar to the
  right end, sitting directly left of the subtitle button; the pair now
  hides together at the tight width tier and sits side by side in the
  overflow menu

### Fixed

- Stretch aspect-ratio mode now actually stretches the video to the window:
  mpv's legacy `-1` aspect value only prefers the container aspect, so the
  player now uses mpv's real no-keepaspect scaling mode instead
- Playlist previous/next navigation now skips entries mpv reports as having
  no playable audio or video data; stepping backward onto such an entry no
  longer immediately ejects playback forward again
- The seek bar no longer sits away from zero when the player opens without
  a video: it now syncs once at startup instead of waiting for the first
  position/duration change, which never arrives in the idle player
- Cold starts no longer intermittently deadlock inside mpv initialization:
  libmpv can invoke its wakeup callback synchronously while holding its lock,
  so event draining is now always queued instead of reentering mpv from the
  callback

## [0.8.0] - 2026-12-18

### Changed

- App volume is now mpv's internal softvol (`volume`) instead of the
  pipewire stream volume (`ao-volume`): the player no longer writes the
  system mixer's per-app stream volume, and mixer-side changes no longer
  move the in-app slider. `rememberVolume` now restores only the app's own
  gain
- The bundled Quickshell runtime is now `libdux-qt-runtime.so.0`, built from
  `dux-qt-runtime` v0.4.85 (the renamed `dux-qt-base` project). The upgrade
  picks up render-control fixes for stray-item startup crashes, hidden-window
  buffer trimming, damage clipping and first-frame presentation, plus
  xdg-activation in `execDetached`, icon lookup fixes and a Qt 6.8 environment
  fix. The dux-go pin moves to the DMS 2.2 revision, which also hardens
  embedded-UI extraction (directories owned by another user are refused and
  extraction is lock-serialized) and speeds up file listing on network
  mounts for the file picker

### Removed

- The upstream-quickshell fallback: the fork runtime is now required.
  `dvideo run --qs-child` and `DVIDEO_QS_CHILD` no longer exist — packaged
  builds ship the runtime and dev builds stage it with `make shell-runtime`

### Fixed

- The 0.7.3 window-resizing labels (Settings → Window description and the
  disabled fit-button tooltip) now ship translations for all supported
  languages instead of falling back to English

## [0.7.3] - 2026-12-18

### Changed

- Window resizing to video is now opt-in and disabled unless explicitly
  enabled in Settings → Window. The setting controls automatic fitting and the
  header fit button, and explains that it cannot resize tiled windows
  controlled by the window manager

## [0.7.2] - 2026-12-17

### Fixed

- Updated the player UI for the current dux-qml-common menu API, restoring
  startup after the shared library bump; the file picker sidebar width is
  now persisted through the shared cache backend
- Auto-fit window sizing now responds reliably when replacing or advancing
  between videos with different resolutions or display aspect ratios. Stale
  dimensions are cleared during file transitions, and sizing waits for the
  complete video parameters instead of missing same-size square-pixel
  transitions or ignoring resolution-only changes

## [0.7.1] - 2026-12-17

### Fixed

- Debian package dependencies: the Qt wayland platform plugin and the QML
  module packages are dlopen'd at runtime and invisible to dpkg-shlibdeps,
  so they are now listed explicitly — without them the player could not
  create a window or load its UI on a minimal system. The SVG/image-format
  plugin recommends now name real Debian packages (qt6-svg-plugins,
  qt6-image-formats-plugins); the previous qt6-svg entry did not exist
- The aspect-ratio playback-menu action now uses the `shortcutText` API
  available in the pinned dux-qml-common revision. The 0.7.0 embedded UI
  referenced the newer `hintText` name instead, so the shell exited while
  loading and the player never appeared
- Cold-starting the player with bare `dvideo` or `dvideo open` now waits for
  the shell startup handshake instead of reporting success immediately. If
  the UI exits before connecting, the CLI prints the captured QML error and
  the path to the bounded `ui-crash.log` report; a startup timeout is also
  recorded there instead of disappearing with the daemon's stderr
- Files opened in "Add to playlist" mode no longer interrupt the current
  playback; they are queued behind it as the setting describes. They still
  start automatically when the player is idle

## [0.7.0] - 2026-12-16

### Added

- Interface internationalization: user-facing strings are contextual
  translation terms, a Language setting is available and defaults to the
  system language, POEditor-ready catalogs are generated with
  `make i18n-extract`, and translations ship for Spanish, French, German,
  Italian, Simplified Chinese, Japanese, and Korean
- Audio track switching now shows real track labels from container
  metadata (title and language, e.g. "Commentary (English)") in the
  track list and the OSD, with a new `#` key binding to cycle tracks
- Audio and subtitle track buttons in the controls bar, each with a track
  count badge and a popup listing the tracks with their real labels for
  direct selection; the subtitle popup includes an "Off" entry. The audio
  selector is disabled when there is only one audio track
- Subtitle support for embedded and external text subtitles: the daemon
  extracts the selected track with ffmpeg, including sidecar files mpv finds
  next to the video such as `.srt`, and the player renders cues itself in a
  themed overlay synced to playback. New key bindings: `j` cycles subtitle
  tracks (including off), `v` toggles subtitle visibility
- OSD is now themed (follows matugen/DMS colors like the rest of the UI),
  with new Appearance settings to disable it or move it to the bottom
- Subtitle appearance settings: font size and distance from the bottom edge
- The first subtitle track is now selected automatically when playback
  starts, controlled by the new "Show subtitles automatically" setting
- Seek backward/forward buttons flanking play/pause in the controls bar,
  using circular skip icons and the configured seek step, and playlist
  previous/next buttons on the outer sides of the transport cluster
- All controls bar buttons now have tooltips
- Window controls, panel close buttons, the compact settings menu button,
  and playlist entry removal buttons now have tooltips
- Playback menu in the controls bar grouping shuffle, file looping, aspect
  ratio cycling, and application settings behind one overflow button; the
  aspect-ratio action shows the currently selected mode
- Fit-window-to-video button beside the maximize control in the window header
- The seek slider shows the dragged-to time in a tooltip while scrubbing,
  and the volume slider shows the percentage while dragging
- Playlist support: opening several files at once plays the first one and
  queues the rest; the playlist panel (new button in the controls bar or the
  `b` key) lists the queue with click-to-play, per-entry removal, and a
  clear-all button
- Opening a folder queues every video file it contains, naturally sorted
  (ep2 before ep10); non-video files and subfolders are skipped
- New "Opening files while playing" setting: files opened while something is
  playing are either added to the playlist (default) or replace it
- `dvideo open --append` forces queueing regardless of that setting
- Shuffle toggle in the controls bar: mpv physically reorders the playlist
  and can restore the original order
- Playlist and media-info buttons in the controls bar are now proper toggles
  showing whether their panel is open
- The media information panel now includes container metadata, codec
  profiles, aspect/color/chroma details, audio sample format, per-track
  languages and flags, and chapter position when mpv provides them; missing
  video framerates now fall back to container or playback framerate estimates
- The file picker allows selecting multiple files at once: they open as a
  batch, first one playing and the rest queued, following the
  "Opening files while playing" setting like other batch opens
- New "Controls hide delay" setting (1-10 seconds) for how long the
  controls stay visible during playback before fading out
- Advanced interface timing overrides in `ui-settings.json`:
  `controlsFadeDurationMs`, `osdSlideDurationMs`, `osdFadeDurationMs`,
  `osdVisibleDurationMs`, and `subtitleSlideDurationMs`. These are real
  millisecond values independent of the global motion-duration scale
- Playlist navigation and control through IPC (`player.next`,
  `player.previous`, `player.playlistPlayIndex`, `player.playlistRemove`,
  `player.playlistMove`, `player.playlistClear`, `player.playlist` query)
  and through MPRIS: Next/Previous, LoopStatus "Playlist", and writable
  Shuffle, with CanGoNext/CanGoPrevious now reflecting the queue
- `dvideo version` prints the application version, source commit, and build
  time instead of being interpreted as a media file name
- Keyboard shortcut reference in Settings, grouped by playback, tracks,
  window, and settings-navigation context with read-only key caps

### Changed

- **Breaking:** Closing the window (close button or compositor close such as
  super+q) now always exits the entire app — UI, daemon, and MPRIS — with no
  lingering processes. The system tray icon and the close-to-tray setting are
  removed
- Subtitle rendering no longer uses the playback engine's own compositing
  at all; the player renders subtitle text itself, so appearance is uniform
  across containers and follows the theme. Plain text only: no ASS/SSA
  styling
- The default subtitle distance from the bottom edge is now 50 px instead
  of 96 px
- The stop button is gone from the controls bar — playback stop remains
  available through IPC
- Controls bar buttons no longer take keyboard focus: clicking one and then
  using the keyboard no longer leaves a lingering focus tint that read as a
  phantom "on" state, and space always toggles pause instead of re-clicking
  the last-clicked button
- Playback actions now show consistent OSD feedback whether triggered by
  keyboard, controls, menus, IPC, or MPRIS. This covers transport, seeking,
  volume/mute, speed, looping, shuffle, track/subtitle selection, frame
  stepping, and playlist navigation; fitting the window to the video no
  longer shows an OSD
- Playlist previous/next buttons now use the same tonal circular styling as
  the seek backward/forward buttons, and the transport buttons are evenly
  spaced
- The controls bar is reorganized with playlist, mute, volume, and audio track
  on the left; playback controls centered in the window with the time readout
  to their right; and file, panel, and playback-settings actions
  on the right. The application settings button moved from the window header
  into that menu
- The playback time readout has more separation from the transport controls
- The daemon now watches the UI startup: if the shell process fails to
  connect within 12 seconds of launch, the whole app shuts down cleanly
  instead of staying running windowless in the background, so the next
  launch starts fresh instead of talking to a zombie
- Screenshots are saved to `~/Pictures/dvideo-<number>.png` instead of
  mpv's default `mpv-shot` naming
- Settings are now a separate window with a sidebar, section search, and
  keyboard navigation, following the Dux Files layout: General, Playback,
  Appearance, and Subtitles sections plus an About section with the version,
  backend status, and project links. The standalone about dialog is gone, and
  so is the info button in the window header
- The window header no longer shows the playing file's name; the OS-level
  window title still does
- `make` now builds the full player with the UI embedded, so
  `make && sudo make install` is all a source install needs. The old fast
  build moved to `make dev`
- `make install` only copies files and asks you to run `make` first when
  nothing is built. It no longer compiles, so `sudo make install` doesn't
  leave root-owned build files in the checkout

### Fixed

- Playback OSD values now reflect the action just performed instead of stale
  pre-action UI state, fixing inverted play/pause and mute feedback
- `dvideo status -w` and other subscribers now receive the cached playback,
  playlist, and track-list state immediately after subscribing instead of
  waiting for the next player report
- Distro packages now depend on the ffmpeg CLI used for subtitle extraction
- The fit-window button now resizes the window around the currently displayed
  video size instead of scaling back toward the source video's native size
- The top-positioned OSD is now vertically centered with the window header
  buttons
- Subtitles now move above a bottom-positioned OSD or the visible bottom
  control panel only when their resting position would overlap it, with a
  quick configurable transition
- The bottom-positioned OSD now clears the visible bottom control panel
  instead of overlapping it
- Button tooltips now appear correctly: the passive input monitor no longer
  blocks hover, bottom-bar tooltips open above their buttons, and header
  button tooltips open below them
- Tooltips and other spring-driven states no longer stay invisible when
  running on upstream quickshell; without the fork spring runtime they snap
  to their final state instead
- Audio and subtitle track selection checkmarks now use the same trailing
  position as checkmarks in the playback menu
- The controls bar now reflows correctly while the window is resized instead
  of keeping stale button positions, hides less essential controls
  progressively at narrow widths, keeps those hidden controls available in
  the playback overflow menu, and fits within the 480×270 minimum window size
- Drag-and-drop events reach the player window again: the drop target was
  buried under the full-window click surface and video output, and Qt on
  Wayland delivers drag events by z-order hit-testing, so overlapping
  siblings consumed them all. The drop target is now the topmost item
  covering the whole window. This is the receiver-side fix; it cannot repair
  sources whose drag payloads are incompatible or empty
- Building from a fresh clone: `make` now fetches the `dux-qml-common`
  submodule when it is missing instead of failing in `shell-embed` with
  "cannot stat 'quickshell/./DCommon'", and the plugin build names the libmpv
  dev package to install instead of failing on a missing `mpv/client.h`

### Removed

- Zoom in/out (keys, ctrl+wheel, control bar buttons); aspect ratio cycling
  remains
- The "Window title bar" setting, which never had any effect on the player
  window

## [0.6.0] - 2026-12-14

### Added

- Settings dialog in the window header (gear button or Ctrl+,) with behavior,
  playback, and appearance sections: close to tray, resize window to video,
  auto-hide controls, remember volume, volume and seek steps, theme mode, and
  window title bars
- The last volume is now tracked continuously and restored on startup when
  "remember volume" is enabled

### Changed

- Closing the window now follows one rule for the header button, compositor
  close requests (super+q et al.), and Escape alike: hide to the tray when
  close-to-tray is on and a tray hosts the icon, otherwise quit the player
  and the backend. Previously a compositor close always quit while the header
  button could hide, and Escape could strand the player hidden with no tray
  to reach it from
- Playback now pauses whenever the window hides and does not resume on its
  own when the window is shown again
- Left/right arrow seeking now uses the configured seek step instead of a
  hardcoded 5 seconds
- **Breaking:** Renamed the application from Dux Player to Dux Video and the
  command from `dplayer` to `dvideo`. The application ID is now
  `dev.duxlabs.video`; the MPRIS name, package name, QML module, socket,
  environment variables, and XDG config/cache/state directories now use the
  `dvideo` identity. Existing `dplayer` settings and running instances are
  not migrated or controlled

## [0.5.0] - 2026-12-13

### Added

- About dialog in the window header with the project icon, version, project
  link, and license summary
- Third-party license inventory and canonical packaged license texts; package
  metadata now also covers libdwarf and Wayland protocol licenses

### Changed

- Window header controls now float directly over the video with centered subtle
  circular backgrounds, an opaque close button, and a slightly larger close
  target instead of sitting on a separate filled bar
- Playlist panel now docks to the left edge and can remain open together with
  the info panel
- Left/right cursor keys still seek during video playback but now move to the
  previous/next playlist entry while showing still images
- Window controls start hidden and are revealed by mouse activity instead of
  appearing automatically when the player or media opens
- Application desktop identity is now consistently `co.frontyard.dplayer`
  across the Wayland app id, desktop/AppStream metadata, icon name, MPRIS
  desktop entry, KDE service menu, and niri rule
- Tray icon now uses the monochrome symbolic artwork instead of the full-color
  app icon; `systray.svg` is installed with the application and exported
  through StatusNotifier `IconThemePath` so tray hosts can resolve it. The icon
  follows dark/light mode with high-contrast variants: dark desktops use light
  symbolic artwork, while light desktops use a dark generated pixmap, including
  DMS mode changes that do not reach the xdg portal

### Fixed

- Keyboard shortcuts now continue working after focus moves into the floating
  controls or side panels

## [0.4.0] - 2026-12-04

### Added

- IPC now covers window hide/toggle, percent seeking, frame stepping,
  playlist entry selection/removal/reorder/clear, audio/subtitle track
  selection and cycling, subtitle visibility, and screenshots
- IPC state reporting now includes selected track ids, subtitle visibility,
  video/cache/seeking state, and window visibility/fullscreen/panel/zoom/aspect
  state; full playlist and track lists are cached and exposed through
  `player.playlist`/`player.trackList` without rebroadcasting them every second
- `--help` and `dplayer ipc --help` now document the complete IPC surface,
  including parameters, event topics, file-browser methods, async command
  semantics, and user-facing environment overrides
- MIT project license; distro package metadata now identifies the licenses
  of the project and bundled components

### Fixed

- `player.previous` IPC returned success without doing anything: the daemon
  emitted `previous` while the UI expected mpv-style `prev`
- Opening several files in one cold-start command could drop every entry but
  the first: the initial replace was parked until the mpv render context came
  up while later appends went through immediately and were then wiped. Pending
  opens now keep their order and replace/append mode
- MPRIS state stopped updating whenever the tray icon registered: the state
  store kept only one change callback and tray registration replaced the
  MPRIS one. State change notifications now fan out to all subscribers

## [0.3.0] - 2026-12-04

### Added

- Live desktop theme detection: dark/light switches apply while the
  player is running (themeMode "auto"). The mode comes from the DMS
  palette's own flag when DMS is present — its light toggle never reaches
  the xdg portal — and from the portal color-scheme otherwise; on desktops
  exposing an accent color (GNOME 47+, KDE Plasma 6) the palette re-hues
  toward it Material-You style when no DMS palette is present — tones stay
  put, chroma scales per role, a grey accent naturally yields a monochrome
  theme

### Fixed

- Dark/light system changes never applied on GNOME desktops (e.g. Fedora
  Workstation) when themeMode was "auto": GNOME reports its light style as
  portal color-scheme 0 ("no preference") — its toggle never emits 2 — so
  the app stayed dark in both states while the accent color still updated.
  Only an explicit prefer-dark (1) now counts as dark
- Packages could ship `/usr/share/applications/intent.cache`: desktop-file-utils
  0.29's `update-desktop-database` (run by `make install`) writes it next to
  `mimeinfo.cache`, and the generated file conflicts with the system's own
  copy at install time. `make install` no longer runs the desktop/icon cache
  refreshers — distro package triggers regenerate the caches on real installs,
  so nothing is generated into DESTDIR staging trees anymore
- Package versions were inconsistent across formats: builds outside a git
  checkout fell back to `0.0.0`, tagless trees produced a bare sha, and rpm
  snapshots got `Release 0.1` while deb/arch used `1`. Source tarballs now
  embed the resolved git-describe in `.pkgversion` (read back by
  `resolve_version` and the Makefile `VERSION` fallback), untagged trees
  resolve to `0.0.0.g<sha>`, and rpm `Release` is always `1` — same commit,
  same version on every format
- Package and local builds silently compiled against go1.27.0: with no
  `toolchain` directive, `GOTOOLCHAIN=auto` resolves the `go 1.27` floor
  exactly, so shipped binaries missed the stdlib security fixes in
  1.27.1–1.27.4. `toolchain go1.27.4` is now pinned in go.mod
- Floating controls could stay visible indefinitely: unfiltered mouse
  motion bypassed the movement deadzone, and the one-shot autohide timer
  stopped when hiding was inhibited once. Autohide now uses a repeating
  inactivity watchdog, with clicks tracked through a passive input monitor
  and slow pointer drift ignored

## [0.2.0] - 2026-12-04

### Added

- File open dialog is now the Dux file browser (`FileBrowserModal`):
  grid/list views, path bar with completion, preview pane, thumbnails and
  live directory watching, backed by a real filesystem service in the
  daemon (`dux-go/files` over IPC) instead of the Qt platform dialog.
  Picker state (last location, view mode, zoom) persists across restarts
- `files.resolveLocation`/`files.preview`/`files.imageSize` IPC methods
  backing the picker's path bar, text preview pane and image dimensions
- Mouse movement anywhere in the window keeps the floating controls
  visible; resting the cursor on either bar pins them indefinitely.
  Sensor jitter is filtered through a movement deadzone plus a
  net-displacement check when the autohide timer fires
### Changed

- Header and controls bar are floating semi-transparent overlay cards in
  all window modes, with timeout autohide applying windowed too
- Default fit-to-video window size is capped at 60% of the screen per
  dimension instead of nearly filling it; small videos open at native
  size without upscaling
- Controls bar is responsive: below ~860px window width the geometry
  buttons (aspect/zoom/fit) and speed indicator drop out, below ~610px
  shuffle/loop/volume slider follow and the time label compacts

### Fixed

- Fit-to-video on file load never resized the window: the aspect was
  polled before mpv populated `video-params` (now observed as a reactive
  node property in the plugin), and the window resize itself was a no-op
  because Quickshell floating windows ignore size changes once visible —
  resizing now goes through `MpvItem.resizeWindow()` on the backing
  QWindow directly
- Controls no longer auto-hide while paused or idle: `reveal()` used to
  force-restart the hide timer in states where it should never run, and
  pausing now reveals the controls if they were hidden
- Overlay autohide never fired with the mouse inside the window: the
  bars' HoverHandlers got stuck `hovered` (Qt leave-detection quirk) —
  bar hit-testing is now a plain geometry check against the tracked
  cursor position
- Info/playlist panels sat flush against the header/footer bars — anchor
  margins now account for the overlay insets so the panels float with
  matching gaps
- Filesystem watch events from the files service were published to a
  private event bus instead of the server's — subscribers now receive
  create/rename/delete batches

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

[Unreleased]: https://github.com/frontyard/dvideo/compare/v0.8.0...HEAD
[0.8.0]: https://github.com/frontyard/dvideo/compare/v0.7.3...v0.8.0
[0.7.3]: https://github.com/frontyard/dvideo/compare/v0.7.2...v0.7.3
[0.7.2]: https://github.com/frontyard/dvideo/compare/v0.7.1...v0.7.2
[0.7.1]: https://github.com/frontyard/dvideo/compare/v0.7.0...v0.7.1
[0.7.0]: https://github.com/frontyard/dvideo/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/frontyard/dvideo/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/frontyard/dvideo/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/frontyard/dvideo/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/frontyard/dvideo/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/frontyard/dvideo/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/frontyard/dvideo/releases/tag/v0.1.0
