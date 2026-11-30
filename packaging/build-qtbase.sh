#!/bin/sh
# Build libdux-qt-base.so.0 (Quickshell runtime as a shared library, forked
# at duxlabs-dev/dux-qt-base) and stage it where the daemon's qtbase
# locator probes: <exe>/../lib/<exename>/libdux-qt-base.so.0 — i.e.
# /usr/lib/dplayer/ for packaged installs. The 'lib' dir is literal on
# every distro (the locator does not know lib64).
#
#   QTBASE_VERSION=v0.4.75 packaging/build-qtbase.sh <staging-root>
#
# Results in <staging>/usr/lib/dplayer/libdux-qt-base.so.0 (real file —
# dlopen opens it by that exact name, no symlink needed).
#
# Needs: git cmake ninja + qt6{base,declarative,wayland,shadertools} dev
# incl. private headers, cli11, spirv-tools, libdrm, libxkbcommon,
# wayland-protocols, libunwind (for vendored cpptrace). The library links
# private Qt APIs and must be built against the same Qt release it runs
# with — always build inside the target distro (this is why the CI
# package jobs build it per-container).
set -eu

HERE=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
. "$HERE/common.sh"

QTBASE_VERSION=${QTBASE_VERSION:-v0.4.75}
STAGING=${1:?usage: build-qtbase.sh <staging-root>}
mkdir -p "$STAGING"
STAGING=$(CDPATH='' cd -- "$STAGING" && pwd)
WORK=${QTBASE_WORKDIR:-$(mktemp -d)}
trap '[ -n "${QTBASE_WORKDIR:-}" ] || rm -rf "$WORK"' EXIT

echo "qtbase: building dux-qt-base $QTBASE_VERSION"
src="$WORK/src"
git clone --depth 1 --branch "$QTBASE_VERSION" \
    https://github.com/duxlabs-dev/dux-qt-base "$src"
# rendercontrol.cpp uses QHash::tryEmplace (Qt 6.9+) though upstream
# declares QT_MIN_VERSION 6.8 — drop render control where Qt is too old.
case $(pkg-config --modversion Qt6Core 2>/dev/null || echo 0) in
    6.[0-8].*) RENDER_CONTROL=OFF ;;
    *) RENDER_CONTROL=ON ;;
esac

# VENDOR_CPPTRACE: cpptrace is only packaged on some distros; vendoring
# keeps the build uniform and links it statically into the crash handler.
# The SERVICE_*/BLUETOOTH/NETWORK/X11/I3 features are off — dplayer's QML
# imports only Quickshell/.Wayland/.Io/.Widgets and the daemon does its own
# MPRIS/tray — so the library stays free of polkit/pipewire/pam/xcb/DBus
# runtime deps. Everything the wayland UI needs (incl. screencopy and,
# where Qt allows, dmabuf render control → gbm/egl/vulkan-headers) stays on.
cmake -S "$src" -B "$WORK/build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DGIT_REVISION="$QTBASE_VERSION" \
    -DCMAKE_INSTALL_PREFIX=/usr \
    -DCMAKE_INSTALL_LIBDIR=lib \
    -DDISTRIBUTOR="dplayer package" \
    -DVENDOR_CPPTRACE=ON \
    -DWAYLAND_RENDER_CONTROL=$RENDER_CONTROL \
    -DX11=OFF -DI3=OFF \
    -DBLUETOOTH=OFF -DNETWORK=OFF \
    -DSERVICE_STATUS_NOTIFIER=OFF -DSERVICE_PIPEWIRE=OFF -DSERVICE_MPRIS=OFF \
    -DSERVICE_PAM=OFF -DSERVICE_POLKIT=OFF -DSERVICE_GREETD=OFF \
    -DSERVICE_UPOWER=OFF -DSERVICE_NOTIFICATIONS=OFF
cmake --build "$WORK/build"
DESTDIR="$WORK/dest" cmake --install "$WORK/build" >/dev/null

# cmake --install lands versioned .so + symlinks under <prefix>/lib; ship
# the dereferenced real file under the name the locator dlopens.
dst="$STAGING/usr/lib/dplayer"
mkdir -p "$dst"
cp -L "$WORK/dest/usr/lib/libdux-qt-base.so.0" "$dst/libdux-qt-base.so.0"
echo "qtbase: staged $dst/libdux-qt-base.so.0"
