#!/bin/bash
# Runs as root at container start: prepares the desktop user, then starts everything.
set -e
U=claude
H=/home/$U

mkdir -p "$H/Downloads" "$H/Documents" "$H/tasks" "$H/.vnc" "$H/.config/google-chrome/Default"
mkdir -p /tmp/.ICE-unix /tmp/.X11-unix && chmod 1777 /tmp/.ICE-unix /tmp/.X11-unix
export NO_AT_BRIDGE=1   # no accessibility bus in the container; silences warnings
[ -n "${TZ:-}" ] && [ -f "/usr/share/zoneinfo/$TZ" ] && ln -sf "/usr/share/zoneinfo/$TZ" /etc/localtime

# Live-viewer password (VNC passwords are limited to 8 characters).
x11vnc -storepasswd "${VNC_PASSWORD:-claude}" "$H/.vnc/passwd" >/dev/null 2>&1

# XFCE: use the default panel layout so no first-run dialog blocks the screen.
P="$H/.config/xfce4/xfconf/xfce-perchannel-xml"
if [ ! -f "$P/xfce4-panel.xml" ] && [ -f /etc/xdg/xfce4/panel/default.xml ]; then
  mkdir -p "$P" && cp /etc/xdg/xfce4/panel/default.xml "$P/xfce4-panel.xml"
fi

# Chrome: downloads go straight to ~/Downloads without a prompt (first run only).
PREF="$H/.config/google-chrome/Default/Preferences"
if [ ! -f "$PREF" ]; then
  cat > "$PREF" <<EOF
{"download":{"default_directory":"$H/Downloads","prompt_for_download":false,"directory_upgrade":true},
 "browser":{"has_seen_welcome_page":true,"check_default_browser":false},
 "session":{"restore_on_startup":1}}
EOF
fi
rm -f "$H/.config/google-chrome/Singleton"* 2>/dev/null || true

chown -R $U:$U "$H"

# Chrome's own sandbox needs user namespaces. Use it when the host allows it,
# otherwise fall back to --no-sandbox (the container is the isolation boundary).
if su -s /bin/sh $U -c "unshare --user --map-root-user true" >/dev/null 2>&1; then
  export CHROME_EXTRA_FLAGS="${CHROME_EXTRA_FLAGS:-}"
else
  export CHROME_EXTRA_FLAGS="--no-sandbox --test-type ${CHROME_EXTRA_FLAGS:-}"
fi

exec /usr/bin/supervisord -n -c /etc/supervisor/supervisord.conf
