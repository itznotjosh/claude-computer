#!/usr/bin/env bash
# Host side of the control channel. systemd runs this (as root) whenever the
# computer drops a request in control/request. Only these actions exist:
#   update       git pull + rebuild + restart
#   restart      restart the computer container
#   configure    set whitelisted .env keys (lines KEY=VALUE after the first line), then apply
# The container cannot run anything else on the host.
set -uo pipefail
DIR="$(cd "$(dirname "$0")/.." && pwd)"
C="$DIR/control"
REQ="$C/request"
[ -f "$REQ" ] || exit 0

WORK="$C/.processing"
mv -f "$REQ" "$WORK"
chmod 600 "$WORK"
action=$(head -1 "$WORK" | tr -cd 'a-z_')
cd "$DIR" || exit 1

ALLOWED_KEYS="ANTHROPIC_API_KEY AGENT_MODEL AGENT_MAX_STEPS HUMAN_MOUSE START_URL TZ MCP_TOKEN VNC_PASSWORD"
DC="docker compose"; [ -f .local-mode ] && PROFILE="" || PROFILE="--profile public"

set_env() {
  local key=$1 val=$2
  touch .env
  if grep -q "^${key}=" .env; then
    KEY="$key" VAL="$val" awk 'BEGIN{FS=OFS="="} $1==ENVIRON["KEY"]{print ENVIRON["KEY"]"="ENVIRON["VAL"]; next} {print}' .env > .env.tmp && mv .env.tmp .env
  else
    printf '%s=%s\n' "$key" "$val" >> .env
  fi
  chmod 600 .env
}

out=$(mktemp)
ok=true
{
  echo "== $(date -Is) $action"
  case "$action" in
    update)
      git fetch --depth 1 origin && git reset --hard "origin/$(git rev-parse --abbrev-ref HEAD)" \
        && chmod +x deploy/*.sh docker/*.sh claude-pc \
        && bash deploy/install-control.sh \
        && $DC $PROFILE up -d --build --remove-orphans || ok=false
      ;;
    restart)
      $DC $PROFILE restart computer || ok=false
      ;;
    configure)
      changed=""
      while IFS= read -r line; do
        key=${line%%=*}; val=${line#*=}
        [ -z "$key" ] && continue
        case " $ALLOWED_KEYS " in
          *" $key "*)
            val=$(printf '%s' "$val" | tr -d '\r\n')
            set_env "$key" "$val"; changed="$changed $key" ;;
          *) echo "refused key: $key"; ok=false ;;
        esac
      done < <(tail -n +2 "$WORK")
      echo "set:${changed:- nothing}"
      # Recreates whatever uses changed settings (computer, and caddy for MCP_TOKEN).
      $DC $PROFILE up -d || ok=false
      ;;
    *)
      echo "unknown action: $action"; ok=false ;;
  esac
} > "$out" 2>&1

rm -f "$WORK"
git rev-parse --short HEAD > "$C/version" 2>/dev/null || true
{
  echo "action=$action"
  echo "ok=$ok"
  echo "finished=$(date -Is)"
  echo "--- output (last 40 lines)"
  tail -n 40 "$out"
} > "$C/last-result"
cat "$out" >> "$C/control.log"
rm -f "$out"
chown 1000:1000 "$C"/last-result "$C"/version "$C"/control.log 2>/dev/null || true
