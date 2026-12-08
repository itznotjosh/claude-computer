#!/usr/bin/env bash
# Sets up and starts the computer. Works on Amazon Linux 2023 (EC2), Ubuntu and
# Debian, or with --local on a Mac with Docker Desktop. Safe to re-run: it
# keeps existing secrets.
#
#   sudo bash deploy/setup.sh            # cloud VM: Docker + HTTPS via Caddy
#   bash deploy/setup.sh --local         # this machine: no public endpoint
#
# Optional inputs (environment): INIT_MCP_TOKEN, INIT_ANTHROPIC_API_KEY,
# PUBLIC_IP (else looked up). An API key piped on stdin also works:
#   printf %s "$ANTHROPIC_API_KEY" | sudo bash deploy/setup.sh
set -euo pipefail
cd "$(dirname "$0")/.."

MODE=public
[ "${1:-}" = "--local" ] && MODE=local

say() { printf '\033[1;36m==>\033[0m %s\n' "$*" >&2; }
SUDO=""; [ "$(id -u)" -ne 0 ] && [ "$MODE" = public ] && SUDO=sudo

set_env() {  # set_env KEY VALUE  (update or append in .env)
  local key=$1 val=$2
  if grep -q "^${key}=" .env; then
    KEY="$key" VAL="$val" awk 'BEGIN{FS=OFS="="} $1==ENVIRON["KEY"]{print ENVIRON["KEY"]"="ENVIRON["VAL"]; next} {print}' .env > .env.tmp && mv .env.tmp .env
  else
    printf '%s=%s\n' "$key" "$val" >> .env
  fi
}
get_env() { grep "^$1=" .env 2>/dev/null | head -1 | cut -d= -f2- ; }

install_compose_plugins() {
  # Amazon Linux ships Docker without the compose/buildx plugins.
  local dir=/usr/libexec/docker/cli-plugins arch
  arch=$(uname -m); [ "$arch" = aarch64 ] && arch=arm64 || arch=amd64
  $SUDO mkdir -p "$dir"
  if ! docker compose version >/dev/null 2>&1 && ! $SUDO docker compose version >/dev/null 2>&1; then
    say "Installing docker compose"
    $SUDO curl -fsSL -o "$dir/docker-compose" \
      "https://github.com/docker/compose/releases/latest/download/docker-compose-linux-$(uname -m)"
    $SUDO chmod +x "$dir/docker-compose"
  fi
  # Compose builds need buildx >= 0.17; Amazon Linux bundles an older one.
  local have
  have=$($SUDO docker buildx version 2>/dev/null | grep -oE 'v?[0-9]+\.[0-9]+\.[0-9]+' | head -1 | tr -d v)
  if [ -z "$have" ] || [ "$(printf '%s\n0.17.0\n' "$have" | sort -V | head -1)" != "0.17.0" ]; then
    say "Installing docker buildx (found: ${have:-none})"
    local v
    # The "latest" page redirects to .../releases/tag/vX.Y.Z
    v=$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/docker/buildx/releases/latest)
    v=${v##*/}
    case "$v" in v[0-9]*) ;; *) v=v0.19.3 ;; esac   # fallback: a known good release
    $SUDO curl -fsSL -o "$dir/docker-buildx" \
      "https://github.com/docker/buildx/releases/download/$v/buildx-$v.linux-$arch"
    $SUDO chmod +x "$dir/docker-buildx"
  fi
}

# 1. Docker
if [ "$MODE" = public ]; then
  if [ -f /etc/os-release ] && grep -qiE '^ID="?amzn' /etc/os-release; then
    if ! command -v docker >/dev/null 2>&1; then
      say "Installing Docker (Amazon Linux)"
      $SUDO dnf install -y -q docker git openssl
    fi
    $SUDO systemctl enable --now docker
    id ec2-user >/dev/null 2>&1 && $SUDO usermod -aG docker ec2-user || true
  elif ! command -v docker >/dev/null 2>&1; then
    say "Installing Docker"
    curl -fsSL https://get.docker.com | $SUDO sh
  fi
  install_compose_plugins
elif ! command -v docker >/dev/null 2>&1; then
  echo "Install Docker Desktop first: https://www.docker.com/products/docker-desktop/" >&2; exit 1
fi
DOCKER="docker"
docker info >/dev/null 2>&1 || DOCKER="sudo docker"

# 2. Secrets
[ -f .env ] || cp .env.example .env
[ -n "${INIT_MCP_TOKEN:-}" ] && [ -z "$(get_env MCP_TOKEN)" ] && set_env MCP_TOKEN "$INIT_MCP_TOKEN"
[ -n "$(get_env MCP_TOKEN)" ]    || set_env MCP_TOKEN "$(openssl rand -hex 24)"
[ -n "$(get_env VNC_PASSWORD)" ] || set_env VNC_PASSWORD "$(openssl rand -hex 4)"
[ -n "${INIT_ANTHROPIC_API_KEY:-}" ] && set_env ANTHROPIC_API_KEY "$INIT_ANTHROPIC_API_KEY"
if [ ! -t 0 ]; then
  KEY_IN=$(cat || true)
  [ -n "$KEY_IN" ] && set_env ANTHROPIC_API_KEY "$KEY_IN" && say "Saved Anthropic API key"
fi

# 3. Public hostname (HTTPS needs one; sslip.io maps 1-2-3-4.sslip.io -> 1.2.3.4)
if [ "$MODE" = public ]; then
  if [ -z "$(get_env DOMAIN)" ]; then
    IP=${PUBLIC_IP:-$(curl -fsS4 https://checkip.amazonaws.com || curl -fsS4 https://api.ipify.org)}
    IP=$(echo "$IP" | tr -d '[:space:]')
    set_env DOMAIN "$(echo "$IP" | tr . -).sslip.io"
  fi
  if command -v ufw >/dev/null && $SUDO ufw status 2>/dev/null | grep -q "Status: active"; then
    $SUDO ufw allow 80/tcp >/dev/null; $SUDO ufw allow 443/tcp >/dev/null
  fi
  rm -f .local-mode
else
  touch .local-mode
fi
chmod 600 .env

# 4. Control channel: lets Claude update/restart/configure from chat
if [ "$MODE" = public ]; then
  $SUDO bash deploy/install-control.sh
else
  mkdir -p control
fi

# 5. Build and start
say "Building and starting the computer (first build takes a few minutes)"
if [ "$MODE" = public ]; then
  $DOCKER compose --profile public up -d --build
else
  $DOCKER compose up -d --build computer
fi

say "Waiting for it to come up"
for _ in $(seq 1 90); do
  curl -fsS http://127.0.0.1:8000/health >/dev/null 2>&1 && break
  sleep 2
done
curl -fsS http://127.0.0.1:8000/health >/dev/null || { echo "Server did not start. See: $DOCKER compose logs computer" >&2; exit 1; }

TOKEN=$(get_env MCP_TOKEN)
if [ "$MODE" = public ]; then
  URL="https://$(get_env DOMAIN)/$TOKEN/mcp"
else
  URL="http://localhost:8000/$TOKEN/mcp"
fi
say "Ready"
echo "CONNECTOR_URL=$URL"
