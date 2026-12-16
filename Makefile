PREFIX ?= /usr/local
DESTDIR ?=
BINDIR := $(PREFIX)/bin
LIBDIR ?= $(PREFIX)/lib/dvideo
DATADIR := $(PREFIX)/share

VERSION ?= $(shell cat .pkgversion 2>/dev/null || git describe --tags --always --dirty 2>/dev/null || echo dev)
COMMIT ?= $(shell cat .pkgcommit 2>/dev/null || git rev-parse --short=8 HEAD 2>/dev/null || echo unknown)
BUILD_TIME ?= $(shell date -u '+%Y-%m-%d_%H:%M:%S')
LDFLAGS := -X main.Version=$(VERSION) -X main.BuildTime=$(BUILD_TIME) -X main.Commit=$(COMMIT)

.PHONY: all dev build plugin release shell-embed shell-runtime check-build i18n-extract \
	install uninstall clean package-deb package-rpm package-arch test vet fmt

DCOMMON := dux-qml-common/DCommon

all: release plugin

dev: $(DCOMMON) build plugin

$(DCOMMON):
	git submodule update --init dux-qml-common

# Fast dev build: no embedded UI, run with `dvideo -c quickshell run`.
# -buildvcs=false: version comes via -X, and package builds run from
# extracted tarballs inside this tree where VCS stamping fails anyway.
build:
	cd core && CGO_ENABLED=0 go build -buildvcs=false -ldflags '$(LDFLAGS)' -o bin/dvideo ./cmd/dvideo

plugin:
	$(MAKE) -C qml-plugin

# Copy the QML tree into the embed dir. tar -h dereferences the DCommon
# symlink into real files because go:embed rejects symlinks. The .dankrev
# content hash lets shellfs skip re-hashing and verifying the extracted tree.
shell-embed: $(DCOMMON)
	rm -rf core/internal/shellembed/dist
	mkdir -p core/internal/shellembed/dist
	tar -C quickshell --exclude=.qmlls.ini -chf - . | tar -C core/internal/shellembed/dist -xf -
	rm -f core/internal/shellembed/dist/translations/extract_translations.py
	rm -rf core/internal/shellembed/dist/translations/__pycache__
	cd core/internal/shellembed/dist && \
		find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum | cut -c1-16 > .dankrev

release: shell-embed
	cd core && CGO_ENABLED=0 go build -buildvcs=false -tags withshell -ldflags '$(LDFLAGS)' -o bin/dvideo ./cmd/dvideo

test:
	cd core && CGO_ENABLED=0 go test ./...

vet:
	cd core && CGO_ENABLED=0 go vet -stdmethods=false ./...

fmt:
	cd core && gofmt -s -w .

# Dev runs use the fork runtime when libdux-qt-base.so.0 sits next to the
# binary (qtbase locator probes <exe>/../lib/dvideo); without it they fall
# back to upstream qs, where fork-only APIs like spring animations are dead.
# Re-run after system Qt upgrades — the lib links private Qt APIs.
shell-runtime:
	@if [ ! -f build/qtbase/usr/lib/dvideo/libdux-qt-base.so.0 ]; then \
		echo "shell-runtime: building dux-qt-base (slow; needs qt6 dev headers)"; \
		sh packaging/build-qtbase.sh build/qtbase; \
	fi
	mkdir -p core/lib/dvideo
	cp build/qtbase/usr/lib/dvideo/libdux-qt-base.so.0 core/lib/dvideo/libdux-qt-base.so.0

# Regenerates quickshell/translations/en.json (and template.json) from the I18n.tr() calls.
i18n-extract:
	@python3 quickshell/translations/extract_translations.py

check-build:
	@test -f core/bin/dvideo -a -f qml-plugin/build/qml/DuxVideo/libdvideo.so || \
		{ echo "nothing to install; run 'make' first"; exit 1; }

install: check-build
	install -Dm755 core/bin/dvideo '$(DESTDIR)$(BINDIR)/dvideo'
	install -d '$(DESTDIR)$(LIBDIR)/qml/DuxVideo'
	install -m755 qml-plugin/build/qml/DuxVideo/libdvideo.so '$(DESTDIR)$(LIBDIR)/qml/DuxVideo/'
	install -m644 qml-plugin/qmldir '$(DESTDIR)$(LIBDIR)/qml/DuxVideo/'
	install -Dm644 assets/dev.duxlabs.video.desktop '$(DESTDIR)$(DATADIR)/applications/dev.duxlabs.video.desktop'
	install -Dm644 assets/icon.svg '$(DESTDIR)$(DATADIR)/icons/hicolor/scalable/apps/dev.duxlabs.video.svg'
	install -Dm644 assets/dev.duxlabs.video.metainfo.xml '$(DESTDIR)$(DATADIR)/metainfo/dev.duxlabs.video.metainfo.xml'
	install -Dm644 assets/niri.kdl '$(DESTDIR)$(DATADIR)/dvideo/niri.kdl'
	install -Dm644 assets/dvideo-servicemenu.desktop '$(DESTDIR)$(DATADIR)/kio/servicemenus/dvideo.desktop'
	install -d '$(DESTDIR)$(DATADIR)/dbus-1/services'
	sed 's|@BINDIR@|$(BINDIR)|' assets/org.mpris.MediaPlayer2.dvideo.service > '$(DESTDIR)$(DATADIR)/dbus-1/services/org.mpris.MediaPlayer2.dvideo.service'

uninstall:
	rm -f '$(DESTDIR)$(BINDIR)/dvideo'
	rm -rf '$(DESTDIR)$(LIBDIR)'
	rm -f '$(DESTDIR)$(DATADIR)/applications/dev.duxlabs.video.desktop'
	rm -f '$(DESTDIR)$(DATADIR)/icons/hicolor/scalable/apps/dev.duxlabs.video.svg'
	rm -f '$(DESTDIR)$(DATADIR)/metainfo/dev.duxlabs.video.metainfo.xml'
	rm -f '$(DESTDIR)$(DATADIR)/dvideo/niri.kdl'
	rm -f '$(DESTDIR)$(DATADIR)/kio/servicemenus/dvideo.desktop'
	rm -f '$(DESTDIR)$(DATADIR)/dbus-1/services/org.mpris.MediaPlayer2.dvideo.service'

# Distro packages (artifacts land in ./build). Each needs its native
# toolchain: dpkg-deb + dpkg-shlibdeps, rpmbuild, makepkg respectively.
package-deb: $(DCOMMON)
	sh packaging/build-deb.sh

package-rpm: $(DCOMMON)
	sh packaging/build-rpm.sh

package-arch: $(DCOMMON)
	sh packaging/build-arch.sh

clean:
	rm -rf core/bin core/internal/shellembed/dist build
	$(MAKE) -C qml-plugin clean
