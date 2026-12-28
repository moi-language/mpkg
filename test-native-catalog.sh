#!/bin/sh
set -eu
root=$(CDPATH= cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
prefix="$work/SDK tools"
export PATH="$prefix/bin:$PATH"
mkdir -p "$prefix/bin" "$prefix/libexec/mpkg" "$work/app/vendor" "$work/temp"
install -m 755 "$root/mpkg.sh" "$prefix/bin/mpkg"
install -m 755 "$root/build/native-install" "$prefix/libexec/mpkg/native-install"
export TMPDIR="$work/temp"
cd "$work/app"
export MOI_FOREIGN="$work/record only"
cat >"$MOI_FOREIGN" <<'MOCK'
#!/bin/sh
set -eu
printf '%s\n' "$@" >called
shasum -a 256 "$4" | cut -c1-64
MOCK
chmod +x "$MOI_FOREIGN"
echo 'int value() { return 42; }' >vendor/test.c
cp vendor/test.c vendor/test.cpp
echo 'pub fn value() -> i32 { 42 }' >vendor/test.rs
remote=https://raw.githubusercontent.com/moislang/moil/41539199b698ffbdf7240b2a054c582c72dc2b80/benchmarks/audio/reference.c
hash=e1e91d54e5adafa93bad673861fe5232a5d536ff9c02074346d3dc83283306ce
{
    printf '# trusted entries\r\n\n'
    printf 'c\tzeta\tZeta\tvendor/test.c\n'
    printf 'c\talpha\tAlpha\tvendor/test.c\n'
    printf 'c\tunavailable\tMissing\tmissing.c\n'
    printf 'cpp\talpha\tOther\tvendor/test.cpp\n'
    printf 'rust\tremote\tOther\tvendor/test.rs\n'
    printf 'c\tref\tExample\t%s\t%s' "$remote" "$hash"
} >mpkg.native
mpkg complete --native c >matches
printf 'alpha\nref\nzeta\n' | cmp - matches
test "$(mpkg complete --native cpp a)" = alpha
test "$(mpkg complete --native rust re)" = remote
test -z "$(mpkg complete --native c X)"
test ! -e called
export root
bash -c 'source "$root/completions/mpkg.bash"; COMP_WORDS=(mpkg add --native c a); COMP_CWORD=4; _mpkg_native; [[ ${COMPREPLY[*]} == alpha ]]'
if command -v zsh >/dev/null; then
    zsh -f -c 'fpath=("$root/completions" $fpath); autoload -U _mpkg
        compadd() { [[ $1 == -- && $2 == alpha && $# == 2 ]]; }
        words=(mpkg add --native cpp a); CURRENT=5; PREFIX=a; _mpkg'
fi
if mpkg add --native c missing; then exit 1; fi
test ! -e called
mpkg add --native c alpha >/dev/null
printf 'install\nc\nAlpha\n./vendor/test.c\n.\n' | cmp - called
if test "${TEST_NATIVE_NETWORK:-0}" = 1; then
    # Verify transport and digest with a recording adapter only. Never
    # compile, link or run the remote fixture.
    test "$(mpkg add --native c ref)" = "$hash"
    rm called
    printf 'c\tref\tExample\t%s\t%064d\n' "$remote" 0 >mpkg.native
    if mpkg add --native c ref; then exit 1; fi
    test ! -e called
    echo 'PASS pinned download and rejected digest mismatch'
fi
test -z "$(ls -A "$TMPDIR")"
ln -s vendor/test.c link.c
printf 'c\tsymlink\tLink\tlink.c\n' >mpkg.native
if mpkg add --native c symlink; then exit 1; fi
for bad in 'alpha\tOther\tvendor/test.c' 'bad;name\tOther\tvendor/test.c' 'unsafe\tOther\t../test.c' 'unsafe\tOther\t/etc/source.c' 'unsafe\tOther\thttps://example.com/test.c' "unpinned\tOther\t$remote" "badhash\tOther\t$remote\tinvalid"; do
    printf 'c\talpha\tAlpha\tvendor/test.c\nc\t%b\n' "$bad" >mpkg.native
    if mpkg complete --native c >matches; then exit 1; fi
    test ! -s matches
done
test ! -e libs
echo 'PASS catalog, Bash, Zsh, prefix, sorted names, malformed inputs and symlinks'
