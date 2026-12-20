#!/usr/bin/env bash
# Builds the current code, uploads it as a new release and switches the server to it:
#
#   deploy/deploy.sh
#
# The server migrates the database, points current at the new release and restarts
# each process in turn. If a migration fails, the running release keeps serving.
set -eo pipefail
cd "$(dirname "$0")/.."
CONFIG=${DEPLOY_CONFIG:-deploy/config.sh}
source "$CONFIG"

RELEASE=$(date +%Y%m%d%H%M%S)
BUILD=.local/deploy/$RELEASE
SSH_OPTIONS=(-o BatchMode=yes -o ControlMaster=auto -o ControlPath="/tmp/ssh-deploy-%C" -o ControlPersist=60)

log() { echo "[$(date +%H:%M:%S)] $*"; }
die() { echo "error: $*" >&2; exit 1; }
remote() { ssh "${SSH_OPTIONS[@]}" "$SERVER" "$@"; }

[ -f shard.lock ] || die "shard.lock is missing; run shards install"
[ -f shard.override.yml ] && die "remove shard.override.yml before deploying; it points at local paths"
shards check >/dev/null 2>&1 || shards install --frozen

# Files the release needs besides its binaries.
ASSETS=()
for path in runcobo.yml sqlc.yaml db/migrations public; do
  [ -e "$path" ] && ASSETS+=("$path")
done

mkdir -p "$BUILD"
trap 'rm -rf "$BUILD"' EXIT
REVISION=$(git rev-parse --short HEAD 2>/dev/null || echo unknown)
[ -n "$(git status --porcelain 2>/dev/null)" ] && REVISION="$REVISION (uncommitted changes)"

if [ "$MODE" = binary ]; then
  # Crystal compiles to an object file for the server and prints the command that links it.
  # The server runs those commands, so it needs cc and the libraries they name.
  compile() {
    local name=$1 main=$2
    log "compiling $name ($main) for $TARGET"
    crystal build "$main" --release --no-debug --cross-compile --target "$TARGET" -o "$BUILD/bin/$name" |
      grep '^cc ' |
      sed -E -e "s#$BUILD/##g" \
        -e 's# -fuse-ld=[^ ]+##g' \
        -e 's# -L[^ ]*/lib/crystal##g' \
        -e 's# -L/(opt/homebrew|usr/local/Cellar|usr/local/opt|Users|home)/[^ ]*##g' >>"$BUILD/link.sh"
  }
  mkdir -p "$BUILD/bin"
  compile web "$WEB_MAIN"
  for worker in "${WORKERS[@]}"; do
    compile "${worker%%:*}" "${worker#*:}"
  done
  [ -f sqlc.yaml ] && compile cobo lib/runcobo/src/cli.cr    # runs migrations on the server
  [ ${#ASSETS[@]} -gt 0 ] && tar -cf - "${ASSETS[@]}" | tar -xf - -C "$BUILD"
  echo "$REVISION" >"$BUILD/REVISION"

  log "uploading release $RELEASE"
  tar -C "$BUILD" -czf - . |
    remote "mkdir -p '$APP_DIR/releases/$RELEASE' && tar -xzf - -C '$APP_DIR/releases/$RELEASE'"
else
  IMAGE="$APP:$RELEASE"
  CONTEXT=$BUILD/context
  mkdir -p "$CONTEXT"
  tar -cf - shard.yml shard.lock src "${ASSETS[@]}" | tar -xf - -C "$CONTEXT"
  log "building image $IMAGE for $PLATFORM"
  docker build --platform "$PLATFORM" -f deploy/Dockerfile \
    --build-arg "WEB_MAIN=$WEB_MAIN" --build-arg "WORKERS=${WORKERS[*]}" -t "$IMAGE" "$CONTEXT"

  log "uploading image $IMAGE"
  docker save "$IMAGE" | gzip -1 | remote "gunzip | docker load >/dev/null"
  remote "mkdir -p '$APP_DIR/releases/$RELEASE' && echo '$IMAGE' >'$APP_DIR/releases/$RELEASE/IMAGE' && echo '$REVISION' >'$APP_DIR/releases/$RELEASE/REVISION'"
  docker rmi "$IMAGE" >/dev/null
fi

# The server always runs the deploy scripts and settings from this checkout.
scp -q "${SSH_OPTIONS[@]}" deploy/server.sh "$SERVER:$APP_DIR/deploy/"
scp -q "${SSH_OPTIONS[@]}" "$CONFIG" "$SERVER:$APP_DIR/deploy/config.sh"
remote "$APP_DIR/deploy/server.sh activate $RELEASE"
