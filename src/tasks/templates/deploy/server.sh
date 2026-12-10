#!/usr/bin/env bash
# Runs on the server. deploy.sh and rollback.sh call it over ssh, and you can run it there by hand:
#
#   APP_DIR/deploy/server.sh releases           list releases, marking the current one
#   APP_DIR/deploy/server.sh restart            restart every process of the current release
#   APP_DIR/deploy/server.sh rollback [RELEASE] switch to the previous (or given) release and restart
#   APP_DIR/deploy/server.sh activate RELEASE   finish an uploaded release: migrate, switch, restart
set -euo pipefail
cd "$(dirname "$0")"
source ./config.sh
cd "$APP_DIR"

log() { echo "[$(date +%H:%M:%S)] $*"; }
die() { echo "error: $*" >&2; exit 1; }

current_release() { basename "$(readlink -f current 2>/dev/null)" 2>/dev/null || true; }
releases() { ls -1 releases 2>/dev/null | sort; }

# Keeps two deploys or rollbacks from running at once.
lock() {
  exec 9>"$APP_DIR/deploy.lock"
  flock -n 9 || die "another deploy or rollback is running"
}

wait_healthy() {
  local port=$1
  for _ in $(seq 1 60); do
    curl -fsS -o /dev/null --max-time 2 "http://127.0.0.1:${port}${HEALTH_PATH}" && return 0
    sleep 0.5
  done
  echo "error: the web process on port ${port} did not answer ${HEALTH_PATH} within 30s" >&2
  return 1
}

# Prepares an uploaded release directory so it can run.
build_release() {
  local dir=releases/$1
  if [ "$MODE" = binary ]; then
    # deploy.sh uploads object files and the link commands Crystal printed for them.
    log "linking binaries"
    (cd "$dir" && sh -e ./link.sh && rm -f ./link.sh bin/*.o)
    for shared in "${SHARED_DIRS[@]}"; do
      mkdir -p "shared/$shared" "$(dirname "$dir/$shared")"
      rm -rf "${dir:?}/$shared"
      ln -s "$APP_DIR/shared/$shared" "$dir/$shared"
    done
  fi
}

migrate() {
  local dir=releases/$1
  if [ "$MODE" = binary ]; then
    [ -x "$dir/bin/cobo" ] || return 0    # built only for projects with a database (sqlc.yaml)
    log "migrating the database"
    (
      set -a; source "$APP_DIR/shared/production.env"; set +a
      export PRODUCTION_DATABASE_URL=${PRODUCTION_DATABASE_URL:-${DATABASE_URL:-}}
      export PATH="$APP_DIR/shared/bin:$PATH"     # dbmate installed by setup.sh
      cd "$dir" && ./bin/cobo db migrate production --wait
    )
  else
    docker run --rm --entrypoint test "$(cat "$dir/IMAGE")" -x /app/bin/cobo || return 0
    log "migrating the database"
    docker run --rm --network host --env-file shared/production.env \
      "$(cat "$dir/IMAGE")" sh -c 'PRODUCTION_DATABASE_URL=${PRODUCTION_DATABASE_URL:-$DATABASE_URL} exec bin/cobo db migrate production --wait'
  fi
}

# Restarts one process. NAME is a web port or a worker name.
restart_one() {
  local kind=$1 name=$2
  if [ "$MODE" = binary ]; then
    local unit="${APP}@${name}"
    [ "$kind" = worker ] && unit="${APP}-worker@${name}"
    sudo -n systemctl enable -q "$unit" && sudo -n systemctl restart "$unit"
  else
    local container="${APP}-${name}" command="/app/bin/${name}" options=()
    if [ "$kind" = web ]; then
      container="${APP}-web-${name}" command="/app/bin/web"
      options+=(-e "PORT=${name}")
    fi
    for shared in "${SHARED_DIRS[@]}"; do
      mkdir -p "shared/$shared"
      options+=(-v "$APP_DIR/shared/$shared:/app/$shared")
    done
    # docker stop sends SIGTERM and waits for in-flight requests and jobs to finish.
    docker stop -t 35 "$container" >/dev/null 2>&1 || true
    docker rm "$container" >/dev/null 2>&1 || true
    # Run as the deploy user so files written to shared directories belong to it.
    docker run -d --name "$container" --restart unless-stopped --network host --user "$(id -u):$(id -g)" \
      --env-file shared/production.env -e HOST=127.0.0.1 \
      "${options[@]}" "$(cat current/IMAGE)" "$command" >/dev/null
  fi
}

# One process at a time, so the other web ports keep serving. Returns 1 when a process fails.
restart() {
  [ -n "$(current_release)" ] || die "nothing deployed yet"
  for port in "${WEB_PORTS[@]}"; do
    log "restarting web :${port}"
    restart_one web "$port" || return 1
    wait_healthy "$port" || return 1
  done
  for worker in "${WORKERS[@]}"; do
    log "restarting ${worker%%:*}"
    restart_one worker "${worker%%:*}" || return 1
  done
}

switch_to() {
  ln -sfn "$APP_DIR/releases/$1" current.tmp
  mv -T current.tmp current
  log "current release: $1"
}

# Deletes a release directory and, in docker mode, its image.
remove_release() {
  if [ "$MODE" = docker ] && [ -f "releases/$1/IMAGE" ]; then
    docker rmi "$(cat "releases/$1/IMAGE")" >/dev/null 2>&1 || true
  fi
  rm -rf "releases/${1:?}"
}

cleanup() {
  local old current
  current=$(current_release)
  for old in $(releases | head -n "-${KEEP_RELEASES}"); do
    [ "$old" = "$current" ] || remove_release "$old"
  done
}

case "${1:-}" in
  activate)
    release=${2:?usage: server.sh activate RELEASE}
    [ -d "releases/$release" ] || die "releases/$release was not uploaded"
    lock
    # A release that can't be built or migrated is removed; the running release is untouched.
    build_release "$release" || { remove_release "$release"; die "release $release could not be built"; }
    migrate "$release" || { remove_release "$release"; die "migration failed; release $release removed"; }
    previous=$(current_release)
    switch_to "$release"
    if ! restart; then
      if [ -n "$previous" ]; then
        log "switching back to $previous"
        switch_to "$previous"
        restart || true
      fi
      remove_release "$release"
      die "release $release failed to start and was removed; current release: ${previous:-none}"
    fi
    cleanup
    log "deployed $release"
    ;;
  restart)
    lock
    restart || die "restart failed"
    ;;
  rollback)
    lock
    current=$(current_release)
    target=${2:-$(releases | grep -B1 -x "$current" | head -n1)}
    [ -n "$target" ] && [ "$target" != "$current" ] || die "no earlier release to roll back to"
    [ -d "releases/$target" ] || die "unknown release: $target"
    switch_to "$target"
    restart || die "release $target failed to start"
    log "rolled back to $target (the database is not rolled back)"
    ;;
  releases)
    current=$(current_release)
    for release in $(releases); do
      [ "$release" = "$current" ] && echo "* $release (current)" || echo "  $release"
    done
    ;;
  *)
    sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'
    exit 1
    ;;
esac
