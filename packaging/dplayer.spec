# Version/release are injected by build-rpm.sh via
#   --define "dplayer_version X" --define "dplayer_release Y"
Name:           dplayer
Version:        %{dplayer_version}
Release:        %{dplayer_release}%{?dist}
Summary:        mpv-based media player with a Quickshell UI

License:        MIT AND LGPL-3.0-only AND LGPL-2.1-only AND Apache-2.0 AND OFL-1.1 AND BSD-2-Clause AND BSD-3-Clause AND HPND-sell-variant
URL:            https://github.com/frontyard/dplayer
Source0:        dplayer-%{dplayer_version}.tar.gz

# go 1.27 is pulled by GOTOOLCHAIN=auto at build time (network required);
# any distro golang >= 1.21 bootstraps the switch.
BuildRequires:  golang >= 1.21
BuildRequires:  gcc-c++ make git pkgconf-pkg-config
BuildRequires:  qt6-qtbase-devel qt6-qtdeclarative-devel mpv-devel
# libdux-qt-base (bundled Quickshell runtime) build deps
BuildRequires:  cmake ninja-build
BuildRequires:  qt6-qtbase-private-devel qt6-qtdeclarative-private-devel
BuildRequires:  qt6-qtwayland-devel
BuildRequires:  qt6-qtshadertools-devel spirv-tools cli11-devel libunwind-devel
BuildRequires:  libdrm-devel libxkbcommon-devel wayland-devel wayland-protocols-devel
BuildRequires:  mesa-libgbm-devel mesa-libEGL-devel vulkan-headers
# SVG icons/images render only with the qt6-svg plugin (dlopen'd at
# runtime, so shlibdeps can't see it) — weak dep, safe to drop.
Recommends:     qt6-qtsvg

%description
Dux Player is a lightweight audio/video player built on libmpv with a
Quickshell/QML interface in the DMS design language, with MPRIS support.
The Quickshell runtime is bundled — no external qs needed.

%prep
%setup -q -n dplayer-%{dplayer_version}

%build
export GOTOOLCHAIN=auto
make %{?_smp_mflags} release plugin VERSION=%{dplayer_version}
# bundled Quickshell runtime — clones+builds dux-qt-base (network needed)
packaging/build-qtbase.sh %{_builddir}/qtbase-root

%install
make install DESTDIR=%{buildroot} PREFIX=%{_prefix} LIBDIR=%{_libdir}/dplayer VERSION=%{dplayer_version}
install -Dm644 LICENSE %{buildroot}%{_licensedir}/dplayer/LICENSE
install -Dm644 THIRD_PARTY_LICENSES.md %{buildroot}%{_licensedir}/dplayer/THIRD_PARTY_LICENSES.md
install -dm755 %{buildroot}%{_licensedir}/dplayer/licenses
install -m644 licenses/*.txt %{buildroot}%{_licensedir}/dplayer/licenses/
# qtbase locator probes <exe>/../lib/<exe> literally — /usr/lib/dplayer on
# every distro, NOT %{_libdir}
mkdir -p %{buildroot}%{_prefix}/lib/dplayer
cp -a %{_builddir}/qtbase-root/usr/lib/dplayer/. %{buildroot}%{_prefix}/lib/dplayer/

%files
%dir %{_licensedir}/dplayer
%license %{_licensedir}/dplayer/LICENSE
%license %{_licensedir}/dplayer/THIRD_PARTY_LICENSES.md
%dir %{_licensedir}/dplayer/licenses
%license %{_licensedir}/dplayer/licenses/*.txt
%{_bindir}/dplayer
%{_libdir}/dplayer/
%{_prefix}/lib/dplayer/
%{_datadir}/applications/co.frontyard.dplayer.desktop
%{_datadir}/icons/hicolor/scalable/apps/co.frontyard.dplayer.svg
%{_datadir}/dplayer/icons/systray.svg
%{_datadir}/metainfo/co.frontyard.dplayer.metainfo.xml
%{_datadir}/dplayer/niri.kdl
%{_datadir}/kio/servicemenus/dplayer.desktop
%{_datadir}/dbus-1/services/org.mpris.MediaPlayer2.dplayer.service

%changelog
* @CHANGELOG_DATE@ Dux Labs <noreply@duxlabs.dev> - %{dplayer_version}-%{dplayer_release}
- Automated package build.
