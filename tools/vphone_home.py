"""Bottom-edge home gesture for the 393 x 852 pt vPhone test device."""
import importlib.util
import math
import os
from pathlib import Path
import time


def load_rpc():
    path = Path(os.environ.get("VPHONED_PY", "D:/vphone/app-0563/vphoned.py"))
    spec = importlib.util.spec_from_file_location("vphoned", path)
    daemon = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(daemon)
    return daemon.rpc


def is_home_swipe(x, y, end_x, end_y):
    return (0 <= x <= 393 and 842 <= y <= 852 and 0 <= end_x <= 393
            and 0 <= end_y <= y - 60 and abs(end_x - x) < y - end_y)


def home_swipe(x=196.5, y=851, end_x=196.5, end_y=450, duration=0.30, rpc=None):
    if not is_home_swipe(x, y, end_x, end_y) or not 0 < duration <= 60:
        raise ValueError("Expected an upward swipe from the bottom edge")
    if rpc is None:
        rpc = load_rpc()

    def touch(phase, progress):
        # vPhone 0.5.63 requires the same edge on moves and release too.
        rpc("input.touch", dict(phase=phase, edge=2, normalized=True,
                                x=(x + (end_x - x) * progress) / 393,
                                y=(y + (end_y - y) * progress) / 852))

    steps = min(240, max(6, math.ceil(duration * 40)))
    progress = 0.0
    touch("down", progress)
    try:
        start = time.monotonic()
        for i in range(1, steps + 1):
            time.sleep(max(0, start + duration * i / steps - time.monotonic()))
            progress = (i / steps) ** 1.45
            touch("move", progress)
    finally:
        touch("up", progress)


if __name__ == "__main__":
    home_swipe()
