"""The "hands": low-level control of the X11 desktop.

Everything Claude does on the computer goes through this module: it moves the
mouse, clicks, types, presses keys, scrolls and takes screenshots, exactly the
way a person at a keyboard and mouse would. It drives the display with
xdotool and captures it with mss, so it works with any app on screen, not just
the browser.
"""
from __future__ import annotations

import io
import math
import os
import random
import shutil
import subprocess
import time

import mss
from PIL import Image, ImageDraw

DISPLAY = os.environ.get("DISPLAY", ":1")
WIDTH = int(os.environ.get("SCREEN_WIDTH", "1280"))
HEIGHT = int(os.environ.get("SCREEN_HEIGHT", "800"))
# Move the pointer along a curved, eased path instead of teleporting it.
HUMAN_MOUSE = os.environ.get("HUMAN_MOUSE", "1") == "1"
TYPE_DELAY_MS = int(os.environ.get("TYPE_DELAY_MS", "12"))
SETTLE_SECONDS = float(os.environ.get("SETTLE_SECONDS", "0.6"))

CHROME_BIN = os.environ.get("CHROME_BIN") or shutil.which("google-chrome") or "google-chrome"
CHROME_FLAGS = [
    "--no-first-run",
    "--no-default-browser-check",
    "--disable-dev-shm-usage",
    "--password-store=basic",
    "--start-maximized",
    f"--window-size={WIDTH},{HEIGHT}",
    "--window-position=0,0",
    f"--user-data-dir={os.path.expanduser('~/.config/google-chrome')}",
] + os.environ.get("CHROME_EXTRA_FLAGS", "").split()

MODIFIERS = {"shift": "shift", "ctrl": "ctrl", "control": "ctrl", "alt": "alt",
             "super": "super", "meta": "super", "cmd": "super", "win": "super"}

# Friendly key names -> xdotool keysyms.
KEY_ALIASES = {
    "enter": "Return", "return": "Return", "esc": "Escape", "escape": "Escape",
    "tab": "Tab", "space": "space", "backspace": "BackSpace", "delete": "Delete",
    "del": "Delete", "up": "Up", "down": "Down", "left": "Left", "right": "Right",
    "home": "Home", "end": "End", "pageup": "Page_Up", "page_up": "Page_Up",
    "pagedown": "Page_Down", "page_down": "Page_Down", "insert": "Insert",
    "control": "ctrl", "cmd": "super", "win": "super", "meta": "super",
}


class DesktopError(RuntimeError):
    pass


def _env() -> dict:
    env = dict(os.environ)
    env["DISPLAY"] = DISPLAY
    return env


def xdotool(*args: str, timeout: float = 30) -> str:
    proc = subprocess.run(["xdotool", *args], env=_env(), capture_output=True,
                          text=True, timeout=timeout)
    if proc.returncode != 0:
        raise DesktopError(f"xdotool {' '.join(args)} failed: {proc.stderr.strip()}")
    return proc.stdout.strip()


def _check_xy(x: int, y: int) -> tuple[int, int]:
    x, y = int(round(x)), int(round(y))
    if not (0 <= x < WIDTH and 0 <= y < HEIGHT):
        raise DesktopError(f"({x}, {y}) is off screen; the screen is {WIDTH}x{HEIGHT}.")
    return x, y


def normalize_key(combo: str) -> str:
    """'Ctrl+L' -> 'ctrl+l', 'enter' -> 'Return'. Keeps xdotool keysyms as-is."""
    parts = []
    for part in combo.strip().split("+"):
        p = part.strip()
        if not p:
            continue
        low = p.lower()
        if low in MODIFIERS:
            parts.append(MODIFIERS[low])
        elif low in KEY_ALIASES:
            parts.append(KEY_ALIASES[low])
        elif len(p) == 1:
            parts.append(p.lower() if len(parts) else p)
        elif low.startswith("f") and low[1:].isdigit():
            parts.append(p.upper())
        else:
            parts.append(p)
    return "+".join(parts)


def _modifier_list(mods: str | None) -> list[str]:
    if not mods:
        return []
    out = []
    for m in mods.replace(" ", "").split("+"):
        if m.lower() not in MODIFIERS:
            raise DesktopError(f"Unknown modifier '{m}'. Use shift, ctrl, alt or super.")
        out.append(MODIFIERS[m.lower()])
    return out


# ---------------------------------------------------------------- pointer ---

def cursor_position() -> tuple[int, int]:
    out = xdotool("getmouselocation", "--shell")
    vals = dict(line.split("=", 1) for line in out.splitlines() if "=" in line)
    return int(vals["X"]), int(vals["Y"])


def move(x: int, y: int) -> None:
    x, y = _check_xy(x, y)
    if HUMAN_MOUSE:
        sx, sy = cursor_position()
        dist = math.hypot(x - sx, y - sy)
        if dist > 4:
            steps = max(6, min(28, int(dist / 25)))
            # Slight random bow so the path is a gentle curve, like a hand.
            bow = random.uniform(-0.12, 0.12) * dist
            nx, ny = -(y - sy) / dist, (x - sx) / dist
            cx, cy = (sx + x) / 2 + nx * bow, (sy + y) / 2 + ny * bow
            for i in range(1, steps):
                t = i / steps
                t = t * t * (3 - 2 * t)  # ease in / out
                px = (1 - t) ** 2 * sx + 2 * (1 - t) * t * cx + t * t * x
                py = (1 - t) ** 2 * sy + 2 * (1 - t) * t * cy + t * t * y
                px = min(max(int(px), 0), WIDTH - 1)
                py = min(max(int(py), 0), HEIGHT - 1)
                xdotool("mousemove", str(px), str(py))
                time.sleep(0.008)
    xdotool("mousemove", "--sync", str(x), str(y))


def click(x: int | None = None, y: int | None = None, button: str = "left",
          count: int = 1, modifiers: str | None = None) -> None:
    btn = {"left": "1", "middle": "2", "right": "3"}.get(button)
    if btn is None:
        raise DesktopError("button must be left, middle or right")
    if x is not None and y is not None:
        move(x, y)
    mods = _modifier_list(modifiers)
    for m in mods:
        xdotool("keydown", m)
    try:
        xdotool("click", "--repeat", str(max(1, int(count))), "--delay", "90", btn)
    finally:
        for m in reversed(mods):
            xdotool("keyup", m)


def mouse_down(button: str = "left") -> None:
    xdotool("mousedown", {"left": "1", "middle": "2", "right": "3"}[button])


def mouse_up(button: str = "left") -> None:
    xdotool("mouseup", {"left": "1", "middle": "2", "right": "3"}[button])


def drag(x1: int, y1: int, x2: int, y2: int, modifiers: str | None = None) -> None:
    _check_xy(x2, y2)
    move(x1, y1)
    mods = _modifier_list(modifiers)
    for m in mods:
        xdotool("keydown", m)
    try:
        mouse_down()
        time.sleep(0.08)
        move(x2, y2)
        time.sleep(0.08)
        mouse_up()
    finally:
        for m in reversed(mods):
            xdotool("keyup", m)


def scroll(direction: str = "down", amount: int = 3, x: int | None = None,
           y: int | None = None, modifiers: str | None = None) -> None:
    btn = {"up": "4", "down": "5", "left": "6", "right": "7"}.get(direction)
    if btn is None:
        raise DesktopError("direction must be up, down, left or right")
    if x is not None and y is not None:
        move(x, y)
    mods = _modifier_list(modifiers)
    for m in mods:
        xdotool("keydown", m)
    try:
        xdotool("click", "--repeat", str(max(1, min(int(amount), 50))), "--delay", "40", btn)
    finally:
        for m in reversed(mods):
            xdotool("keyup", m)


# --------------------------------------------------------------- keyboard ---

def type_text(text: str) -> None:
    # Chunk so long text does not hit xdotool/argv limits; newlines become Enter.
    for i in range(0, len(text), 200):
        xdotool("type", "--delay", str(TYPE_DELAY_MS), "--", text[i:i + 200],
                timeout=120)


def press(keys: str, repeat: int = 1) -> None:
    """Press a key or chord, e.g. 'ctrl+l', 'Return'. Space separates a sequence."""
    seq = [normalize_key(k) for k in keys.split() if k.strip()]
    if not seq:
        raise DesktopError("No key given.")
    for _ in range(max(1, min(int(repeat), 100))):
        xdotool("key", "--delay", "60", "--", *seq)


def hold_key(keys: str, seconds: float) -> None:
    combo = normalize_key(keys).split("+")
    for k in combo:
        xdotool("keydown", k)
    try:
        time.sleep(max(0.0, min(seconds, 300)))
    finally:
        for k in reversed(combo):
            xdotool("keyup", k)


# ------------------------------------------------------------- screenshot ---

def _grab() -> Image.Image:
    with mss.mss(display=DISPLAY) as sct:
        mon = sct.monitors[1] if len(sct.monitors) > 1 else sct.monitors[0]
        raw = sct.grab(mon)
        img = Image.frombytes("RGB", raw.size, raw.bgra, "raw", "BGRX")
    try:
        cx, cy = cursor_position()
        _draw_cursor(img, cx, cy)
    except DesktopError:
        pass
    return img


def _draw_cursor(img: Image.Image, x: int, y: int) -> None:
    # X screenshots do not include the pointer; draw a small arrow so Claude
    # (and you, reviewing a task's screenshots) can see where it is.
    d = ImageDraw.Draw(img)
    pts = [(x, y), (x, y + 16), (x + 4, y + 12), (x + 8, y + 19), (x + 10, y + 18),
           (x + 6, y + 11), (x + 12, y + 11)]
    d.polygon(pts, fill="white", outline="black")


def screenshot(fmt: str = "png", quality: int = 80) -> bytes:
    img = _grab()
    buf = io.BytesIO()
    if fmt == "jpeg":
        img.save(buf, "JPEG", quality=quality, optimize=True)
    else:
        img.save(buf, "PNG", optimize=False, compress_level=6)
    return buf.getvalue()


def zoom(x0: int, y0: int, x1: int, y1: int, fmt: str = "png") -> bytes:
    """Crop a region and enlarge it so small text is readable."""
    x0, y0 = _check_xy(x0, y0)
    x1, y1 = min(int(x1), WIDTH), min(int(y1), HEIGHT)
    if x1 <= x0 or y1 <= y0:
        raise DesktopError("region must be [x0, y0, x1, y1] with x1 > x0 and y1 > y0")
    img = _grab().crop((x0, y0, x1, y1))
    scale = min(WIDTH / img.width, HEIGHT / img.height, 4.0)
    if scale > 1:
        img = img.resize((int(img.width * scale), int(img.height * scale)), Image.LANCZOS)
    buf = io.BytesIO()
    img.save(buf, "JPEG" if fmt == "jpeg" else "PNG", quality=85)
    return buf.getvalue()


def settle(seconds: float | None = None) -> None:
    time.sleep(SETTLE_SECONDS if seconds is None else seconds)


# ---------------------------------------------------------------- browser ---

def chrome_window() -> str | None:
    try:
        # Google Chrome is "google-chrome"; Chromium builds are "chromium-browser".
        out = xdotool("search", "--onlyvisible", "--class", "[Cc]hrom")
    except DesktopError:
        return None
    ids = out.split()
    return ids[-1] if ids else None


def launch(cmd: list[str]) -> None:
    subprocess.Popen(cmd, env=_env(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                     start_new_session=True, cwd=os.path.expanduser("~"))


def open_url(url: str, new_tab: bool = False) -> None:
    if "://" not in url and not url.startswith(("about:", "chrome:", "file:")):
        url = "https://" + url
    win = chrome_window()
    if win is None:
        launch([CHROME_BIN, *CHROME_FLAGS, url])
        for _ in range(40):
            time.sleep(0.25)
            if chrome_window():
                break
        return
    xdotool("windowactivate", "--sync", win)
    press("ctrl+t" if new_tab else "ctrl+l")
    time.sleep(0.15)
    if not new_tab:
        press("ctrl+a")
    type_text(url)
    press("Return")
