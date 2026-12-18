# Version/release are injected by build-rpm.sh via
#   --define "dvideo_version X" --define "dvideo_release Y"
Name:           dvideo
Version:        %{dvideo_version}
Release:        %{dvideo_release}%{?dist}
Summary:        mpv-based media player with a Quickshell UI

License:        MIT AND LGPL-3.0-only AND LGPL-2.1-only AND Apache-2.0 AND OFL-1.1 AND BSD-2-Clause AND BSD-3-Clause AND HPND-sell-variant
URL:            https://github.com/frontyard/dvideo
Source0:        dvideo-%{dvideo_version}.tar.gz

# go 1.27 is pulled by GOTOOLCHAIN=auto at build time (network required);
# any distro golang >= 1.21 bootstraps the switch.
BuildRequires:  golang >= 1.21
BuildRequires:  gcc-c++ make git pkgconf-pkg-config
BuildRequires:  qt6-qtbase-devel qt6-qtdeclarative-devel mpv-devel
# libdux-qt-runtime (bundled Quickshell runtime) build deps
BuildRequires:  cmake ninja-build
BuildRequires:  qt6-qtbase-private-devel qt6-qtdeclarative-private-devel
BuildRequires:  qt6-qtwayland-devel
BuildRequires:  qt6-qtshadertools-devel spirv-tools cli11-devel libunwind-devel
BuildRequires:  libdrm-devel libxkbcommon-devel wayland-devel wayland-protocols-devel
BuildRequires:  mesa-libgbm-devel mesa-libEGL-devel vulkan-headers
# Subtitle extraction shells out to the ffmpeg CLI. Use the file dependency:
# Fedora's ffmpeg-free and RPM Fusion's full ffmpeg both provide it.
Requires:       /usr/bin/ffmpeg
# SVG icons/images render only with the qt6-svg plugin (dlopen'd at
# runtime, so shlibdeps can't see it) — weak dep, safe to drop.
Recommends:     qt6-qtsvg


%description
Dux Video is a lightweight audio/video player built on libmpv with a
Quickshell/QML interface in the DMS design language, with MPRIS support.
The Quickshell runtime is bundled — no external qs needed.

%prep
%setup -q -n dvideo-%{dvideo_version}

%build
export GOTOOLCHAIN=auto
make %{?_smp_mflags} release plugin VERSION=%{dvideo_version}
# bundled Quickshell runtime — clones+builds dux-qt-runtime (network needed)
packaging/build-qtruntime.sh %{_builddir}/qtruntime-root

%install
make install DESTDIR=%{buildroot} PREFIX=%{_prefix} LIBDIR=%{_libdir}/dvideo VERSION=%{dvideo_version}
install -Dm644 LICENSE %{buildroot}%{_licensedir}/dvideo/LICENSE
install -Dm644 THIRD_PARTY_LICENSES.md %{buildroot}%{_licensedir}/dvideo/THIRD_PARTY_LICENSES.md
install -dm755 %{buildroot}%{_licensedir}/dvideo/licenses
install -m644 licenses/*.txt %{buildroot}%{_licensedir}/dvideo/licenses/
# qtruntime locator probes <exe>/../lib/<exe> literally — /usr/lib/dvideo
# on every distro, NOT %{_libdir}
mkdir -p %{buildroot}%{_prefix}/lib/dvideo
cp -a %{_builddir}/qtruntime-root/usr/lib/dvideo/. %{buildroot}%{_prefix}/lib/dvideo/

%files
%dir %{_licensedir}/dvideo
%license %{_licensedir}/dvideo/LICENSE
%license %{_licensedir}/dvideo/THIRD_PARTY_LICENSES.md
%dir %{_licensedir}/dvideo/licenses
%license %{_licensedir}/dvideo/licenses/*.txt
%{_bindir}/dvideo
%{_libdir}/dvideo/
%{_prefix}/lib/dvideo/
%{_datadir}/applications/dev.duxlabs.video.desktop
%{_datadir}/icons/hicolor/scalable/apps/dev.duxlabs.video.svg
%{_datadir}/metainfo/dev.duxlabs.video.metainfo.xml
%{_datadir}/dvideo/niri.kdl
%{_datadir}/kio/servicemenus/dvideo.desktop
%{_datadir}/dbus-1/services/org.mpris.MediaPlayer2.dvideo.service

%changelog
* @CHANGELOG_DATE@ Dux Labs <noreply@duxlabs.dev> - %{dvideo_version}-%{dvideo_release}
- Automated package build.
