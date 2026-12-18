#!/bin/sh
# Build libdux-qt-runtime.so.0 (Quickshell runtime as a shared library, forked
# at duxlabs-dev/dux-qt-runtime) and stage it where the daemon's qtruntime
# locator probes: <exe>/../lib/<exename>/libdux-qt-runtime.so.0 — i.e.
# /usr/lib/dvideo/ for packaged installs. The 'lib' dir is literal on
# every distro (the locator does not know lib64).
#
#   QTRUNTIME_VERSION=v0.4.85 packaging/build-qtruntime.sh <staging-root>
#
# Results in <staging>/usr/lib/dvideo/libdux-qt-runtime.so.0 (real file —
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

QTRUNTIME_VERSION=${QTRUNTIME_VERSION:-v0.4.85}
STAGING=${1:?usage: build-qtruntime.sh <staging-root>}
mkdir -p "$STAGING"
STAGING=$(CDPATH='' cd -- "$STAGING" && pwd)
WORK=${QTRUNTIME_WORKDIR:-$(mktemp -d)}
trap '[ -n "${QTRUNTIME_WORKDIR:-}" ] || rm -rf "$WORK"' EXIT

echo "qtruntime: building dux-qt-runtime $QTRUNTIME_VERSION"
src="$WORK/src"
git clone --depth 1 --branch "$QTRUNTIME_VERSION" \
    https://github.com/duxlabs-dev/dux-qt-runtime "$src"

# VENDOR_CPPTRACE: cpptrace is only packaged on some distros; vendoring
# keeps the build uniform and links it statically into the crash handler.
# The SERVICE_*/BLUETOOTH/NETWORK/X11/I3 features are off — dvideo's QML
# imports only Quickshell/.Wayland/.Io/.Widgets and the daemon does its own
# MPRIS/tray — so the library stays free of polkit/pipewire/pam/xcb/DBus
# runtime deps. Everything the wayland UI needs (incl. screencopy and
# dmabuf render control → gbm/egl/vulkan-headers) stays on.
cmake -S "$src" -B "$WORK/build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DGIT_REVISION="$QTRUNTIME_VERSION" \
    -DCMAKE_INSTALL_PREFIX=/usr \
    -DCMAKE_INSTALL_LIBDIR=lib \
    -DDISTRIBUTOR="dvideo package" \
    -DVENDOR_CPPTRACE=ON \
    -DWAYLAND_RENDER_CONTROL=ON \
    -DX11=OFF -DI3=OFF \
    -DBLUETOOTH=OFF -DNETWORK=OFF \
    -DSERVICE_STATUS_NOTIFIER=OFF -DSERVICE_PIPEWIRE=OFF -DSERVICE_MPRIS=OFF \
    -DSERVICE_PAM=OFF -DSERVICE_POLKIT=OFF -DSERVICE_GREETD=OFF \
    -DSERVICE_UPOWER=OFF -DSERVICE_NOTIFICATIONS=OFF
cmake --build "$WORK/build"
DESTDIR="$WORK/dest" cmake --install "$WORK/build" >/dev/null

# cmake --install lands versioned .so + symlinks under <prefix>/lib; ship
# the dereferenced real file under the name the locator dlopens. The
# share/dux-qt-runtime/qml tree it also installs is qmllint/qmlls type
# info never loaded at runtime, so it is not staged.
dst="$STAGING/usr/lib/dvideo"
mkdir -p "$dst"
cp -L "$WORK/dest/usr/lib/libdux-qt-runtime.so.0" "$dst/libdux-qt-runtime.so.0"
echo "qtruntime: staged $dst/libdux-qt-runtime.so.0"
