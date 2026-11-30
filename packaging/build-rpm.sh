#!/bin/sh
# Build an .rpm with rpmbuild from a pristine source tarball (mirrors how a
# real release tarball build works: rpmbuild can't build out of a git tree).
set -eu
cd "$(dirname "$0")/.."
. ./packaging/common.sh

resolve_version
TOP=$PWD/build/rpm
rm -rf "$TOP"
mkdir -p "$TOP/BUILD" "$TOP/RPMS" "$TOP/SOURCES" "$TOP/SPECS" "$TOP/SRPMS" build

TARBALL="dplayer-$RPMVER.tar.gz"
make_src_tarball "$TOP/SOURCES/$TARBALL" "dplayer-$RPMVER"
sed "s/@CHANGELOG_DATE@/$(date '+%a %b %d %Y')/" \
    packaging/dplayer.spec > "$TOP/SPECS/dplayer.spec"

rpmbuild -bb \
    --define "_topdir $TOP" \
    --define "dplayer_version $RPMVER" \
    --define "dplayer_release $RPMREL" \
    "$TOP/SPECS/dplayer.spec"

find "$TOP/RPMS" -name '*.rpm' -exec cp -v {} build/ \;
