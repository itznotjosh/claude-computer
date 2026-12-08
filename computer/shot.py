"""Write a PNG screenshot of the computer to stdout (used by `claude-pc screenshot`)."""
import sys

import desktop

sys.stdout.buffer.write(desktop.screenshot())
