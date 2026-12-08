#!/usr/bin/env bash
# Wait for the local FoundationDB cluster to be available and apply extra
# `configure` arguments to it.
#
# Driven by environment variables (set by action.yml):
#   FDB_CONFIGURE     extra arguments for `fdbcli --exec "configure ..."`,
#                     e.g. "tenant_mode=optional_experimental" (optional)
#   FDB_WAIT_TIMEOUT  seconds to wait for the database to be available,
#                     0 disables the wait (optional, default 60)
#   FDB_SERVER        "false" when only the client was installed: there is no
#                     local cluster, so nothing is waited for nor configured
#                     (optional, default "true")
#   FDB_CLUSTER_FILE  cluster file of the local cluster (optional, defaults to
#                     the one the packages install)
#
# Kept compatible with bash 3.2, which is what macOS ships.
set -euo pipefail

FDB_CONFIGURE="${FDB_CONFIGURE:-}"
FDB_WAIT_TIMEOUT="${FDB_WAIT_TIMEOUT:-60}"
FDB_CLUSTER_FILE="${FDB_CLUSTER_FILE:-}"
FDB_SERVER="${FDB_SERVER:-true}"

die() {
  echo "::error::$*" >&2
  exit 1
}

[[ "$FDB_WAIT_TIMEOUT" =~ ^[0-9]+$ ]] ||
  die "Invalid wait-timeout '$FDB_WAIT_TIMEOUT': expected a number of seconds, 0 disables the wait"

# The value is one `configure` command: refuse anything that would chain
# another fdbcli command after it.
case "$FDB_CONFIGURE" in
  *";"* | *$'\n'*) die "Invalid configure '$FDB_CONFIGURE': expected the arguments of a single fdbcli configure command, e.g. tenant_mode=optional_experimental" ;;
esac

if [ "$FDB_SERVER" = "false" ]; then
  [ -z "$FDB_CONFIGURE" ] ||
    echo "::warning::configure is ignored when server is false, there is no local cluster to configure"
  echo "Only the client is installed: no local cluster to wait for"
  exit 0
fi

if [ -z "$FDB_CLUSTER_FILE" ]; then
  case "$(uname -s)" in
    Darwin) FDB_CLUSTER_FILE="/usr/local/etc/foundationdb/fdb.cluster" ;;
    *) FDB_CLUSTER_FILE="/etc/foundationdb/fdb.cluster" ;;
  esac
fi

command -v fdbcli >/dev/null 2>&1 || die "fdbcli not found: FoundationDB is not installed"

# wait_for_database: poll until the cluster reports that the database is
# available. On timeout, print the detailed status and fail.
wait_for_database() {
  [ "$FDB_WAIT_TIMEOUT" -gt 0 ] || return 0

  local start=$SECONDS
  local deadline=$((SECONDS + FDB_WAIT_TIMEOUT))
  local status

  echo "Waiting up to ${FDB_WAIT_TIMEOUT}s for the database to be available"
  while :; do
    status="$(fdbcli -C "$FDB_CLUSTER_FILE" --exec "status minimal" --timeout 5 2>&1 || true)"
    case "$status" in
      *"The database is available"*)
        echo "The database is available (after $((SECONDS - start))s)"
        return 0
        ;;
    esac
    [ "$SECONDS" -lt "$deadline" ] || break
    sleep 1
  done

  echo "::group::fdbcli status details"
  echo "Last answer to 'status minimal': $status"
  fdbcli -C "$FDB_CLUSTER_FILE" --exec "status details" --timeout 10 || true
  echo "::endgroup::"
  die "FoundationDB was not available after ${FDB_WAIT_TIMEOUT}s (cluster file: $FDB_CLUSTER_FILE)"
}

wait_for_database

if [ -n "$FDB_CONFIGURE" ]; then
  echo "Configuring the database: configure $FDB_CONFIGURE"
  fdbcli -C "$FDB_CLUSTER_FILE" --exec "configure $FDB_CONFIGURE" --timeout 60 ||
    die "fdbcli configure $FDB_CONFIGURE failed"
  # A configuration change triggers a recovery: wait for it to finish.
  wait_for_database
fi
