#!/bin/sh
# Build a pacman package with makepkg from a pristine source tarball.
# makepkg refuses to run as root — when invoked as root (CI containers),
# the actual build runs as the 'builder' user, which must exist and have
# passwordless sudo for makepkg -s dependency installation.
set -eu
cd "$(dirname "$0")/.."
. ./packaging/common.sh

resolve_version
WORK=$PWD/build/arch
rm -rf "$WORK"
mkdir -p "$WORK" "$PWD/build"

make_src_tarball "$WORK/dplayer-$PKGVER.tar.gz" "dplayer-$PKGVER"
sed "s/^pkgver=.*/pkgver=$PKGVER/" packaging/PKGBUILD > "$WORK/PKGBUILD"

if [ "$(id -u)" -eq 0 ]; then
    chown -R builder:builder "$WORK" 2>/dev/null || chown -R builder "$WORK"
    su builder -c "cd '$WORK' && makepkg -s --noconfirm -f"
else
    cd "$WORK" && makepkg -s --noconfirm -f
fi

cp "$WORK"/*.pkg.tar.* "$PWD/build/"
ls "$PWD"/build/*.pkg.tar.*
