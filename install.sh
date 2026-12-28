#!/bin/sh
set -eu
root=$(CDPATH= cd "$(dirname "$0")" && pwd)
prefix=${PREFIX:-"$HOME/.local"}
case "$prefix" in /*) ;; *) echo "PREFIX must be absolute" >&2; exit 1;; esac
compiler=$(command -v "${MOIL:-moil}") || { echo "Install Moil first" >&2; exit 1; }
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler";; esac
mkdir -p "$prefix/bin" "$prefix/libexec/mpkg"
work=$(mktemp -d "$prefix/libexec/mpkg/.install.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
cd "$root"
"$compiler" build Main.moi --native -o "$work/client"
test -s "$work/client"
"$compiler" build native-install/Main.moi --native -o "$work/native-install"
test -s "$work/native-install"
chmod 755 "$work/native-install"
chmod 755 "$work/client"
install -m 755 mpkg.sh "$work/mpkg"
mv -f "$work/client" "$prefix/libexec/mpkg/client"
mv -f "$work/native-install" "$prefix/libexec/mpkg/native-install"
mv -f "$work/mpkg" "$prefix/bin/mpkg"
printf 'Installed mpkg. Add %s/bin to PATH.\n' "$prefix"
