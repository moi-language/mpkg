#!/bin/sh
# Compile isolated test binaries with a fixed local curl fixture. No runtime
# endpoint overrides or test credentials in the installed clients.
set -eu
compiler=$(command -v "${MOIL:-moil}")
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler";; esac
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/native"
cp ./*.moi moislang.properties "$work/"
cp native/*.moi native/Makefile "$work/native/"
cd "$work"
cat >transport <<'MOCK'
#!/bin/sh
set -eu
test "$1" = -q
for arg do url=$arg; done
token=$(printf '%064d' 1)
code=$(printf '%040d' 2)
case "$*" in *"$token"*|*"$code"*) exit 5;; esac
case "$url" in
    https://mpkg.aggitech.com/v1/github/device)
        test "$(cat)" = start
        if [ -f direct ]; then printf 'github_http_525\n503'; exit 0; fi
        printf '%s ABCD-EFGH 1 60\n200' "$code";;
    https://mpkg.aggitech.com/v1/github/client)
        printf 'app-example\n200';;
    https://github.com/login/device/code)
        test "$(cat)" = client_id=app-example
        printf 'device_code=%s&user_code=TEST-CODE&interval=1&expires_in=60\n200' "$code";;
    https://github.com/login/oauth/access_token)
        test "$(cat)" = "client_id=app-example&device_code=$code&grant_type=urn:ietf:params:oauth:grant-type:device_code"
        printf 'access_token=gho_%036d&scope=&token_type=bearer\n200' 3;;
    https://mpkg.aggitech.com/v1/github/session)
        test "$(cat)" = "Authorization: Bearer gho_$(printf '%036d' 3)"
        printf '%s\n200' "$token";;
    https://mpkg.aggitech.com/v1/github/poll)
        test "$(cat)" = "$code"
        printf '%s\n200' "$token";;
    *)
        test "$(cat)" = "Authorization: Bearer $token"
        case "$url" in
            https://mpkg.aggitech.com/v1/github/whoami) printf 'example-user\n200';;
            https://mpkg.aggitech.com/v1/github/logout) printf '\n200';;
            https://mpkg.aggitech.com/v1/publish/demo.math/1.2.3/0123456789012345678901234567890123456789) printf '\n202';;
            *) exit 6;;
        esac;;
esac
MOCK
chmod +x transport
for file in SessionHost.moi native/SessionHost.moi; do
    sed "s|/usr/bin/curl|$work/transport|" "$file" >"$file.tmp"
    mv "$file.tmp" "$file"
done
"$compiler" build Main.moi --native -o ./client
make -C native MOIL="$compiler"
export HOME="$work/home"
export MOIL_REGISTRY=https://mpkg.aggitech.com
export MOIL_REGISTRY_TOKEN=ignored
credential="$HOME/.moilang/auth/official.session"
for client in ./client ./native/build/mpkg; do
    if "$client" whoami; then exit 1; fi
    "$client" login
    test "$(ls -l "$credential" | cut -c1-10)" = -rw-------
    for other in ./client ./native/build/mpkg; do
        "$other" whoami | grep -x example-user
        "$other" publish demo.math 1.2.3 0123456789012345678901234567890123456789 | grep 'Queued for review'
        if "$other" publish demo.math 1.2.3 HEAD; then exit 1; fi
    done
    "$client" logout
    test ! -e "$credential"
    touch direct
done
echo 'PASS shared GitHub session'
