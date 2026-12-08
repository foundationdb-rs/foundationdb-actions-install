#!/usr/bin/env bash
# Install FoundationDB from the official release packages.
#
# Driven by environment variables (set by action.yml):
#   FDB_VERSION           FoundationDB version, e.g. 7.3.69
#   FDB_BASE_URL          where the release packages are downloaded from,
#                         /<version>/<package> is appended to it (optional)
#   FDB_REQUIRE_CHECKSUM  "true" turns a release without a .sha256 file into an
#                         error instead of a warning (optional, used by CI)
#
# Kept compatible with bash 3.2, which is what macOS ships.
set -euo pipefail

FDB_VERSION="${FDB_VERSION:?FDB_VERSION is required}"
FDB_BASE_URL="${FDB_BASE_URL:-https://github.com/apple/foundationdb/releases/download}"
FDB_BASE_URL="${FDB_BASE_URL%/}"
FDB_REQUIRE_CHECKSUM="${FDB_REQUIRE_CHECKSUM:-false}"

die() {
  echo "::error::$*" >&2
  exit 1
}

# The version ends up in URLs and file names: accept nothing but MAJOR.MINOR.PATCH.
[[ "$FDB_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
  die "Invalid FoundationDB version '$FDB_VERSION': expected MAJOR.MINOR.PATCH, e.g. 7.3.69"

if [ "$(id -u)" -eq 0 ]; then
  SUDO=""
else
  SUDO="sudo"
fi

WORKDIR="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/fdb-install.XXXXXX")"
trap 'rm -rf "$WORKDIR"' EXIT

# http_status URL: print the HTTP status of a HEAD request on URL, following
# redirects. Prints 000 when no response was received at all.
http_status() {
  curl --silent --location --head --output /dev/null --write-out '%{http_code}' \
    --retry 3 --retry-delay 2 "$1" || true
}

# download URL FILE: download URL into FILE, retrying transient failures.
# --retry-all-errors also retries a 404, which is why callers probe the URL
# with http_status first.
download() {
  curl --fail --silent --show-error --location \
    --retry 5 --retry-delay 2 --retry-all-errors \
    --output "$2" "$1"
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

# verify_checksum NAME: check $WORKDIR/NAME against the .sha256 file published
# next to it. A release without one only gets a warning.
verify_checksum() {
  local name="$1"
  local file="$WORKDIR/$name"
  local url="$FDB_BASE_URL/$FDB_VERSION/$name.sha256"
  local status expected actual

  status="$(http_status "$url")"
  case "$status" in
    200) ;;
    404)
      [ "$FDB_REQUIRE_CHECKSUM" != "true" ] ||
        die "No checksum published for $name ($url not found)"
      echo "::warning::No checksum published for $name, skipping verification"
      return 0
      ;;
    *) die "Could not check $url (HTTP status $status)" ;;
  esac

  download "$url" "$file.sha256"
  # Only the first field is the hash: some files are "<hash>  <name>", older
  # ones are the bare hash.
  expected="$(awk 'NR == 1 {print tolower($1)}' "$file.sha256")"
  actual="$(sha256_of "$file" | tr '[:upper:]' '[:lower:]')"
  [[ "$expected" =~ ^[0-9a-f]{64}$ ]] ||
    die "Malformed checksum file for $name ($url)"
  [ "$expected" = "$actual" ] ||
    die "Checksum mismatch for $name: expected $expected, got $actual"
  echo "Checksum OK for $name"
}

# fetch NAME: download $FDB_BASE_URL/$FDB_VERSION/NAME into $WORKDIR and verify
# its checksum.
fetch() {
  local name="$1"
  local url="$FDB_BASE_URL/$FDB_VERSION/$name"
  local status

  # Probe first: a missing package fails right away with an explicit error
  # instead of after five retries on a 404.
  status="$(http_status "$url")"
  case "$status" in
    200) ;;
    404) die "FoundationDB $FDB_VERSION: package $name not found ($url). Check that this version exists and publishes this package." ;;
    # Anything else may be transient: let the download retry it.
    *) echo "Unexpected HTTP status $status for $url, trying to download anyway" ;;
  esac

  echo "Downloading $url"
  download "$url" "$WORKDIR/$name"
  verify_checksum "$name"
}

install_linux() {
  command -v dpkg >/dev/null 2>&1 ||
    die "Only Debian-based Linux distributions are supported (dpkg not found)"

  local clients="foundationdb-clients_${FDB_VERSION}-1_amd64.deb"
  local server="foundationdb-server_${FDB_VERSION}-1_amd64.deb"

  fetch "$clients"
  fetch "$server"
  $SUDO dpkg -i "$WORKDIR/$clients"
  $SUDO dpkg -i "$WORKDIR/$server"
}

install_macos() {
  local arch
  case "$(uname -m)" in
    arm64) arch="arm64" ;;
    *) arch="x86_64" ;;
  esac

  local pkg="FoundationDB-${FDB_VERSION}_${arch}.pkg"

  fetch "$pkg"
  $SUDO installer -pkg "$WORKDIR/$pkg" -target /
}

echo "Installing FoundationDB $FDB_VERSION ($(uname -s))"
case "$(uname -s)" in
  Linux) install_linux ;;
  Darwin) install_macos ;;
  *) die "Unsupported OS: $(uname -s). Supported runners are Linux (Debian/Ubuntu) and macOS." ;;
esac
