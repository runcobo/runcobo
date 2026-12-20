#!/usr/bin/env bash
# Switches the server back to an earlier release and restarts each process in turn:
#
#   deploy/rollback.sh            back to the release before the current one
#   deploy/rollback.sh RELEASE    back to a specific release
#   deploy/rollback.sh --list     list releases on the server
#
# The database stays as it is; ship a corrective migration if the schema must change back.
set -eo pipefail
cd "$(dirname "$0")/.."
source "${DEPLOY_CONFIG:-deploy/config.sh}"

if [ "${1:-}" = --list ]; then
  exec ssh -o BatchMode=yes "$SERVER" "$APP_DIR/deploy/server.sh releases"
fi
exec ssh -o BatchMode=yes "$SERVER" "$APP_DIR/deploy/server.sh rollback $(printf %q "${1:-}")"
