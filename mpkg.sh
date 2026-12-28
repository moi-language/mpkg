#!/bin/sh
set -eu
home=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
if [ "${1:-}" = install ] && [ "${2:-}" = --native ]; then
    if [ -z "${MOI_FOREIGN:-}" ]; then
        if [ -x "$home/bin/moi-foreign" ]; then MOI_FOREIGN="$home/bin/moi-foreign"
        else MOI_FOREIGN=$(command -v moi-foreign || true); fi
        export MOI_FOREIGN
    fi
    exec "$home/libexec/mpkg/native-install" "$@"
fi
MOIL=$(command -v "${MOIL:-moil}") || { echo "mpkg: moil is required" >&2; exit 1; }
case "$MOIL" in /*) ;; *) MOIL="$PWD/$MOIL" ;; esac
export MOIL
export MPKG_PROXY=https://mpkg.aggitech.com
export MOIL_REGISTRY="$MPKG_PROXY"
client="$home/libexec/mpkg/client"
unset MPKG_RUN_IMAGE
case "${1:-}" in
    install)
        [ "$#" -eq 2 ] || { echo 'usage: mpkg install <library.mon>' >&2; exit 2; }
        mkdir -p libs "${HOME:?}/.moilang/mlbc"
        mkdir libs/.mpkg-install || { echo 'mpkg: installation already in progress' >&2; exit 1; }
        trap 'rm -f libs/.mpkg-install/mon.lock; rmdir libs/.mpkg-install' EXIT
        "$client" "$@"
        mv -f libs/.mpkg-install/mon.lock libs/mon.lock ;;
    run)
        work=$(mktemp -d)
        trap 'rm -rf "$work"' EXIT
        MPKG_RUN_IMAGE="$work/app.mlbc" "$client" "$@" ;;
    *) exec "$client" "$@" ;;
esac
