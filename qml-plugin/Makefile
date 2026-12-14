# Builds the DuxVideo QML extension plugin (MpvItem) as
#   build/qml/DuxVideo/libdvideo.so + qmldir
#
# Qt6 headers/libs come from pkg-config when real qt6 declarative dev
# packages are installed (qt6-declarative-dev / qt6-qtdeclarative-devel /
# qt6-declarative). Without them the build falls back to an extracted
# qt6-declarative-dev tree (apt download qt6-declarative-dev && dpkg -x ...)
# pointed at by QT6DEV, plus link-name shims for the missing dev .so symlinks.

PKG_CONFIG ?= pkg-config

ifneq ($(MAKECMDGOALS),clean)
ifneq ($(shell $(PKG_CONFIG) --exists mpv && echo yes),yes)
$(error libmpv dev files not found: install mpv-devel (Fedora), libmpv-dev (Debian/Ubuntu) or mpv (Arch))
endif
MPV_CFLAGS := $(shell $(PKG_CONFIG) --cflags mpv)
MPV_LIBS := $(shell $(PKG_CONFIG) --libs mpv)
endif

BUILD := build
QML_OUT := $(BUILD)/qml/DuxVideo
LINKDIR := $(BUILD)/qtlinks

HAVE_QTQML_PC := $(shell $(PKG_CONFIG) --exists Qt6Quick Qt6Qml && echo yes)

ifeq ($(HAVE_QTQML_PC),yes)
# ---- system dev packages -------------------------------------------------
QT_CFLAGS := $(shell $(PKG_CONFIG) --cflags Qt6Core Qt6Gui Qt6OpenGL Qt6Quick Qt6Qml)
QT_LIBS := $(shell $(PKG_CONFIG) --libs Qt6Core Qt6Gui Qt6OpenGL Qt6Quick Qt6Qml)
QT6_HOST_BINS := $(shell $(PKG_CONFIG) --variable=host_bins Qt6Core)
QT6_LIBEXEC := $(shell $(PKG_CONFIG) --variable=libexecdir Qt6Core)
MOC ?= $(or $(wildcard $(QT6_HOST_BINS)/moc),$(wildcard $(QT6_LIBEXEC)/moc),moc)
INCLUDES := -I$(BUILD) $(filter -I%,$(QT_CFLAGS))
LIBS := $(QT_LIBS) $(MPV_LIBS)
LINK_DEPS :=
else
# ---- extracted qt6-declarative-dev tree ----------------------------------
QT6DEV ?= ../third_party/qt6-declarative
QT_SYS_INC ?= /usr/include/x86_64-linux-gnu/qt6
QT_SYS_LIB ?= $(shell $(PKG_CONFIG) --variable=libdir Qt6Core)
MOC ?= /usr/lib/qt6/libexec/moc
QT_CFLAGS := $(shell $(PKG_CONFIG) --cflags Qt6Core Qt6Gui Qt6OpenGL)
INCLUDES := -I$(QT_SYS_INC) \
            -I$(QT6DEV)/usr/include/x86_64-linux-gnu/qt6 \
            -I$(QT6DEV)/usr/include/x86_64-linux-gnu/qt6/QtQml \
            -I$(QT6DEV)/usr/include/x86_64-linux-gnu/qt6/QtQuick \
            -I$(BUILD)
LIBS := -L$(LINKDIR) -lQt6Quick -lQt6Qml \
        $(shell $(PKG_CONFIG) --libs Qt6Core Qt6Gui Qt6OpenGL) $(MPV_LIBS)
LINK_DEPS := $(LINKDIR)/libQt6Quick.so $(LINKDIR)/libQt6Qml.so
endif

CXXFLAGS ?= -O2
CXXFLAGS += -std=c++17 -fPIC -Wall -Wextra -fno-exceptions
CXXFLAGS += $(INCLUDES) $(QT_CFLAGS) $(MPV_CFLAGS)

OBJS := $(BUILD)/mpvitem.o $(BUILD)/duxvideoplugin.o $(BUILD)/moc_mpvitem.o

all: $(QML_OUT)/libdvideo.so $(QML_OUT)/qmldir

# Link-name shims for libraries whose .so symlink only exists in the dev
# package (kept dangling in the extracted tree); point them at the runtime .so.6.
$(LINKDIR)/lib%.so:
	@mkdir -p $(LINKDIR)
	@ln -sfn $(QT_SYS_LIB)/lib$*.so.6 $@

$(BUILD):
	@mkdir -p $(BUILD)

$(QML_OUT):
	@mkdir -p $(QML_OUT)

$(BUILD)/mpvitem.o: mpvitem.cpp mpvitem.h | $(BUILD)
	$(CXX) $(CXXFLAGS) -c $< -o $@

$(BUILD)/moc_mpvitem.cpp: mpvitem.h | $(BUILD)
	$(MOC) $(INCLUDES) $< -o $@

$(BUILD)/moc_mpvitem.o: $(BUILD)/moc_mpvitem.cpp | $(BUILD)
	$(CXX) $(CXXFLAGS) -c $< -o $@

$(BUILD)/duxvideoplugin.moc: duxvideoplugin.cpp | $(BUILD)
	$(MOC) $(INCLUDES) $< -o $@

$(BUILD)/duxvideoplugin.o: duxvideoplugin.cpp mpvitem.h $(BUILD)/duxvideoplugin.moc | $(BUILD)
	$(CXX) $(CXXFLAGS) -c $< -o $@

$(QML_OUT)/libdvideo.so: $(OBJS) $(LINK_DEPS) | $(QML_OUT)
	$(CXX) -shared $(OBJS) $(LIBS) -o $@

$(QML_OUT)/qmldir: qmldir | $(QML_OUT)
	cp qmldir $@

install: all
	install -D -m 755 $(QML_OUT)/libdvideo.so $(DESTDIR)$(PREFIX)/lib/dvideo/qml/DuxVideo/libdvideo.so
	install -D -m 644 $(QML_OUT)/qmldir $(DESTDIR)$(PREFIX)/lib/dvideo/qml/DuxVideo/qmldir

clean:
	rm -rf $(BUILD)

.PHONY: all install clean
