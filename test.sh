#!/bin/sh
# Provide separate working directories and run the consumer with Moil alone.
set -eu
cli=$(command -v "$1")
case "$cli" in /*|?:/*) ;; *) cli="$PWD/$cli" ;; esac
client=$2
root=$PWD
mode=${3:-vm}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/app/registry" "$work/projects/member/src"
contract() {
    if [ "$mode" = native ]; then "$root/build/$1"
    else "$cli" "$root/$1-test.mlbc" run; fi
}
mpkg() {
    if [ "$mode" = native ]; then MOIL="$cli" "$client" "$@"
    else "$cli" "$client" run "$@"; fi
}
cd "$work/app"
export MOIL_REGISTRY=registry
contract client
unset MOIL_REGISTRY
mpkg fetch --offline --locked
mpkg metadata --format-version 1 --locked --offline >metadata.yaml
grep -Fq 'id: "demo.base"' metadata.yaml
grep -Fq 'name: "Extra"' metadata.yaml
"$cli" check Main.moi
"$cli" build Main.moi -o first.mlbc
"$cli" build Main.moi -o second.mlbc
cmp first.mlbc second.mlbc
status=0
# The Windows SDK requires managed sources to be built before VM execution.
"$cli" first.mlbc run || status=$?
test "$status" = 42
cd "$work/projects"
contract project >projects.raw
tr -d '\r' <projects.raw >projects.out
grep -Fxq '  - - "build"' projects.out
grep -Fxq '    - "--opt"' projects.out
grep -Fxq '    - "speed"' projects.out
grep -Fxq '    - "member/src/Main.moi"' projects.out
grep -Fxq '    - "two words"' projects.out
grep -Fq 'manifest: "mpkg.yaml"' projects.out
mpkg check --locked --offline --plan >plan.yaml
cat >expected.yaml <<'YAML'
formatVersion: 1
commands:
  - - "check"
    - "Main.moi"
  - - "check"
    - "member/src/Main.moi"
YAML
tr -d '\r' <plan.yaml | cmp expected.yaml -
if [ "$mode" = native ]; then
    mpkg check --locked --offline
    mpkg build --release
    status=0
    MPKG_RUN_IMAGE="$work/other.mlbc" mpkg run --package other || status=$?
    test "$status" = 42
fi
mkdir "$work/yaml"
cd "$work/yaml"
export MOIL_REGISTRY="$work/app/registry"
mpkg init sample
mpkg publish demo.base 1.2.0 ../app/Values.moi
mpkg publish demo.base 1.10.0 ../app/Values.moi
mpkg publish demo.base 2.0.0 ../app/Values.moi
mpkg withdraw demo.base 2.0.0
mpkg schema --registry > suggestions.json
grep -Fq '"demo.base":{' suggestions.json
grep -Fq '"default":"^1.10.0"' suggestions.json
grep -Fq 'yaml-language-server: $schema=./mpkg.schema.json' mpkg.yaml
printf 'properties:\n  author: "Demo Team"\n' >>mpkg.yaml
mpkg add demo.base
grep -Fq '  author: "Demo Team"' mpkg.yaml
grep -Fq '# author = Demo Team' moislang.properties
grep -Fq '  demo.base: "^1.10.0"' mpkg.yaml
grep -Fq 'demo.base 1.10.0 Values ' mod.lock
mpkg fetch --locked --offline
# Exercise the installed POSIX adapter with the same client as the suite.
mkdir -p "$work/prefix/bin" "$work/prefix/libexec/mpkg"
cp "$root/mpkg.sh" "$work/prefix/bin/mpkg"
cat >"$work/prefix/libexec/mpkg/client" <<'END'
#!/bin/sh
export MOIL_REGISTRY="$TEST_REGISTRY"
if [ "$TEST_MODE" = native ]; then exec "$TEST_CLIENT" "$@"; fi
exec "$MOIL" "$TEST_CLIENT" run "$@"
END
chmod +x "$work/prefix/libexec/mpkg/client"
(
    export TEST_REGISTRY="$MOIL_REGISTRY" MOIL="$cli" TEST_CLIENT="$client" TEST_MODE="$mode"
    driver="$work/prefix/bin/mpkg"
    sh "$driver" add demo.base
    stem=".moil-$(awk '{print $4}' mod.lock)-Values"
    "$cli" mon inspect "libs/$stem.mon" | tr -d '\r' | grep -Fxq 'demo.base.Values'
    printf 'broken' >"libs/$stem.mon"
    sh "$driver" fetch --locked --offline
    "$cli" mon inspect "libs/$stem.mon" | tr -d '\r' | grep -Fxq 'demo.base.Values'
    cmp "$stem.moipkg" ../app/Values.moi
)
mkdir "$work/restore" "$work/mirror"
cp mod.lock mod.deps moislang.properties "$work/restore/"
(
    cd "$work/restore"
    export MPKG_VM_MIRROR="$work/mirror"
    unset MOIL_REGISTRY
    if mpkg fetch --locked --offline; then exit 1; fi
    test ! -e "$MPKG_VM_MIRROR/request"
    if mpkg fetch --locked; then exit 1; fi
    key=$(cat "$MPKG_VM_MIRROR/request")
    test "$key" = ".moil-$(awk '{print $4}' mod.lock)-Values.moipkg"
    printf '%s\n%s' 'https://raw.githubusercontent.com/moislang/demo.base/v1.10.0/Values.moi' \
        'https://raw.githubusercontent.com/moislang/demo.base/HEAD/Values.moi' | cmp - "$MPKG_VM_MIRROR/recovery"
    printf 'corrupt' >"$MPKG_VM_MIRROR/$key"
    if mpkg fetch --locked; then exit 1; fi
    test ! -e "$key"
    cp "$work/app/Values.moi" "$MPKG_VM_MIRROR/$key"
    mpkg fetch --locked
    mpkg fetch --locked --offline
)
mpkg publish
grep -Fq 'sample 0.1.0 Main ' "$MOIL_REGISTRY/index"
cp mpkg.yaml saved
if mpkg add missing; then exit 1; fi
cmp saved mpkg.yaml
printf '  demo.base: "1.0.0"\n' >>mpkg.yaml
if mpkg fetch; then exit 1; fi
sed 's/\^1\.10\.0/1.0.0/' saved >mpkg.yaml
if mpkg fetch --locked; then exit 1; fi
mpkg update
grep -Fq 'demo.base 1.0.0 Values ' mod.lock
mkdir "$work/conflict"
cd "$work/conflict"
printf 'formatVersion: 1\nrootPackage: app\ndependencies:\n  demo.base: "^1.0.0"\n' >mpkg.yaml
printf 'other 1.0.0\n' >mod.deps
if mpkg fetch; then exit 1; fi
grep -Fxq 'other 1.0.0' mod.deps
echo 'mpkg contracts passed'
