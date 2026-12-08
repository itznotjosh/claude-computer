# claude-computer: an Ubuntu desktop with Google Chrome that Claude operates.
FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=en_US.UTF-8 \
    LC_ALL=en_US.UTF-8 \
    DISPLAY=:1 \
    SCREEN_WIDTH=1280 \
    SCREEN_HEIGHT=800

# Desktop (Xvfb + XFCE), hands (xdotool), live viewer (x11vnc + noVNC), fonts.
RUN apt-get update && apt-get install -y --no-install-recommends \
      xvfb x11-utils x11-xserver-utils xauth dbus-x11 xdotool xclip \
      xfce4-session xfwm4 xfdesktop4 xfce4-panel xfce4-settings xfconf \
      xfce4-terminal thunar adwaita-icon-theme \
      x11vnc novnc websockify supervisor \
      python3 python3-venv \
      ca-certificates curl wget gnupg sudo locales tzdata unzip uidmap \
      fonts-liberation fonts-dejavu-core fonts-noto-color-emoji fonts-noto-cjk \
    && locale-gen en_US.UTF-8 \
    && wget -q -O /tmp/chrome.deb https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb \
    && apt-get install -y --no-install-recommends /tmp/chrome.deb \
    && rm -f /tmp/chrome.deb \
    && rm -rf /var/lib/apt/lists/*

# The person at the desk.
RUN (userdel -r ubuntu 2>/dev/null || true) \
    && useradd -m -u 1000 -s /bin/bash claude

COPY computer/requirements.txt /opt/computer/requirements.txt
RUN python3 -m venv /opt/venv \
    && /opt/venv/bin/pip install --no-cache-dir -r /opt/computer/requirements.txt

COPY computer/ /opt/computer/
COPY docker/ /opt/docker/
RUN chmod +x /opt/docker/*.sh \
    && cp /opt/docker/supervisord.conf /etc/supervisor/conf.d/computer.conf

EXPOSE 8000 6080
HEALTHCHECK --interval=30s --timeout=5s --start-period=40s \
  CMD curl -fsS http://localhost:8000/health || exit 1

ENTRYPOINT ["/opt/docker/entrypoint.sh"]
