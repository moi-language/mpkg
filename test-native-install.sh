#!/bin/sh
set -eu
root=$(CDPATH= cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
prefix="$work/SDK tools"
mkdir -p "$prefix/bin" "$prefix/libexec/mpkg" "$work/app"
install -m 755 "$root/mpkg.sh" "$prefix/bin/mpkg"
install -m 755 "$root/build/native-install" "$prefix/libexec/mpkg/native-install"
mpkg="$prefix/bin/mpkg"
cd "$work/app"
export MOI_FOREIGN="$work/mock generator"
cat >"$MOI_FOREIGN" <<'MOCK'
#!/bin/sh
printf '%s\n' "$@" >args
exit "${MOCK_EXIT:-0}"
MOCK
chmod +x "$MOI_FOREIGN"
expect() {
    expected=$1
    shift
    code=0
    "$mpkg" install --native "$@" || code=$?
    test "$code" = "$expected"
}
expect 2
expect 2 python Demo src
expect 2 c Demo src project extra
expect 2 rust Demo '' .
(MOI_FOREIGN=relative; expect 2 c Demo src)
test ! -e args
source='a file; touch OOPS; $(touch OOPS)'
for lang in c cpp rust; do
    expect 0 "$lang" Demo "$source"
    printf '%s\n' install "$lang" Demo "$source" . | cmp - args
done
(export MOCK_EXIT=17; expect 17 c Demo "$source" "my project")
printf '%s\n' install c Demo "$source" 'my project' | cmp - args
cp "$MOI_FOREIGN" "$prefix/bin/moi-foreign"
(unset MOI_FOREIGN; expect 0 rust Demo "from sibling")
printf "%s\n" install rust Demo "from sibling" . | cmp - args
test ! -e OOPS
test ! -e libs
echo 'PASS native installation arguments, errors, exit code and MON isolation'
if test -n "${TEST_MOI_FOREIGN:-}"; then
    export MOI_FOREIGN="$TEST_MOI_FOREIGN"
    mkdir src
    printf 'root.package = sample\nsource.dir = src\n' >moislang.properties
    echo 'int add_values(int x, int y) { return x + y; }' >'api sample.c'
    echo 'int twice(int x) { return x * 2; }' >api.cpp
    echo 'pub fn answer() -> i32 { return 42; }' >api.rs
    expect 0 c MathApi 'api sample.c'
    expect 0 cpp DoubleApi api.cpp "$PWD"
    expect 0 rust AnswerApi api.rs
    printf "c\tmath\tMathApi\tmath.c\ncpp\tdouble\tDoubleApi\tapi.cpp\nrust\tanswer\tAnswerApi\tapi.rs\n" >mpkg.native
    cp "api sample.c" math.c
    "$mpkg" add --native c math
    "$mpkg" add --native cpp double "$PWD"
    "$mpkg" add --native rust answer
    grep -q 'public interface MathApiSdk' src/MathApi.moi
    cat >src/Main.moi <<'MOI'
package sample
import sample.MathApi
import sample.DoubleApi
import sample.AnswerApi
func viaInterface(api: MathApiSdk): int32 { return api.addValues(20, 22) }
func main(): int {
    if viaInterface(MathApiClient()) != 42 { return 1 }
    if DoubleApi.twice(21) != 42 { return 2 }
    if AnswerApi.answer() != 42 { return 3 }
    return 0
}
MOI
    "${MOIL:-moil}" build src/Main.moi -O3 --foreign-abi --emit-asm aarch64-apple-darwin -o main.s
    clang++ main.s MathApi_ffi.c.o DoubleApi_ffi.cpp.o AnswerApi_ffi.rs.o -o app
    ./app
    echo 'PASS C, C++ and Rust linked through a project installed by mpkg'
fi
