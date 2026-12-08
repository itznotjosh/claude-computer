#!/bin/bash
# First-boot script for EC2 (called from user-data, runs as root).
# Inputs (environment): REPO, BRANCH, INIT_MCP_TOKEN, INIT_ANTHROPIC_API_KEY, PUBLIC_IP
# Log: /var/log/claude-computer-bootstrap.log
set -euo pipefail
exec >>/var/log/claude-computer-bootstrap.log 2>&1
echo "=== bootstrap $(date -Is)"

REPO=${REPO:-https://github.com/itznotjosh/claude-computer.git}
BRANCH=${BRANCH:-main}
DIR=/opt/claude-computer

if command -v dnf >/dev/null; then dnf install -y -q git openssl; else apt-get update -q && apt-get install -y -q git openssl; fi

if [ ! -d "$DIR/.git" ]; then
  git clone --depth 1 -b "$BRANCH" "$REPO" "$DIR"
fi
cd "$DIR"
chmod +x deploy/*.sh docker/*.sh claude-pc

# Wait until the Elastic IP is attached, so the HTTPS certificate is issued for it.
if [ -n "${PUBLIC_IP:-}" ]; then
  for _ in $(seq 1 60); do
    T=$(curl -fsS -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 60' || true)
    NOW=$(curl -fsS -H "X-aws-ec2-metadata-token: $T" http://169.254.169.254/latest/meta-data/public-ipv4 || true)
    [ "$NOW" = "$PUBLIC_IP" ] && break
    sleep 5
  done
fi

INIT_MCP_TOKEN="${INIT_MCP_TOKEN:-}" INIT_ANTHROPIC_API_KEY="${INIT_ANTHROPIC_API_KEY:-}" \
  PUBLIC_IP="${PUBLIC_IP:-}" bash deploy/setup.sh </dev/null

echo "=== bootstrap done $(date -Is)"
