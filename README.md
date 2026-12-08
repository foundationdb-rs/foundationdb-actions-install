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

### `base-url`

**Optional** Base URL of the release downloads, `/<version>/<package>` is appended to it. Use it for a mirror or pre-release builds. Default `"https://github.com/apple/foundationdb/releases/download"`.

## Downloads

Packages are downloaded with retries and verified against the `.sha256` file published next to them. A checksum mismatch fails the step; a release without a checksum file only logs a warning.

The checksum published for `FoundationDB-6.3.25.pkg` (macOS) does not match the package, so that version cannot be installed on macOS. Use another 6.3 patch such as `6.3.24`.
