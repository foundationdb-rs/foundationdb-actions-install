# foundationdb-actions-install

A GitHub Action that installs [FoundationDB](https://www.foundationdb.org/) from the official release packages and starts a local single-node cluster, ready to use by the next step.

It is a composite action driven by two bash scripts: no Node.js runtime, no bundled dependencies.

## Usage

```yaml
steps:
  - uses: actions/checkout@v7
  - uses: foundationdb-rs/foundationdb-actions-install@v3
    with:
      version: "7.4.11"
  - run: fdbcli --exec "status"
```

`@v3` is a moving tag that follows the latest `v3.x.y` release. Pin a full tag such as `@v3.0.0`, or a commit SHA, if you prefer updates to be explicit.

Pinning `version` is recommended: the default follows the FoundationDB releases and can change in a minor release of the action.

## Inputs

Every input is optional.

| Input | Default | |
| --- | --- | --- |
| `version` | `7.4.11` | FoundationDB version to install, as `MAJOR.MINOR.PATCH` |
| `server` | `true` | Install `fdbserver` and start a local cluster. `false` installs only the client, see [Client only](#client-only) |
| `configure` | empty | Extra arguments passed to `fdbcli --exec "configure ..."` once the database is available, see [Configure the database](#configure-the-database) |
| `wait-timeout` | `60` | Seconds to wait for the database to be available, before and after `configure`. On timeout the step prints `status details` and fails. `0` disables the wait |
| `base-url` | `https://github.com/apple/foundationdb/releases/download` | Base URL of the release downloads, see [Mirrors and pre-release builds](#mirrors-and-pre-release-builds) |

## Outputs

| Output | |
| --- | --- |
| `version` | FoundationDB version that was installed |
| `cluster-file` | Path of the cluster file of the local cluster: `/etc/foundationdb/fdb.cluster` on Linux, `/usr/local/etc/foundationdb/fdb.cluster` on macOS. The file does not exist with `server: "false"` on Linux |

## Supported platforms

The action installs the packages FoundationDB publishes, so it supports what Apple ships:

| FoundationDB | Linux x86_64 | Linux arm64 | macOS Intel | macOS Apple silicon |
| --- | --- | --- | --- | --- |
| 6.0 to 7.0 | yes | no | yes | no |
| 7.1 | yes | no | yes | yes |
| 7.3, 7.4 | yes | yes | yes | yes |

- Linux needs a Debian-based distribution (`dpkg`), for example `ubuntu-24.04` or `ubuntu-24.04-arm`.
- The package names are probed, not derived from the version: a combination FoundationDB does not publish fails with a message naming the missing package and the alternative.
- Containers running as root work without `sudo`. The container needs `curl`, `ca-certificates` and `adduser`. A container has no init system to start the server, so use `server: "false"` there.
- Windows is not supported.

CI runs the action on `ubuntu-24.04`, `ubuntu-22.04`, `ubuntu-24.04-arm`, `macos-15` and `macos-15-intel`, with a release of every FoundationDB line from 6.1 to 7.4.

## What the action does

1. Validates the inputs. They reach the scripts through environment variables and are never interpolated into a shell command.
2. Probes which packages the release publishes for the runner: `foundationdb-clients` and `foundationdb-server` `.deb` files on Linux, the `.pkg` installer on macOS.
3. Downloads them with retries and verifies each one against the `.sha256` file published next to it. A checksum mismatch fails the step; a release without a checksum file only logs a warning.
4. Installs them with `dpkg` or `installer`. The packages create the database (`configure new single memory`) and start the server.
5. Waits until the database is available, applies `configure` if set, and waits again.

When the action returns, the database accepts reads and writes: no `sleep` is needed in the next step.

## Examples

### Configure the database

`configure` takes the arguments of the `fdbcli` [`configure`](https://apple.github.io/foundationdb/command-line-interface.html#configure) command, for example `ssd` or `tenant_mode=optional_experimental`. The database already exists, so this only changes its configuration.

```yaml
- id: fdb
  uses: foundationdb-rs/foundationdb-actions-install@v3
  with:
    version: "7.4.11"
    configure: tenant_mode=optional_experimental
- run: fdbcli -C "${{ steps.fdb.outputs.cluster-file }}" --exec "tenant create test"
```

### Client only

`server: "false"` installs `libfdb_c`, the headers and the tools such as `fdbcli`, without `fdbserver`. Nothing is started, so the wait and `configure` are skipped. This is enough for jobs that only compile against FoundationDB (clippy, rustdoc, ...).

```yaml
- uses: foundationdb-rs/foundationdb-actions-install@v3
  with:
    version: "7.4.11"
    server: "false"
- run: cargo clippy
```

Linux only: the macOS package bundles the client and the server, so the input is ignored there with a warning.

### Mirrors and pre-release builds

`/<version>/<package>` is appended to `base-url`, with the same file names as the [FoundationDB releases](https://github.com/apple/foundationdb/releases): `foundationdb-clients_<version>-1_<arch>.deb`, `foundationdb-server_<version>-1_<arch>.deb` and `FoundationDB-<version>_<arch>.pkg`, each with an optional `.sha256` next to it. Point it at an internal mirror, or at a server hosting packages you built yourself:

```yaml
- uses: foundationdb-rs/foundationdb-actions-install@v3
  with:
    version: "7.4.11"
    base-url: https://mirror.example.com/foundationdb
```

## Known issues

The checksum published for `FoundationDB-6.3.25.pkg` (macOS) does not match the package, so that version cannot be installed on macOS. Use another 6.3 patch such as `6.3.24`.

## Migrating from v2

Replace `@v2.3.0` with `@v3`. The `version` input is unchanged, and a workflow that pins it keeps installing the same FoundationDB.

- **Breaking: the default `version` moves from `7.1.37` to `7.4.11`.** Set `version` explicitly to keep an older release.
- The action is now a composite action: the Node.js runtime and its deprecation warnings are gone.
- The action waits for the database to be available before it returns, so a `sleep` or a retry loop after it can be removed. Set `wait-timeout: "0"` to get the v2 behaviour.
- Downloads are retried and verified against the published checksums.
- A version or platform FoundationDB does not publish fails with an explicit message instead of a download error.
- New: Linux arm64 runners, root containers without `sudo`, the `server`, `configure`, `wait-timeout` and `base-url` inputs, the `version` and `cluster-file` outputs.

## License

[MIT](LICENSE)
