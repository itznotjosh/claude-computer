#!/usr/bin/env bash
# Installs the systemd units that run deploy/control.sh when the computer
# drops a request in control/. Run as root (setup.sh does this).
set -euo pipefail
DIR="$(cd "$(dirname "$0")/.." && pwd)"

mkdir -p "$DIR/control"
chown 1000:1000 "$DIR/control"   # the desktop user inside the container is uid 1000
chmod 750 "$DIR/control"

[ -d /run/systemd/system ] || { echo "No systemd: chat-side update/restart/configure disabled." >&2; exit 0; }

cat > /etc/systemd/system/claude-computer-control.service <<EOF
[Unit]
Description=Claude Computer: carry out a request from the computer
After=docker.service

[Service]
Type=oneshot
ExecStart=/bin/bash $DIR/deploy/control.sh
EOF

cat > /etc/systemd/system/claude-computer-control.path <<EOF
[Unit]
Description=Claude Computer: watch for requests from the computer

[Path]
PathExists=$DIR/control/request
Unit=claude-computer-control.service

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now claude-computer-control.path >/dev/null 2>&1
git -C "$DIR" rev-parse --short HEAD > "$DIR/control/version" 2>/dev/null || true
chown 1000:1000 "$DIR/control/version" 2>/dev/null || true
