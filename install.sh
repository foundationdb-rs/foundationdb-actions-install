#!/usr/bin/env bash
# Install FoundationDB from the official release packages.
#
# Driven by environment variables (set by action.yml):
#   FDB_VERSION  FoundationDB version, e.g. 7.3.69
#
# Kept compatible with bash 3.2, which is what macOS ships.
set -euo pipefail

FDB_VERSION="${FDB_VERSION:?FDB_VERSION is required}"
FDB_BASE_URL="https://github.com/apple/foundationdb/releases/download"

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

# fetch NAME: download $FDB_BASE_URL/$FDB_VERSION/NAME into $WORKDIR.
fetch() {
  local url="$FDB_BASE_URL/$FDB_VERSION/$1"
  echo "Downloading $url"
  curl --fail --silent --show-error --location --output "$WORKDIR/$1" "$url"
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
