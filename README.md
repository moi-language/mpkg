# mpkg

The SDK client installs a local MON/MlBC pair with `mpkg install File.mon`.
The POSIX and Windows installers support this workflow with Moil preview.13.
Run the application with `mpkg run --locked --offline`. The project keeps
its dictionaries in `libs/` and caches bytecode under `~/.moilang/mlbc/`.
For the additional native library tools, see the
[native client](native/README.md). Build it separately with `make -C native test`
using a compiler with the native host ABI. Its integration tests write only
to an isolated registry.

## Sign in to the official registry

Run `mpkg login` and enter the displayed code at https://github.com/login/device.
Use `mpkg whoami` to check the account and `mpkg logout` to revoke the session.
The SDK launchers and native binaries share a 24-hour registry credential
in `~/.moilang/auth/official.session`. If the registry cannot reach the GitHub
device endpoint, the CLI signs in directly and sends the grant in memory
for verification by the
Worker. Public reads require no account. Use the SDK launcher for these
commands because the bytecode VM needs host HTTP and file permissions.

Approved owners submit a public commit with
`mpkg publish <package> <version> <full-commit-sha>`. A queued submission
requires review. Retry logout after a network failure. A new login replaces
the local file, so log out first to revoke an existing grant immediately.
Run `sh test-session.sh` with a native Moil toolchain to exercise both
native clients using an isolated transport.

## Install from this checkout

Install Moil and add it to PATH first. On supported native targets run
`sh install.sh` with the assembler and linker available. On Windows run
`.\install.ps1` to build and install the portable bytecode client.
Both install into `~/.local` by default. Add its `bin` directory to PATH
and check `mpkg --help`. Override the directory and compiler with
`PREFIX` and `MOIL` on POSIX or `-Prefix` and `-Compiler` on Windows.

## Overview

The preview package manager and project driver for Moi. Moil can compile a
prepared project offline without mpkg. Use a matching Moil distribution
that includes the standard library, checked process capture and file helpers.
The original resolver-only revision of mpkg predates these commands.

## Build and test

From this checkout with Moil on PATH, run `make test`. Set `MOIL` to
an absolute executable path to select a specific compiler. For a development
compiler outside a distribution, set `MOIL_LIBRARY_ROOT` to the absolute
path of the matching library tree. The tests use temporary registries and
a simulated HTTP transport. No server credentials are needed.

On native POSIX hosts with a supported Moil linker, run the following.

```sh
make test-native
make install PREFIX="$HOME/.local"
mpkg --help
mpkg new my-demo
cd my-demo
mpkg build --release
mpkg run
```

For the Windows VM, build the client once and use the PowerShell driver.
Keep the image beside the script. The driver supplies directory creation
and launches Moil with the arguments planned by the Moi client.
A packaged `moil.ps1` also supplies test discovery when available.

```powershell
moil build Main.moi -o mpkg.mlbc
$mpkg = (Resolve-Path ./mpkg.ps1).Path
& $mpkg new my-demo
Set-Location my-demo
& $mpkg check
& $mpkg metadata --format-version 1
& $mpkg run
```

The image also accepts `moil /path/to/mpkg.mlbc run <command> ...`.
On VMs without a process provider use `init` in an existing directory and
`--plan` for compiler commands. The Windows driver handles those host limits.

## Projects and workspaces

`init [name]` creates `mpkg.yaml`, a compiler properties file and `Main.moi` in the current
directory. `new <name>` first creates a directory. Both refuse to overwrite
an existing project. Hyphens in the name become underscores in the root
package.

The project manifest uses a restricted YAML 1.2 mapping.

```yaml
formatVersion: 1
name: "demo-app"
version: "0.1.0"
rootPackage: "demo_app"
sourceDir: "."
dependencies:
  demo.math: "^1.0.0"
```

The version 1 reader accepts these keys plus `libraryPaths`. It requires
`formatVersion` and `rootPackage`. Values use portable ASCII names and paths,
with optional single or double quotes. Full-line comments are supported.
Only `dependencies` supports nesting. Indent each package by two spaces.
Aliases, escapes, duplicate keys and unknown keys are rejected.
`mpkg add demo.math` selects the highest active release and saves its caret
requirement. Supply an exact version as the second argument to pin it.
The YAML mapping generates `mod.deps` for the compiler. When migrating an
existing project, keep its declarations identical or use `mpkg add`.
With no mapping, legacy projects keep their own `mod.deps`.
Project commands refresh the generated `moislang.properties` for Moil.
Edit the YAML and run `mpkg check` before using Moil directly. Projects with
only a hand-written properties file still work. The adapter refuses to
replace a file that lacks its generation marker.

`check`, `build` and `run` select `Main.moi` in the configured `source.dir`.
`test` selects that directory. Pass compiler or application arguments after
`--`, for example `mpkg test -- --report json`, `mpkg run -- "two words"`
or `mpkg build -- --wasm -o app.wasm`. `build --release` selects
`--opt speed`. The compiler owns the target checks and exit codes.
`--plan` prepares dependencies and prints ordered argument vectors as YAML
without launching the compiler. The native launcher sets `MOIL` from PATH
unless an executable was specified.

An optional `mpkg.workspace` lists one project directory per line, relative
to the workspace. Use `.` to include the current directory. Entries use
slash separators, with no absolute paths or parent traversal. Each member
has a unique `root.package`, its own manifest, lock and cache. Commands
visit members in file order. Select one with `--package <root.package>`
for `run` or when forwarding extra arguments. Each invocation compiles a
source closure. There is no shared binary artifact cache.

`metadata --format-version 1` returns a YAML mapping with `formatVersion`
and `members`. Each member lists its identity, version, manifest, local
library paths, main target if present, direct requirements and locked
packages. Each locked package lists export names, SHA-256 values and
dependency edges. Use `--locked --offline` for a read-only check.

## Publish and consume two files locally

Set `MOIL_REGISTRY` to an existing absolute directory. Use separate
directories for the publisher and consumer. In the publisher directory
create `Answer.moi` and `Extra.moi` as follows.

```moi
package demo.math
public class Answer { public constructor() {} public method value(): int { return 40 } }
```

```moi
package demo.math
public class Extra { public constructor() {} public method value(): int { return 2 } }
```

Publish with `mpkg publish demo.math 1.0.0 Answer.moi Extra.moi`.
The publisher checks the first nonblank line after leading `//` comments
for a matching `package` declaration. It reads direct dependencies from
the project YAML or legacy `mod.deps`. In a YAML project `mpkg publish`
exports its entry file using rootPackage and version. Use
`mpkg publish --manifest Answer.moi Extra.moi` for explicit files.
Use `mpkg search math` to list matching active releases. In a different,
empty directory run `mpkg init example` and `mpkg add demo.math '^1.0.0'`.
Replace the generated main file with this consumer.

```moi
package example
import demo.math.Answer
import demo.math.Extra
func main(): int { return Answer().value() + Extra().value() }
```

`mpkg fetch --locked --offline` checks the populated cache.
`moil run Main.moi` returns 42. Commit `mpkg.yaml` and `mod.lock` (legacy projects also need `mod.deps`) and ignore
`.moil-*.moipkg`. After checkout, `mpkg fetch --locked` restores missing
sources. `--locked` forbids lock creation. `--offline` requires a prepared
lock and cache for declared dependencies. Stale locks require an explicit
`mpkg update`. A withdrawn release stays available to locked consumers.
`mpkg withdraw demo.math 1.0.0` excludes it from future resolutions.
Publishing a second copy of any version fails.

## Formats and provider limits

The registry stores an `index` and immutable content-addressed blobs.
Active index rows and LF-terminated lock rows hold a root, numeric version,
comma-separated export names, matching lowercase SHA-256 digests and optional
dependency pairs. An index row with a leading `! ` is withdrawn.
Exact and caret requirements select the newest compatible stable
three-component version, with up to four digits per component. Resolution
backtracks on transitive conflicts. It rejects cycles, more than 64 roots
or more than 64 exports per row. Each root has one version. The lock
validator checks first-discovery order, reachability and every constraint.
It performs no version search.

Use a single writer with the bootstrap VM. Native hosts with the matching
runtime support a process-scoped registry lock and file replacement.
Installed launchers set `MPKG_PROXY` and `MOIL_REGISTRY` to
`https://mpkg.aggitech.com`. The public API uses `/v1`. Local registry
examples target direct development builds. Windows and Linux SDK adapters use curl to fetch only requested files. The raw VM
uses local directories. Publishing always needs an explicit destination.
Remote writes need native process capture and a compatible
`/usr/bin/curl`. Configure an HTTPS registry and `MOIL_REGISTRY_TOKEN`
for authenticated POST operations. For signed PUT, set
`MOIL_BKTREGISTRY_ENDPOINT` to the same HTTPS root and provide the
corresponding access key ID and secret key through
`MOIL_BKTREGISTRY_ACCESS_KEY_ID` and `MOIL_BKTREGISTRY_SECRET_ACCESS_KEY`.
The provider expects conditional writes and an ETag on an existing index.
Only a missing object (404) permits creation. Requests have a 30-second
timeout and a 2 MiB transfer limit. Network publication is preview and
requires independent deployment testing. No package scripts are executed.

## Shared compiler contract

Keep version selection within the marked region of `PackageCatalog.moi`.
[Moil](https://github.com/moislang/moil) adapts the remaining catalog checks,
`PackageDigest.moi` and `PackageLock.moi` for its offline bootstrap.
Run `make mpkg-compare MPKG_REPO="$MPKG_REPO"` in Moil to compare a
reviewed mpkg checkout with its pinned snapshot.

## Install native SDK bindings on macOS arm64

The POSIX launcher has a separate Moi entry point for local C, C++ and
Rust source installation. This path does not fetch packages, take a MON
lock, or change the registry cache. It requires the matching `moi-foreign`
generator from [moislang/moil#217](https://github.com/moislang/moil/issues/217)
and the relevant host toolchain. Use trusted local source files only.
Supported declarations follow the generator's checked scalar ABI.

To update an existing POSIX installation, set `PREFIX` to its installation
root. The following target builds the native installer and replaces the
launcher while keeping the existing general-purpose client. Put the
generator next to `mpkg` or on PATH. An absolute `MOI_FOREIGN` path takes
precedence over both locations.

```sh
make install-native MOIL="$COMPILER" PREFIX="$PREFIX"
mpkg install --native c MathApi math.c
mpkg install --native cpp DoubleApi double.cpp
mpkg install --native rust AnswerApi answer.rs /absolute/path/to/project
```

The optional project directory defaults to the current directory. The
project must contain `moislang.properties` with a root package and an
existing source directory. The generator prints the Moi import and native
object path. For a project with package `sample` and source directory
`src`, import `sample.MathApi` and build with the foreign ABI enabled.
Include all generated objects and any other required native libraries
when linking.

```sh
moil build src/Main.moi -O3 --foreign-abi --emit-asm aarch64-apple-darwin -o main.s
clang++ main.s MathApi_ffi.c.o DoubleApi_ffi.cpp.o AnswerApi_ffi.rs.o -o app
```

Run `make test-native-install` to test argument boundaries and status
propagation. Set `TEST_MOI_FOREIGN` and `MOIL` to absolute executable paths
to also build and run the three-language integration test. The Windows
launcher rejects this mode until its host ABI is supported.

### Complete and add native libraries

Create `mpkg.native` alongside `moislang.properties` in a trusted project.
Each row has four tab-separated fields for language, library name, Moi
module and project-relative source. For example, if `vendor/math.cpp`
contains `int add_values(int a, int b) { return a + b; }`, add a row
and install its typed API with these commands.

```sh
printf 'cpp\tmath\tMathApi\tvendor/math.cpp\n' >> mpkg.native
mpkg complete --native cpp ma
mpkg add --native cpp math
```

The last command accepts an optional project directory. Import
`sample.MathApi` when the root package is `sample` and call
`MathApi.addValues(20, 22)`. Link the printed native object as above.
The catalog, MON cache and lock files remain unchanged.

With `PREFIX` set to the installation root, Bash users can run
`source "$PREFIX/share/bash-completion/completions/mpkg"`. In Zsh, add
`fpath=("$PREFIX/share/zsh/site-functions" $fpath)` before
`autoload -Uz compinit && compinit`. Type `mpkg add --native cpp `
and press Tab. The installed completion commands filter locally by
language and case-sensitive prefix without fetching or executing code.

Library names start with an ASCII letter and allow digits, hyphens and
underscores (96 characters maximum). Modules start with an uppercase
ASCII letter and contain letters and digits (60 characters maximum).
The MoiForeign prefix is reserved. Blank lines and lines starting with
`#` are ignored. Duplicate names within a language or invalid rows reject
the entire catalog. Limits are 512 entries and 64 KiB. Local files must
be regular, nonempty, at most 1 MiB, with extension `.c`, `.cpp` or
`.rs`. Use only ASCII letters, digits, periods, underscores and hyphens
in each path segment. Avoid leading hyphens, traversal and symlinks.

For downloadable single-file libraries, use a fourth field of the form
`https://raw.githubusercontent.com/OWNER/REPOSITORY/COMMIT/path/file.c`
and a fifth tab-separated field containing the expected SHA-256.
The commit must be a full 40-digit lowercase hexadecimal Git ID and the
digest must have 64 lowercase hex digits. The macOS launcher stages the
verified UTF-8 source in a temporary directory and removes it after
the installer exits. Redirects are disabled. Supply the digest from a
trusted source. A matching digest establishes byte identity only.
Review sources before adding them, including any compile-time side effects.
Use `TEST_NATIVE_NETWORK=1 sh test-native-catalog.sh` after building to
verify a public pinned download and rejection of a mismatched hash using
a recording adapter that never compiles the downloaded fixture.
