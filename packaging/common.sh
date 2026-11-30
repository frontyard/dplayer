# Shared helpers for the package build scripts. Source, don't execute:
#   . "$(dirname "$0")/common.sh"; resolve_version
#
# Sets PKGVER (deb/arch version), RPMVER/RPMREL (rpm Version/Release) and
# DESC (raw git describe) from the closest git tag, falling back to a
# 0.0.0 snapshot version on untagged trees.
resolve_version() {
    DESC=$(git describe --tags --always --dirty 2>/dev/null || true)
    DESC=${DESC#v}
    case "$DESC" in
    ""|dev)
        DESC=0.0.0
        PKGVER=0.0.0
        RPMVER=0.0.0
        RPMREL=1
        ;;
    *-*)
        # Post-tag snapshot: "1.2-3-gabc" -> "1.2.3.gabc" (sorts after the
        # tag). Dot-separated works for deb, rpm and pacman alike.
        PKGVER=$(printf '%s' "$DESC" | tr '-' '.')
        RPMVER=$PKGVER
        RPMREL=0.1
        ;;
    *)
        PKGVER=$DESC
        RPMVER=$DESC
        RPMREL=1
        ;;
    esac
    export PKGVER RPMVER RPMREL DESC
}

# make_src_tarball <out.tar.gz> <dirname>
# Packs the whole checkout (incl. the dux-qml-common submodule working tree)
# as a pristine source tarball that unpacks into <dirname>/.
make_src_tarball() {
    # The transform anchors on "./" because it also rewrites symlink targets —
    # "^." alone would mangle "../dux-qml-common/DCommon" into a dangling link.
    tar --exclude-vcs \
        --exclude='./build' \
        --exclude='./.history' \
        --exclude='./core/bin' \
        --exclude='./core/internal/shellembed/dist' \
        --exclude='./qml-plugin/build' \
        --transform "s,^\./,$2/," \
        -czf "$1" -C . .
}
