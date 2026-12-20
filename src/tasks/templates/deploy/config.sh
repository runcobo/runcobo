# shellcheck disable=SC2034  # variables used by the scripts that source this file
# Deployment settings, read by every script in deploy/.
# Edit freely: these are plain shell variables.
# To deploy one codebase as several services, copy this file per service (e.g.
# deploy/api.sh with its own APP, WEB_MAIN and ports) and run the scripts with
# DEPLOY_CONFIG=deploy/api.sh deploy/setup.sh (then deploy.sh, rollback.sh).

APP={{app}}                 # names the systemd services, containers, images and nginx site
SERVER=deploy@example.com   # ssh destination; the user needs sudo for setup.sh only
APP_DIR=/opt/{{app}}        # releases/, shared/ and current live here on the server

# binary: cross-compile here, link on the server, run with systemd (like Capistrano)
# docker: build an image here, load it on the server, run it with docker
MODE={{mode}}

WEB_MAIN=src/main.cr        # the web server's entry file
WEB_PORTS=(3001 3002)       # one web process per port; nginx balances between them
                            # (when you change ports, update deploy/nginx.conf too)
HEALTH_PATH=/healthcheck    # each web process must answer 200 here before the next restarts
NGINX_CONF=deploy/nginx.conf  # the nginx site for this service

# Background processes such as job workers, as NAME:ENTRY_FILE.
# Each runs as its own service or container and isn't exposed through nginx.
WORKERS=()                  # e.g. WORKERS=(worker:src/worker.cr scheduler:src/scheduler.cr)

# Directories kept across releases, relative to the app root (e.g. public/uploads).
SHARED_DIRS=()

KEEP_RELEASES=5

TARGET=x86_64-linux-gnu     # binary mode: target triple (aarch64-linux-gnu for ARM servers)
PLATFORM=linux/amd64        # docker mode: image platform (linux/arm64 for ARM servers)
