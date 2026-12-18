# Third-party licenses

Dux Video itself is licensed under the [MIT License](LICENSE). This file
inventories the significant third-party components used by the project,
especially components embedded in or shipped with release artifacts.

License names use [SPDX identifiers](https://spdx.org/licenses/). The canonical
license texts referenced here are copied in [`licenses/`](licenses/); those
texts use placeholders where a license normally carries a copyright line. The
tables identify copyright/authorship where upstream provides a clear notice;
grouped Go modules retain their individual copyright files upstream. Versions
of Go modules are pinned in `core/go.mod` and `core/go.sum`; versions of other
build-time inputs are pinned by the corresponding build scripts.

## Bundled runtime components

Packaged builds compile and ship `libdux-qt-runtime.so.0`, the
Dux/Quickshell runtime. The application does not use an external `qs`
binary.

| Component | License | Copyright / notice | Use |
|---|---|---|---|
| [dux-qt-runtime](https://github.com/duxlabs-dev/dux-qt-runtime) | [LGPL-3.0-only](licenses/LGPL-3.0-only.txt) | Quickshell/Dux runtime authors | QML runtime shipped as `libdux-qt-runtime.so.0` |
| [Quickshell](https://github.com/quickshell-mirror/quickshell) | [LGPL-3.0-only](licenses/LGPL-3.0-only.txt) | Quickshell authors | upstream project from which dux-qt-runtime is forked |
| [cpptrace](https://github.com/jeremy-rifkin/cpptrace) | [MIT](licenses/MIT.txt) | Copyright (c) 2023-2025 Jeremy Rifkin | crash/stack-trace support vendored into the dux-qt-runtime build |
| [libdwarf](https://github.com/davea42/libdwarf-code) | [LGPL-2.1-only](licenses/LGPL-2.1-only.txt), with some BSD/public-domain files upstream | Silicon Graphics, Inc. and libdwarf contributors | DWARF symbol resolution fetched and statically built by cpptrace |
| [zstd](https://github.com/facebook/zstd) | [BSD-3-Clause](licenses/BSD-3-Clause.txt) or [GPL-2.0-only](licenses/GPL-2.0-only.txt); the BSD terms are used here | Copyright (c) Meta Platforms, Inc. and affiliates | compression support fetched and statically built through cpptrace/libdwarf |
| [CLI11](https://github.com/CLIUtils/CLI11) | [BSD-3-Clause](licenses/BSD-3-Clause.txt) | Copyright (c) 2017-2026 University of Cincinnati, developed by Henry Schreiner, and CLI11 contributors | command-line parser compiled into dux-qt-runtime |
| Hyprland Wayland protocol XML | [BSD-3-Clause](licenses/BSD-3-Clause.txt) | Copyright notices by outfoxxed, Vaxry and WhySoBad in the XML files | compositor protocol definitions compiled into dux-qt-runtime |
| wlr-screencopy Wayland protocol XML | [MIT](licenses/MIT.txt) | Copyright © 2018 Simon Ser; Copyright © 2019 Andri Yngvason | screencopy protocol definition compiled into dux-qt-runtime |
| wlr layer-shell/foreign-toplevel Wayland protocol XML | [HPND-sell-variant](licenses/HPND-sell-variant.txt) | Copyright © 2017 Drew DeVault; Copyright © 2018 Ilia Bozhinov | window/layer-shell protocol definitions compiled into dux-qt-runtime |

The dux-qt-runtime license documentation states that applications distributing a
linked copy should include both the LGPLv3 text and the GPLv3 text referenced
by it. Local copies are at [`licenses/LGPL-3.0-only.txt`](licenses/LGPL-3.0-only.txt)
and [`licenses/GPL-3.0-only.txt`](licenses/GPL-3.0-only.txt).

## Embedded QML and assets

The release binary embeds the QML tree, including the `dux-qml-common` widget
library and its bundled fonts/assets.

| Component | License | Copyright / notice | Use |
|---|---|---|---|
| [dux-qml-common](https://github.com/duxlabs-dev/dux-qml-common) | [MIT](licenses/MIT.txt) | Copyright (c) 2025-2026 Avenge Media LLC | shared QML widgets, browser components, theme helpers |
| AndroidX Material Shapes geometry | [Apache-2.0](licenses/Apache-2.0.txt) | Copyright 2024 The Android Open Source Project | normalized shape geometry in `MaterialShapeData.js` |
| [Material Color Utilities](https://github.com/material-foundation/material-color-utilities) | [Apache-2.0](licenses/Apache-2.0.txt) | Copyright 2021 Google LLC | HCT/CAM16 color implementation ported into `Hct.js` |
| Material Symbols Rounded font | [Apache-2.0](licenses/Apache-2.0.txt) | Google / Material Symbols authors | icon font |
| DM Serif Display | [OFL-1.1](licenses/OFL-1.1.txt) | Adobe and Google LLC notices in the bundled `OFL.txt` | display font |
| Fira Code Nerd Font | [OFL-1.1](licenses/OFL-1.1.txt) | Copyright (c) 2014 The Fira Code Project Authors | monospace/icon font |
| Google Sans Flex | [OFL-1.1](licenses/OFL-1.1.txt) | Google Sans Flex Project Authors | UI font |
| Gochi Hand | [OFL-1.1](licenses/OFL-1.1.txt) | Copyright (c) 2011 Juan Pablo del Peral | handwriting font |
| Notable | [OFL-1.1](licenses/OFL-1.1.txt) | Copyright 2018 The Notable Project Authors | display font |
| [fzf-for-js](https://github.com/ajitid/fzf-for-js) | [BSD-3-Clause](licenses/BSD-3-Clause.txt) | Copyright (c) 2021 Ajit | fuzzy matching helper in `DCommon/Common/fzf.js` |

The license/notice files accompanying the bundled fonts, material-shape
geometry and fzf helper are present in the source tree under
`dux-qml-common/DCommon/` and are copied into the embedded source tree by
`make shell-embed`.

## Go modules compiled into the daemon

The daemon is a static Go binary. The following modules are compiled into
`cmd/dvideo` according to `go list -deps ./cmd/dvideo`:

| License | Modules |
|---|---|
| [MIT](licenses/MIT.txt) | `github.com/aymanbagabas/go-osc52/v2`, `github.com/charmbracelet/colorprofile`, `github.com/charmbracelet/lipgloss`, `github.com/charmbracelet/log`, `github.com/charmbracelet/x/ansi`, `github.com/charmbracelet/x/cellbuf`, `github.com/charmbracelet/x/term`, `github.com/clipperhouse/uax29/v2`, `github.com/duxlabs-dev/dux-go`, `github.com/go-logfmt/logfmt`, `github.com/lucasb-eyer/go-colorful`, `github.com/mattn/go-isatty`, `github.com/mattn/go-runewidth`, `github.com/muesli/termenv`, `github.com/rivo/uniseg`, `github.com/xo/terminfo` |
| [Apache-2.0](licenses/Apache-2.0.txt) | `github.com/ebitengine/purego`, `github.com/spf13/cobra` |
| [BSD-2-Clause](licenses/BSD-2-Clause.txt) | `github.com/godbus/dbus/v5` |
| [BSD-3-Clause](licenses/BSD-3-Clause.txt) | `github.com/fsnotify/fsnotify`, `github.com/spf13/pflag`, `golang.org/x/image`, `golang.org/x/sys`, `golang.org/x/text` |

`github.com/ebitengine/purego` is Apache-2.0 overall, but its `internal/fakecgo`
runtime support contains Go-runtime-derived BSD-licensed portions carrying The
Go Authors copyright; those portions are relevant here because dvideo is built
with `CGO_ENABLED=0`.

`go.mod` also resolves `github.com/inconshreveable/mousetrap`
([Apache-2.0](licenses/Apache-2.0.txt), copyright 2022 Alan Shreve, a
Windows-only cobra helper) and `golang.org/x/exp`
([BSD-3-Clause](licenses/BSD-3-Clause.txt)); neither is compiled into the Linux
daemon.

## Dynamically linked system components

These components are not vendored or shipped by the project packages. They are
provided by the target system, so their exact build options and license texts
come from the distribution.

| Component | License | Use |
|---|---|---|
| Qt 6 Core/Gui/Qml/Quick/OpenGL/Wayland | Usually [LGPL-3.0-only](licenses/LGPL-3.0-only.txt), also available under commercial Qt licenses | QML rendering, windowing, OpenGL and platform integration |
| libmpv | [GPL-2.0-or-later](licenses/GPL-2.0-or-later.txt) in default GPL builds; [LGPL-2.1-or-later](licenses/LGPL-2.1-or-later.txt) when mpv is built with GPL-only files disabled | media decoding and playback through `MpvItem` |
| FFmpeg/libav libraries used by libmpv | LGPL or GPL depending on the system FFmpeg build | media demuxing/decoding, indirectly through libmpv |

## Scope notes

- Build tools such as Go, CMake, Ninja, pkg-config and compilers are not listed
  because they are not linked into or distributed as part of dvideo.
- Low-level transitive operating-system libraries are not listed exhaustively.
  Distribution packages link the system copies and their copyright/licensing
  documentation remains in the distribution's own packages.
- This file is an inventory, not legal advice. When in doubt, consult the
  upstream license text for the exact component and version being distributed.
