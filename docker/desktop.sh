#!/bin/bash
# Starts the XFCE desktop on :1, then opens Chrome once.
until xdpyinfo -display :1 >/dev/null 2>&1; do sleep 0.3; done
xset -display :1 s off -dpms 2>/dev/null || true   # never blank the screen

(
  # Open Chrome after the desktop has drawn.
  sleep 4
  google-chrome --no-first-run --no-default-browser-check --disable-dev-shm-usage \
    --password-store=basic --start-maximized --window-position=0,0 \
    --window-size="${SCREEN_WIDTH:-1280},${SCREEN_HEIGHT:-800}" \
    --user-data-dir="$HOME/.config/google-chrome" $CHROME_EXTRA_FLAGS \
    "${START_URL:-https://www.google.com}" >/dev/null 2>&1 &
) &

exec dbus-launch --exit-with-session startxfce4
