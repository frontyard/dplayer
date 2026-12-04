#!/bin/sh
# Build a .deb via dpkg-deb (no debhelper needed — the package ships no
# maintainer scripts). Runtime Depends are computed with dpkg-shlibdeps.
set -eu
cd "$(dirname "$0")/.."
. ./packaging/common.sh

PKG=dplayer
resolve_version
ARCH=$(dpkg --print-architecture)
ROOT=build/deb-root
OUT=build

rm -rf "$ROOT"
mkdir -p "$ROOT" "$OUT"

make install DESTDIR="$PWD/$ROOT" PREFIX=/usr VERSION="$PKGVER"
# bundled Quickshell runtime — libdux-qt-base.so.0 under /usr/lib/dplayer
"$PWD/packaging/build-qtbase.sh" "$PWD/$ROOT"

# dpkg-shlibdeps wants a debian/control in cwd for package context
ROOTDIR=$PWD/$ROOT
mkdir -p "$ROOTDIR/usr/share/doc/dplayer"
{
    printf '%s\n' 'Dux Player is licensed under the MIT License. Third-party components are inventoried in THIRD_PARTY_LICENSES.md; license texts are in licenses/.'
    printf '\n'
    cat LICENSE
} > "$ROOTDIR/usr/share/doc/dplayer/copyright"
chmod 644 "$ROOTDIR/usr/share/doc/dplayer/copyright"
install -Dm644 LICENSE "$ROOTDIR/usr/share/doc/dplayer/LICENSE"
install -Dm644 THIRD_PARTY_LICENSES.md "$ROOTDIR/usr/share/doc/dplayer/THIRD_PARTY_LICENSES.md"
install -dm755 "$ROOTDIR/usr/share/doc/dplayer/licenses"
install -m644 licenses/*.txt "$ROOTDIR/usr/share/doc/dplayer/licenses/"
CTRL=$PWD/build/deb-work
mkdir -p "$CTRL/debian"
printf 'Source: %s\nPackage: %s\nArchitecture: any\n' "$PKG" "$PKG" > "$CTRL/debian/control"
DEPS=$(cd "$CTRL" && dpkg-shlibdeps -O \
    "$ROOTDIR/usr/lib/dplayer/qml/DuxPlayer/libdplayer.so" \
    "$ROOTDIR/usr/lib/dplayer/libdux-qt-base.so.0" \
    "$ROOTDIR/usr/bin/dplayer" | sed 's/^shlibs:Depends=//')
DEPS=${DEPS:-libmpv2}

mkdir -p "$ROOT/DEBIAN"
cat > "$ROOT/DEBIAN/control" <<EOF
Package: $PKG
Version: $PKGVER-1
Section: video
Priority: optional
Architecture: $ARCH
Maintainer: Dux Labs <noreply@duxlabs.dev>
Depends: $DEPS
Recommends: qt6-svg
Homepage: https://github.com/frontyard/dplayer
Description: mpv-based media player with a Quickshell UI
 Dux Player is a lightweight audio/video player built on libmpv with a
 Quickshell/QML interface in the DMS design language, with MPRIS support.
 The Quickshell runtime is bundled — no external qs needed. qt6-svg is
 recommended so SVG icons render.
EOF

dpkg-deb --build --root-owner-group "$ROOT" "$OUT/${PKG}_${PKGVER}-1_${ARCH}.deb"
echo "built $OUT/${PKG}_${PKGVER}-1_${ARCH}.deb"
