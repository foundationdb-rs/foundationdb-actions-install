# foundationdb-actions-install

This action install foundationdb

## Supported platforms

The action installs the packages FoundationDB publishes, so it supports what Apple ships:

| FoundationDB | Linux x86_64 | Linux arm64 | macOS Intel | macOS Apple silicon |
| --- | --- | --- | --- | --- |
| 6.0 to 7.0 | yes | no | yes | no |
| 7.1 | yes | no | yes | yes |
| 7.3, 7.4 | yes | yes | yes | yes |

- Linux needs a Debian-based distribution (`dpkg`), for example `ubuntu-24.04` or `ubuntu-24.04-arm`.
- The package names are probed, not derived from the version: a combination FoundationDB does not publish fails with a message naming the missing package and the alternative.
- Containers running as root work without `sudo`. The container needs `curl`, `ca-certificates` and `adduser`.

## Inputs

### `version`

**Optional** Foundationdb version to install. Default `"7.1.37"`.

### `server`

**Optional** Install `fdbserver` and start a local cluster. Set it to `"false"` to install only the client: `libfdb_c`, the headers and the tools such as `fdbcli`. Nothing is started, so the wait and `configure` are skipped. This is enough for jobs that only compile against FoundationDB (clippy, rustdoc, ...). Linux only: the macOS package bundles the client and the server, so the input is ignored there with a warning. Default `"true"`.

### `base-url`

**Optional** Base URL of the release downloads, `/<version>/<package>` is appended to it. Use it for a mirror or pre-release builds. Default `"https://github.com/apple/foundationdb/releases/download"`.

### `configure`

**Optional** Extra arguments passed to `fdbcli --exec "configure ..."` once the database is available, for example `tenant_mode=optional_experimental` or `ssd`. The packages already create the database (`configure new single memory`), so this only changes its configuration. Default: empty.

### `wait-timeout`

**Optional** Seconds to wait for the database to be available, before and after `configure`. On timeout the step prints `status details` and fails. `"0"` disables the wait. Default `"60"`.

## Outputs

| Output | |
| --- | --- |
| `version` | FoundationDB version that was installed |
| `cluster-file` | Path of the cluster file of the local cluster: `/etc/foundationdb/fdb.cluster` on Linux, `/usr/local/etc/foundationdb/fdb.cluster` on macOS. The file does not exist with `server: "false"` on Linux |

## Example: tenants

```yaml
- id: fdb
  uses: foundationdb-rs/foundationdb-actions-install@main
  with:
    version: "7.4.6"
    configure: tenant_mode=optional_experimental
- run: fdbcli -C "${{ steps.fdb.outputs.cluster-file }}" --exec "tenant create test"
```

The action returns once the database is available, so the next step can use it right away.

## Example: client only

```yaml
- uses: foundationdb-rs/foundationdb-actions-install@main
  with:
    version: "7.4.6"
    server: "false"
- run: cargo clippy
```

## Downloads

Packages are downloaded with retries and verified against the `.sha256` file published next to them. A checksum mismatch fails the step; a release without a checksum file only logs a warning.

The checksum published for `FoundationDB-6.3.25.pkg` (macOS) does not match the package, so that version cannot be installed on macOS. Use another 6.3 patch such as `6.3.24`.
