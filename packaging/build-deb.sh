#!/bin/sh
# Build a .deb via dpkg-deb (no debhelper needed — the package ships no
# maintainer scripts). Runtime Depends are computed with dpkg-shlibdeps.
set -eu
cd "$(dirname "$0")/.."
. ./packaging/common.sh

PKG=dvideo
resolve_version
ARCH=$(dpkg --print-architecture)
ROOT=build/deb-root
OUT=build

rm -rf "$ROOT"
mkdir -p "$ROOT" "$OUT"

make release plugin VERSION="$PKGVER"
make install DESTDIR="$PWD/$ROOT" PREFIX=/usr
# bundled Quickshell runtime — libdux-qt-runtime.so.0 under /usr/lib/dvideo
"$PWD/packaging/build-qtruntime.sh" "$PWD/$ROOT"

# dpkg-shlibdeps wants a debian/control in cwd for package context
ROOTDIR=$PWD/$ROOT
mkdir -p "$ROOTDIR/usr/share/doc/dvideo"
{
    printf '%s\n' 'Dux Video is licensed under the MIT License. Third-party components are inventoried in THIRD_PARTY_LICENSES.md; license texts are in licenses/.'
    printf '\n'
    cat LICENSE
} > "$ROOTDIR/usr/share/doc/dvideo/copyright"
chmod 644 "$ROOTDIR/usr/share/doc/dvideo/copyright"
install -Dm644 LICENSE "$ROOTDIR/usr/share/doc/dvideo/LICENSE"
install -Dm644 THIRD_PARTY_LICENSES.md "$ROOTDIR/usr/share/doc/dvideo/THIRD_PARTY_LICENSES.md"
install -dm755 "$ROOTDIR/usr/share/doc/dvideo/licenses"
install -m644 licenses/*.txt "$ROOTDIR/usr/share/doc/dvideo/licenses/"
CTRL=$PWD/build/deb-work
mkdir -p "$CTRL/debian"
printf 'Source: %s\nPackage: %s\nArchitecture: any\n' "$PKG" "$PKG" > "$CTRL/debian/control"
DEPS=$(cd "$CTRL" && dpkg-shlibdeps -O \
    "$ROOTDIR/usr/lib/dvideo/qml/DuxVideo/libdvideo.so" \
    "$ROOTDIR/usr/lib/dvideo/libdux-qt-runtime.so.0" \
    "$ROOTDIR/usr/bin/dvideo" | sed 's/^shlibs:Depends=//')
DEPS=${DEPS:-libmpv2}

# dpkg-shlibdeps only sees linked libraries. The Qt wayland platform plugin,
# the QML module plugins and the image-format/SVG plugins are dlopen'd at
# runtime, so they must be named by hand: without qt6-wayland no window can be
# created at all, and without the qml6-module packages the UI fails to load.
DLOPEN_DEPS="qt6-wayland, qml6-module-qtquick, qml6-module-qtquick-window, qml6-module-qtquick-layouts, qml6-module-qtquick-controls, qml6-module-qtquick-templates, qml6-module-qtquick-effects, qml6-module-qtquick-shapes, qml6-module-qtcore, qml6-module-qt-labs-folderlistmodel"

mkdir -p "$ROOT/DEBIAN"
cat > "$ROOT/DEBIAN/control" <<EOF
Package: $PKG
Version: $PKGVER-1
Section: video
Priority: optional
Architecture: $ARCH
Maintainer: Dux Labs <noreply@duxlabs.dev>
Depends: $DEPS, ffmpeg, $DLOPEN_DEPS
Recommends: qt6-svg-plugins, qt6-image-formats-plugins
Homepage: https://github.com/frontyard/dvideo
Description: mpv-based media player with a Quickshell UI
 Dux Video is a lightweight audio/video player built on libmpv with a
 Quickshell/QML interface in the DMS design language, with MPRIS support.
 The Quickshell runtime is bundled — no external qs needed.
EOF

dpkg-deb --build --root-owner-group "$ROOT" "$OUT/${PKG}_${PKGVER}-1_${ARCH}.deb"
echo "built $OUT/${PKG}_${PKGVER}-1_${ARCH}.deb"
