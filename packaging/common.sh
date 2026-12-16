# Shared helpers for the package build scripts. Source, don't execute:
#   . "$(dirname "$0")/common.sh"; resolve_version
#
# Sets PKGVER (deb/arch version), RPMVER/RPMREL (rpm Version/Release) and
# DESC (raw git describe) from the closest git tag. Source tarballs carry the
# resolved DESC in .pkgversion and the source commit in .pkgcommit so builds
# outside a git checkout — or nested inside another repo — produce the same metadata.
resolve_version() {
    if [ -f .pkgversion ]; then
        DESC=$(cat .pkgversion)
    else
        DESC=$(git describe --tags --always --dirty 2>/dev/null || true)
        if [ -n "$DESC" ] && ! git describe --tags >/dev/null 2>&1; then
            # no tags reachable: --always yields a bare sha — anchor it at 0.0.0
            DESC="0.0.0-g$DESC"
        fi
    fi
    DESC=${DESC#v}
    case "$DESC" in
    "")
        DESC=0.0.0
        PKGVER=0.0.0
        ;;
    *-*)
        # Post-tag snapshot: "1.2-3-gabc" -> "1.2.3.gabc" (sorts after the
        # tag). Dot-separated works for deb, rpm and pacman alike.
        PKGVER=$(printf '%s' "$DESC" | tr '-' '.')
        ;;
    *)
        PKGVER=$DESC
        ;;
    esac
    RPMVER=$PKGVER
    RPMREL=1
    export PKGVER RPMVER RPMREL DESC
}

# make_src_tarball <out.tar.gz> <dirname>
# Packs the whole checkout (incl. the dux-qml-common submodule working tree)
# as a pristine source tarball that unpacks into <dirname>/.
make_src_tarball() {
    vdir=$(mktemp -d)
    printf '%s\n' "$DESC" > "$vdir/.pkgversion"
    if [ -f .pkgcommit ]; then
        cp .pkgcommit "$vdir/.pkgcommit"
    elif ! git rev-parse --short=8 HEAD 2>/dev/null > "$vdir/.pkgcommit"; then
        printf 'unknown\n' > "$vdir/.pkgcommit"
    fi
    # The transform anchors on "./" because it also rewrites symlink targets —
    # "^." alone would mangle "../dux-qml-common/DCommon" into a dangling link.
    tar --exclude-vcs \
        --exclude='./build' \
        --exclude='./.history' \
        --exclude='./core/bin' \
        --exclude='./core/internal/shellembed/dist' \
        --exclude='./qml-plugin/build' \
        --transform "s,^\./,$2/," \
        -czf "$1" -C . . -C "$vdir" ./.pkgversion ./.pkgcommit || rc=$?
    rm -rf "$vdir"
    return "${rc:-0}"
}
