#!/bin/sh
set -eu
home=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
MOIL=$(command -v "${MOIL:-moil}") || { echo "mpkg: moil is required" >&2; exit 1; }
case "$MOIL" in /*|?:/*) ;; *) MOIL="$PWD/$MOIL" ;; esac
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
        mv -f libs/.mpkg-install/mon.lock libs/mon.lock; exit 0 ;;
    run)
        work=$(mktemp -d)
        trap 'rm -rf "$work"' EXIT
        MPKG_RUN_IMAGE="$work/app.mlbc" "$client" "$@"; exit 0 ;;
    add|update|fetch) ;;
    *) exec "$client" "$@" ;;
esac

"$client" "$@"
[ -s mod.lock ] || exit 0
[ ! -L libs ] || { echo "mpkg: invalid libs link" >&2; exit 1; }
mkdir -p libs
stage=$(mktemp -d libs/.mpkg.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
# Retain the original export name for the compiler's MON dictionary.
awk '{
    n=split($3,names,",")
    if (NF == 0) next
    if ($1 !~ /^[A-Za-z_][A-Za-z0-9_.]*$/ || split($4,hashes,",") != n) exit 1
    for (i=1;i<=n;i++) {
        if (length(hashes[i])!=64 || hashes[i]!~/^[a-f0-9]+$/ ||
            length(names[i])>96 || names[i]!~/^[A-Za-z_][A-Za-z0-9_]*$/) exit 1
        print $1,hashes[i],names[i]
    }
}' mod.lock >"$stage/exports"
while read -r package hash symbol; do
    stem=".moil-$hash-$symbol"
    src="$stage/$symbol.moi"
    dst="libs/$stem.mon"
    [ ! -d "$dst" ] && [ ! -L "$dst" ] || exit 1
    cp "$stem.moipkg" "$src"
    if command -v sha256sum >/dev/null; then digest=$(sha256sum <"$src")
    else digest=$(shasum -a 256 <"$src"); fi
    [ "${digest%% *}" = "$hash" ] || exit 1
    "$MOIL" mon pack "$package" "$src" -o "$stage/library.mon" >/dev/null
    unit=$("$MOIL" mon inspect "$stage/library.mon")
    [ "$(printf '%s' "$unit" | tr -d '\r')" = "$package.$symbol" ] || exit 1
    mv -f "$stage/library.mon" "$dst"
done <"$stage/exports"
