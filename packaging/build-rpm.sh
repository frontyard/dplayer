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

TARBALL="dvideo-$RPMVER.tar.gz"
make_src_tarball "$TOP/SOURCES/$TARBALL" "dvideo-$RPMVER"
sed "s/@CHANGELOG_DATE@/$(date '+%a %b %d %Y')/" \
    packaging/dvideo.spec > "$TOP/SPECS/dvideo.spec"

rpmbuild -bb \
    --define "_topdir $TOP" \
    --define "dvideo_version $RPMVER" \
    --define "dvideo_release $RPMREL" \
    "$TOP/SPECS/dvideo.spec"

find "$TOP/RPMS" -name '*.rpm' -exec cp -v {} build/ \;
