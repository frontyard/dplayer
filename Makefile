PREFIX ?= /usr/local
DESTDIR ?=
BINDIR := $(PREFIX)/bin
LIBDIR ?= $(PREFIX)/lib/dplayer
DATADIR := $(PREFIX)/share

VERSION ?= $(shell cat .pkgversion 2>/dev/null || git describe --tags --always --dirty 2>/dev/null || echo dev)
LDFLAGS := -X main.Version=$(VERSION)

.PHONY: all build plugin release shell-embed install uninstall clean \
	package-deb package-rpm package-arch

all: build plugin

# Fast dev build: no embedded UI, run with `dplayer -c quickshell run`.
# -buildvcs=false: version comes via -X, and package builds run from
# extracted tarballs inside this tree where VCS stamping fails anyway.
build:
	cd core && go build -buildvcs=false -ldflags '$(LDFLAGS)' -o bin/dplayer ./cmd/dplayer

plugin:
	$(MAKE) -C qml-plugin

# Copy the QML tree into the embed dir. cp -L dereferences the DCommon
# symlink into real files because go:embed rejects symlinks.
shell-embed:
	rm -rf core/internal/shellembed/dist
	mkdir -p core/internal/shellembed/dist
	cp -aL quickshell/. core/internal/shellembed/dist/

release: shell-embed
	cd core && go build -buildvcs=false -tags withshell -ldflags '$(LDFLAGS)' -o bin/dplayer ./cmd/dplayer

install: release plugin
	install -Dm755 core/bin/dplayer '$(DESTDIR)$(BINDIR)/dplayer'
	install -d '$(DESTDIR)$(LIBDIR)/qml/DuxPlayer'
	install -m755 qml-plugin/build/qml/DuxPlayer/libdplayer.so '$(DESTDIR)$(LIBDIR)/qml/DuxPlayer/'
	install -m644 qml-plugin/qmldir '$(DESTDIR)$(LIBDIR)/qml/DuxPlayer/'
	install -Dm644 assets/co.frontyard.dplayer.desktop '$(DESTDIR)$(DATADIR)/applications/co.frontyard.dplayer.desktop'
	install -Dm644 assets/icon.svg '$(DESTDIR)$(DATADIR)/icons/hicolor/scalable/apps/co.frontyard.dplayer.svg'
	install -Dm644 assets/systray.svg '$(DESTDIR)$(DATADIR)/dplayer/icons/systray.svg'
	install -Dm644 assets/co.frontyard.dplayer.metainfo.xml '$(DESTDIR)$(DATADIR)/metainfo/co.frontyard.dplayer.metainfo.xml'
	install -Dm644 assets/niri.kdl '$(DESTDIR)$(DATADIR)/dplayer/niri.kdl'
	install -Dm644 assets/dplayer-servicemenu.desktop '$(DESTDIR)$(DATADIR)/kio/servicemenus/dplayer.desktop'
	install -d '$(DESTDIR)$(DATADIR)/dbus-1/services'
	sed 's|@BINDIR@|$(BINDIR)|' assets/org.mpris.MediaPlayer2.dplayer.service > '$(DESTDIR)$(DATADIR)/dbus-1/services/org.mpris.MediaPlayer2.dplayer.service'

uninstall:
	rm -f '$(DESTDIR)$(BINDIR)/dplayer'
	rm -rf '$(DESTDIR)$(LIBDIR)'
	rm -f '$(DESTDIR)$(DATADIR)/applications/co.frontyard.dplayer.desktop'
	rm -f '$(DESTDIR)$(DATADIR)/icons/hicolor/scalable/apps/co.frontyard.dplayer.svg'
	rm -f '$(DESTDIR)$(DATADIR)/dplayer/icons/systray.svg'
	rm -f '$(DESTDIR)$(DATADIR)/metainfo/co.frontyard.dplayer.metainfo.xml'
	rm -f '$(DESTDIR)$(DATADIR)/dplayer/niri.kdl'
	rm -f '$(DESTDIR)$(DATADIR)/kio/servicemenus/dplayer.desktop'
	rm -f '$(DESTDIR)$(DATADIR)/dbus-1/services/org.mpris.MediaPlayer2.dplayer.service'

# Distro packages (artifacts land in ./build). Each needs its native
# toolchain: dpkg-deb + dpkg-shlibdeps, rpmbuild, makepkg respectively.
package-deb:
	sh packaging/build-deb.sh

package-rpm:
	sh packaging/build-rpm.sh

package-arch:
	sh packaging/build-arch.sh

clean:
	rm -rf core/bin core/internal/shellembed/dist build
	$(MAKE) -C qml-plugin clean
