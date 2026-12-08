#!/usr/bin/env bash
# Install FoundationDB from the official release packages.
#
# Driven by environment variables (set by action.yml):
#   FDB_VERSION           FoundationDB version, e.g. 7.3.81
#   FDB_BASE_URL          where the release packages are downloaded from,
#                         /<version>/<package> is appended to it (optional)
#   FDB_INSTALL_SERVER    "false" installs only the client (library, headers,
#                         tools) on Linux, without fdbserver and without a
#                         local cluster (optional, default "true")
#   FDB_REQUIRE_CHECKSUM  "true" turns a release without a .sha256 file into an
#                         error instead of a warning (optional, used by CI)
#
# Kept compatible with bash 3.2, which is what macOS ships.
set -euo pipefail

FDB_VERSION="${FDB_VERSION:?FDB_VERSION is required}"
FDB_BASE_URL="${FDB_BASE_URL:-https://github.com/apple/foundationdb/releases/download}"
FDB_BASE_URL="${FDB_BASE_URL%/}"
FDB_INSTALL_SERVER="${FDB_INSTALL_SERVER:-true}"
FDB_REQUIRE_CHECKSUM="${FDB_REQUIRE_CHECKSUM:-false}"

die() {
  echo "::error::$*" >&2
  exit 1
}

# The version ends up in URLs and file names: accept nothing but MAJOR.MINOR.PATCH.
[[ "$FDB_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
  die "Invalid FoundationDB version '$FDB_VERSION': expected MAJOR.MINOR.PATCH, e.g. 7.3.81"

case "$FDB_INSTALL_SERVER" in
  true | false) ;;
  *) die "Invalid server '$FDB_INSTALL_SERVER': expected true or false" ;;
esac

# Containers usually run as root and have no sudo.
if [ "$(id -u)" -eq 0 ]; then
  SUDO=""
else
  command -v sudo >/dev/null 2>&1 ||
    die "Installing FoundationDB needs root: run as root or install sudo"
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
# its checksum. Callers probe NAME with http_status first, so that a missing
# package fails right away with an explicit error instead of after five
# retries on a 404.
fetch() {
  local name="$1"
  local url="$FDB_BASE_URL/$FDB_VERSION/$name"

  echo "Downloading $url"
  download "$url" "$WORKDIR/$name"
  verify_checksum "$name"
}

# package_status NAME: print the HTTP status of package NAME of the release.
package_status() {
  http_status "$FDB_BASE_URL/$FDB_VERSION/$1"
}

# Which packages a release ships is never derived from the version number: the
# asset names are probed, so that future releases keep working.

install_linux() {
  command -v dpkg >/dev/null 2>&1 ||
    die "Only Debian-based Linux distributions are supported (dpkg not found)"

  local arch
  case "$(uname -m)" in
    x86_64 | amd64) arch="amd64" ;;
    aarch64 | arm64) arch="aarch64" ;;
    *) die "Unsupported Linux architecture: $(uname -m). FoundationDB publishes packages for x86_64 and aarch64." ;;
  esac

  local clients="foundationdb-clients_${FDB_VERSION}-1_${arch}.deb"
  local server="foundationdb-server_${FDB_VERSION}-1_${arch}.deb"
  local packages="$clients"
  [ "$FDB_INSTALL_SERVER" != "true" ] || packages="$clients $server"
  local name status

  for name in $packages; do
    status="$(package_status "$name")"
    case "$status" in
      200) ;;
      404)
        if [ "$arch" = "aarch64" ] &&
          [ "$(package_status "foundationdb-clients_${FDB_VERSION}-1_amd64.deb")" = "200" ]; then
          die "FoundationDB $FDB_VERSION only ships x86_64 Linux packages ($name not found in $FDB_BASE_URL/$FDB_VERSION). Use an x86_64 runner or a release that publishes aarch64 packages (7.3+)."
        fi
        die "FoundationDB $FDB_VERSION: package $name not found ($FDB_BASE_URL/$FDB_VERSION/$name). Check that this version exists and publishes this package."
        ;;
      # Anything else may be transient: let the download retry it.
      *) echo "Unexpected HTTP status $status for $name, trying to download anyway" ;;
    esac
  done

  if [ "$FDB_INSTALL_SERVER" = "true" ]; then
    echo "Installing FoundationDB $FDB_VERSION (linux/$arch)"
  else
    echo "Installing the FoundationDB $FDB_VERSION client only (linux/$arch)"
  fi
  for name in $packages; do
    fetch "$name"
  done
  for name in $packages; do
    $SUDO dpkg -i "$WORKDIR/$name"
  done
}

install_macos() {
  local arch
  case "$(uname -m)" in
    arm64) arch="arm64" ;;
    x86_64) arch="x86_64" ;;
    *) die "Unsupported macOS architecture: $(uname -m)" ;;
  esac

  # Recent releases publish one package per architecture, older ones a single
  # Intel-only package.
  # The macOS package bundles the client and the server.
  if [ "$FDB_INSTALL_SERVER" != "true" ]; then
    echo "::warning::server: false is ignored on macOS, the package always installs the server"
    FDB_INSTALL_SERVER="true"
  fi

  local pkg="FoundationDB-${FDB_VERSION}_${arch}.pkg"
  local legacy="FoundationDB-${FDB_VERSION}.pkg"
  local status

  status="$(package_status "$pkg")"
  case "$status" in
    200) ;;
    404)
      status="$(package_status "$legacy")"
      case "$status" in
        200)
          [ "$arch" = "x86_64" ] ||
            die "FoundationDB $FDB_VERSION only ships an Intel macOS package ($pkg not found, only $legacy). Use an Intel runner (e.g. macos-15-intel) or FoundationDB 7.1+."
          pkg="$legacy"
          ;;
        404) die "FoundationDB $FDB_VERSION: no macOS package found ($pkg and $legacy not found in $FDB_BASE_URL/$FDB_VERSION). Check that this version exists and publishes a macOS package." ;;
        *) die "Could not check $FDB_BASE_URL/$FDB_VERSION/$legacy (HTTP status $status)" ;;
      esac
      ;;
    # Anything else may be transient: let the download retry it.
    *) echo "Unexpected HTTP status $status for $pkg, trying to download anyway" ;;
  esac

  echo "Installing FoundationDB $FDB_VERSION (macos/$arch)"
  fetch "$pkg"
  $SUDO installer -pkg "$WORKDIR/$pkg" -target /
}

command -v curl >/dev/null 2>&1 || die "curl is required to download FoundationDB"

case "$(uname -s)" in
  Linux)
    install_linux
    CLUSTER_FILE="/etc/foundationdb/fdb.cluster"
    ;;
  Darwin)
    install_macos
    CLUSTER_FILE="/usr/local/etc/foundationdb/fdb.cluster"
    ;;
  *) die "Unsupported OS: $(uname -s). Supported runners are Linux (Debian/Ubuntu) and macOS." ;;
esac

# Outputs of the step: version and cluster-file are outputs of the action,
# server tells the next step whether there is a local cluster to wait for.
if [ -n "${GITHUB_OUTPUT:-}" ]; then
  {
    echo "version=$FDB_VERSION"
    echo "cluster-file=$CLUSTER_FILE"
    echo "server=$FDB_INSTALL_SERVER"
  } >>"$GITHUB_OUTPUT"
fi
