# mpkg

Manage Moi packages and project dependencies. This directory contains the
native client, dependency solver, manifests, lock verification, source
cache, registry transports and CGI service. All application code is Moi.

New libraries use `moilang.properties`. The native client also reads the
previous `moislang.properties` name when the canonical file is absent.
For a compiler that only reads the previous name, copy the canonical file
to that name after editing it.

## Build and install

Use the native ARM64 Moil preview with byte conversion and registry host
operations. Set MOIL to an absolute path when testing a staged compiler.

```sh
make -C native test
make -C native install PREFIX="$HOME/.local/share/mpkg-native"
"$HOME/.local/share/mpkg-native/bin/mpkg" --help
```

Run these commands from the repository root. The separate prefix preserves the
SDK launcher on PATH. Use the full native executable path for publication
operations. Moil reads pinned sources offline during builds.

| Command | Purpose |
| --- | --- |
| `mpkg publish <package> <version> <commit>` | Submit a public commit for review |
| `mpkg search [root]` | List active releases |
| `mpkg add demo.math '^1.0.0'` | Update mod.deps and resolve the project |
| `mpkg update` | Select compatible versions and refresh mod.lock |
| `mpkg fetch [--offline]` | Verify locked sources and populate the local cache when online |

The compiler consumes a content-pinned snapshot of PackageCatalog.moi,
PackageDigest.moi and PackageLock.moi. Update their checksums in
moi-language/moil when changing this contract.

## Submit a version to the existing Moi Registry

Use the existing [publisher application and grants](https://github.com/moi-language/registry/blob/main/PUBLISHING.md).
The client sets both `MPKG_PROXY` and `MOIL_REGISTRY` to
`https://mpkg.aggitech.com` on startup, including for subprocesses.
Inherited values cannot redirect requests. The client adds `/v1` for API
routes. Only the Worker needs GitHub application settings.

```sh
mpkg login
mpkg whoami
mpkg publish team.math 1.2.0 "$(git rev-parse HEAD)"
```

Use the exact name, version and public commit of the approved repository.
The commit must include the required mpkg.yaml manifest and exported sources.
Enter the code at https://github.com/login/device. The Worker verifies the
account with the dedicated zero-scope application and issues a revocable
24-hour registry session. The SDK and native client share the private file
`~/.moilang/auth/official.session`. Publication sends that session in the
Authorization header of an empty POST. Use mpkg logout to revoke and
remove it. If the service is unavailable, retry logout when online.

HTTP 202 means queued for review. An operator must approve the owner
in [owners.yaml](https://github.com/moi-language/registry/blob/main/worker/owners.yaml)
and follow the review and release process. This API accepts a public commit
reference. It does not ingest MON/MlBC files. The installed CLI uses this review flow for every publication.

## Compiled library protocol for service development

The alternative CGI protocol below is separate from the public registry.
Its commands describe an integration client connected to that service.
Use `make publication` to test artifact publication against an isolated directory.
Only the test executable reads `MPKG_TEST_DIRECTORY`.

Visit the fixed GitHub device
URL shown by the CLI and enter the one-time code there. Only authorize a
request you initiated. The registry uses the [GitHub device flow](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps#device-flow)
and the [authenticated user endpoint](https://docs.github.com/en/rest/users/users#get-the-authenticated-user)
to obtain the numeric account ID. No repository scope is requested. The
registry exchanges the code, reads the profile and discards the GitHub token.
The CLI stores a separate 24-hour session under `~/.moilang/auth/` with
mode 0600, keyed by the exact registry URL. Logout revokes that session
and removes the local file. Revoke application access in GitHub settings
separately. Explicit `MOIL_REGISTRY_TOKEN` credentials take precedence
over saved sessions for writes. Unset them when testing GitHub identity.

`init --lib` writes a project at version 0.1.0 in the current directory.
Edit Calculator.moi and list public units as imports in Exports.moi.
`mpkg publish` asks Moil to compile the exports and uploads only the
paired MON and MlBC. Keep application logic and secrets out of Exports.moi.
To upload an existing pair use `mpkg publish --lib build/team.math.mon`.
Increment `project.version` in moilang.properties before publishing a
new version. A published version cannot be overwritten.

In another project with moilang.properties, set the same registry and run

```sh
mpkg search --lib
mpkg install team.math 0.1.0
mpkg run Main.moi
```

```moi
package customer
import team.math.Calculator
func main(): int { return Calculator().twice(21) }
```

Omit the version to install the highest published stable version. Installing
another version replaces the active dictionary pin for that root. Review
the pin before running library code. This preview accepts standalone
compiled libraries without mod.deps, library.paths or other MON pins.
The encoded upload is limited to 1 MiB including hex encoding and metadata.
The source registry retains its separate dependency resolver and yank command.

### Enable GitHub publishing on a registry

Use the configured GitHub OAuth application with Device Flow enabled and set
`MPKG_GITHUB_CLIENT_ID` on the CGI host to the public client ID.
No client secret is needed. Restart Apache after changing the environment.
An unset ID disables GitHub publishing. Provision a private persistent
`MOIL_REGISTRY_ROOT`, restrict it to the service user, terminate TLS and
rate-limit the device and polling routes at the ingress. Keep request bodies,
authorization headers and responses out of access logs. The server needs
curl, openssl, a valid CA store and outbound access to github.com and
api.github.com. Session files contain the numeric account ID and issue
time, indexed by a token digest. Expired records can be removed.

The first authenticated publisher of an unused exact package root owns
that root for both source and compiled releases. Account renames preserve
ownership. A dotted name does not imply ownership of a GitHub organization
or other roots with the same prefix. Reserve names with exact
`MOIL_PUBLISHERS` grants before opening registration. Existing releases
without owner records require administrative grants. Wildcard grants are
administrative credentials. Back up owner records alongside the indexes.

The CGI service handles `POST /v1/github/device`, `POST /v1/github/poll`
and `POST /v1/github/logout`. Compiled releases use `POST /v1/libraries`
with a header line containing the root, version, dictionary hash and image
hash followed by one hex line per artifact. Public clients use
`GET /v1/libraries` and `GET /v1/libraries/<dictionary-sha256>`.
Run `make publication` to test ownership, duplicate releases, installation
and offline execution without a GitHub account.

## Compiled libraries

In a project with `moilang.properties`, install a local distribution pair.
The compiler emits both files in the producer's output directory.

```sh
mpkg install /path/to/Shop.mon
mpkg run Main.moi
```

The installer expects a matching `Shop.mlbc` beside the supplied dictionary.
It checks the image digest, stores the MlBC once in
`~/.moilang/mlbc/<sha256>.mlbc` and pins the dictionary in
`libs/mon.lock` and `libs/<sha256>.mon`. Reinstalling the same pair repairs
missing files. Install only trusted pairs. Content hashes identify bytes,
they do not authenticate the publisher. Local file installation works independently of the registry.

`mpkg run [entry.moi [args...]]` invokes `moil build --native`, then starts
the linked executable in `build/mpkg-run` with the supplied arguments and
returns its exit status. Set `MOIL` to a matching SDK launcher to override
PATH. This native preview requires POSIX host tools and an ARM64 SDK.

## Usage

Import `mpkg.PackageCatalog` and create a `PackageCatalog()`. Call
`catalog.resolve(catalog.split(indexText, 10), "demo.lib ^1.0.0")`.
The result is the selected rows, each terminated by LF. An empty string means
no solution, invalid input or an empty request. Validate direct requirements
with `catalog.requirements(catalog.split(request, 32), 0)` for diagnostics.

Each row contains a package root, numeric version, comma-separated export names,
matching comma-separated lowercase SHA-256 digests and optional dependency pairs.
Supply at most one row per package and version. Omit withdrawn releases.
Only stable three-component versions with up to four digits per component are
supported. Exact and caret constraints select the newest compatible release,
backtracking on conflicts. Cycles and graphs exceeding 64 selected packages fail.

## Read the official registry

Run `mpkg search` to read the public index without credentials.
An empty index returns no rows and exit status 0. The client fetches
`/v1/index` and checks the digest of each `/v1/.moil-<sha256>-<symbol>.moipkg`.
Run `make integration` to exercise a two-file dependency offline.

Commit `moilang.properties`, `mod.deps`, `mod.lock` and sources. Ignore
`.moil-*.moipkg`. Run `mpkg fetch` after a clean checkout. Build and run
check local files only. Existing single-file rows and locks remain valid.

## Self-hosted HTTP service

The alternative CGI server uses a private POSIX directory. Set
`MOIL_REGISTRY_ROOT` on the server. Put one grant per line in
`MOIL_PUBLISHERS` or, when empty, in `.publishers` under that directory.
A grant contains the exact package root, a space and the lowercase SHA-256
digest of a random token. A root of `*` grants access to all packages.
Use at least 32 random bytes encoded in hex. Hash the ASCII token without
a newline. Remove the grant to revoke it. CGI writes require a bearer token. Keep credentials out of
the environment when compiling or running third-party programs.

Serve the native binary through CGI with `CGIPassAuth On`, a 1 MiB request
limit and TLS at the public ingress. The example container listens on port
8080 and expects a writable volume at `/mnt/registry` for UID 10001. It
serves `GET /registry/v1/index`, `GET /registry/v1/blob/<symbol>/<sha256>`,
`POST /registry/v1/publish` (row then one hex line per source), and
`POST /registry/v1/yank` (root and version). Only loopback tests may use
`http://127.0.0.1:PORT`. The service needs a shared filesystem supporting
advisory locks and atomic same-directory rename. Each writer holds the
lock through process exit and commits the index after installing every blob.
Readers use the last committed index. Keep the private directory outside
the document root and forbid untrusted filesystem access.

Build the container from the mpkg entry file in this repository.
Use a fresh build context to exclude secrets.

```sh
context=$(mktemp -d)
make build/client.moi
MOIS_NATIVE_SELF_BUILD=1 moil build/client.moi "$context/linux.s" native aarch64-unknown-linux-gnu
cp packaging/registry/Dockerfile packaging/registry/httpd.conf "$context/"
docker build --platform linux/arm64 --target server -t moil-registry "$context"
```

## Resolution and integrity

- `add demo.math ^1.0.0` sets a direct dependency and resolves the whole graph.
  Each line in `mod.deps` contains a root and a requirement separated by space.
  Stable versions have three decimal components from 0 through 9999 without
  leading zeroes. Plain versions are exact. A caret preserves the first
  nonzero component and preceding components. For example `^0.2.1` accepts
  0.2.9 and excludes 0.3.0. Replace local `library.paths` before publishing.
- `update` recomputes `mod.lock` using the newest compatible versions with
  backtracking. One version per root, at most 64 packages. Cycles and
  conflicts fail. All resolved roots are visible to the project.
- `fetch` uses the lock if present and resolves otherwise. `fetch --offline`
  verifies the cache against the lock. Use `update` for stale locks
  (MOISL6019) and `fetch` for damaged cache entries (MOISL6020).
- `yank` excludes a release from new resolutions. Locked fetches still work.
- Each index row holds the root, version, comma-separated export names,
  corresponding comma-separated SHA-256 digests and optional dependency
  pairs. The lock retains selected rows. The index limit is 2 MiB.
  A digest verifies bytes against a reviewed lock. Trust in first resolution
  depends on the configured registry and publisher controls.
