#!/usr/bin/env bash
# Prepares the server once, before the first deploy. Safe to run again after changing
# deploy/config.sh (or the file DEPLOY_CONFIG names), its NGINX_CONF or the service files:
#
#   deploy/setup.sh
#
# It asks for the sudo password on the server if one is needed, then:
#   - creates APP_DIR with releases/, shared/ and an empty shared/production.env
#   - binary mode: installs the systemd services and lets the deploy user restart them
#   - docker mode: checks that the deploy user can run docker
#   - installs deploy/nginx.conf as the nginx site and reloads nginx
#
# The bottom half of this file runs on the server.
set -eo pipefail

DBMATE_VERSION={{dbmate_version}}
DBMATE_SHA256_AMD64={{dbmate_amd64}}
DBMATE_SHA256_ARM64={{dbmate_arm64}}

# --- on this machine -------------------------------------------------------------------

local_setup() {
  cd "$(dirname "$0")/.."
  local config=${DEPLOY_CONFIG:-deploy/config.sh}
  source "$config"
  local stage="/tmp/${APP}-setup"
  local files=(deploy/setup.sh deploy/server.sh)

  if [ "$MODE" = binary ]; then
    files+=(deploy/web@.service deploy/worker@.service)
    # cobo db migrate runs dbmate on the server; fetch it here so the server needs no internet.
    if [ -f sqlc.yaml ]; then
      local arch=amd64 digest=$DBMATE_SHA256_AMD64
      case "$TARGET" in aarch64-* | arm64-*) arch=arm64 digest=$DBMATE_SHA256_ARM64 ;; esac
      local dbmate=.local/deploy/dbmate-linux-$arch
      if ! echo "$digest  $dbmate" | shasum -a 256 -c - >/dev/null 2>&1; then
        echo "Downloading dbmate $DBMATE_VERSION for linux-$arch"
        mkdir -p .local/deploy
        curl -fsSL -o "$dbmate" "https://github.com/amacneil/dbmate/releases/download/v$DBMATE_VERSION/dbmate-linux-$arch"
        echo "$digest  $dbmate" | shasum -a 256 -c - >/dev/null || { echo "error: dbmate checksum mismatch" >&2; exit 1; }
      fi
      files+=("$dbmate")
    fi
  fi

  ssh "$SERVER" "rm -rf '$stage' && mkdir -p '$stage'"
  scp -q "${files[@]}" "$SERVER:$stage/"
  scp -q "$config" "$SERVER:$stage/config.sh"
  scp -q "${NGINX_CONF:-deploy/nginx.conf}" "$SERVER:$stage/nginx.conf"
  ssh -t "$SERVER" "sudo bash '$stage/setup.sh' --on-server \"\$(id -un)\"; status=\$?; rm -rf '$stage'; exit \$status"
}

# --- on the server, as root ------------------------------------------------------------

server_setup() {
  local user=$1
  cd "$(dirname "$0")"
  source ./config.sh
  local stage=$PWD
  need() { command -v "$1" >/dev/null || { echo "error: $2" >&2; exit 1; }; }
  need curl "install curl (used for health checks)"
  need flock "install util-linux (provides flock)"
  need nginx "install nginx"

  echo "Creating $APP_DIR"
  install -d -o "$user" -g "$user" "$APP_DIR" "$APP_DIR/releases" "$APP_DIR/shared" "$APP_DIR/shared/bin" "$APP_DIR/deploy"
  install -o "$user" -g "$user" -m 755 server.sh "$APP_DIR/deploy/server.sh"
  install -o "$user" -g "$user" -m 644 config.sh "$APP_DIR/deploy/config.sh"
  if [ ! -f "$APP_DIR/shared/production.env" ]; then
    install -o "$user" -g "$user" -m 600 /dev/null "$APP_DIR/shared/production.env"
    printf '# KEY=value per line, without quotes. Read by every process and by migrations.\nDATABASE_URL=\n' >"$APP_DIR/shared/production.env"
    echo "Created $APP_DIR/shared/production.env; fill it in before the first deploy"
  fi

  if [ "$MODE" = binary ]; then
    need cc "install a C compiler and the libraries Crystal links against (on Debian/Ubuntu: apt install build-essential libgc-dev libpcre2-dev libssl-dev zlib1g-dev libyaml-dev libxml2-dev libgmp-dev)"
    need systemctl "binary mode needs systemd"
    for dbmate in dbmate-linux-*; do
      [ -f "$dbmate" ] && install -o "$user" -g "$user" -m 755 "$dbmate" "$APP_DIR/shared/bin/dbmate"
    done
    echo "Installing systemd services ${APP}@ and ${APP}-worker@"
    local template unit
    for template in web worker; do
      unit="${APP}-${template}@.service"
      [ "$template" = web ] && unit="${APP}@.service"
      sed -e "s#@APP@#$APP#g" -e "s#@USER@#$user#g" -e "s#@APP_DIR@#$APP_DIR#g" "$template@.service" >"/etc/systemd/system/$unit"
      chmod 644 "/etc/systemd/system/$unit"
    done
    systemctl daemon-reload
    # The deploy user may enable and restart these services, and nothing else, without a password.
    local systemctl sudoers="/etc/sudoers.d/${APP}-deploy"
    systemctl=$(command -v systemctl)
    {
      echo "$user ALL=(root) NOPASSWD: $systemctl enable -q ${APP}@*, $systemctl restart ${APP}@*"
      echo "$user ALL=(root) NOPASSWD: $systemctl enable -q ${APP}-worker@*, $systemctl restart ${APP}-worker@*"
    } >"$sudoers.tmp"
    chmod 440 "$sudoers.tmp"
    visudo -cqf "$sudoers.tmp" && mv "$sudoers.tmp" "$sudoers"
  else
    need docker "install docker"
    if ! su "$user" -s /bin/sh -c 'docker info' >/dev/null 2>&1; then
      usermod -aG docker "$user"
      echo "Added $user to the docker group (equivalent to root access); log in again for it to apply"
    fi
  fi

  echo "Installing nginx site /etc/nginx/conf.d/${APP}.conf"
  for port in "${WEB_PORTS[@]}"; do
    grep -q "127.0.0.1:${port}[ ;]" "$stage/nginx.conf" || { echo "error: deploy/nginx.conf has no upstream for port $port" >&2; exit 1; }
  done
  install -m 644 "$stage/nginx.conf" "/etc/nginx/conf.d/${APP}.conf"
  nginx -t
  systemctl reload nginx
  echo "Server ready. Next: fill in $APP_DIR/shared/production.env, then run deploy/deploy.sh"
}

if [ "${1:-}" = --on-server ]; then
  server_setup "$2"
else
  local_setup
fi
