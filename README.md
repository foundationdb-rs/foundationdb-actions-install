# foundationdb-actions-install

This action install foundationdb

This action is compatible with:

- `ubuntu-latest`
- `macos-latest`

## Inputs

### `version`

**Optional** Foundationdb version to install. Default `"7.1.37"`.

### `base-url`

**Optional** Base URL of the release downloads, `/<version>/<package>` is appended to it. Use it for a mirror or pre-release builds. Default `"https://github.com/apple/foundationdb/releases/download"`.

## Downloads

Packages are downloaded with retries and verified against the `.sha256` file published next to them. A checksum mismatch fails the step; a release without a checksum file only logs a warning.
