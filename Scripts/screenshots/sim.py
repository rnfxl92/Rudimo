"""Small simulator driver on top of idb and simctl, used by capture.py.

Elements are found by their accessibility label, so flows work in every language as long as the
labels come from the String Catalog.
"""
import json
import subprocess
import tempfile
import time
from pathlib import Path

from PIL import Image


class Simulator:
    def __init__(self, udid):
        self.udid = udid

    def elements(self):
        out = subprocess.run(["idb", "ui", "describe-all", "--udid", self.udid],
                             capture_output=True, text=True, check=True).stdout
        return json.loads(out or "[]")

    @staticmethod
    def center(element):
        f = element["frame"]
        return round(f["x"] + f["width"] / 2), round(f["y"] + f["height"] / 2)

    def tap_point(self, x, y, settle=0.8):
        subprocess.run(["idb", "ui", "tap", "--udid", self.udid, str(x), str(y)], check=True)
        time.sleep(settle)

    def tap(self, label, contains=False):
        """Taps the first element whose label equals (or contains) `label`."""
        for e in self.elements():
            text = e.get("AXLabel") or ""
            if text == label or (contains and label in text):
                self.tap_point(*self.center(e))
                return
        raise RuntimeError(f"no element labeled {label!r}")

    def has(self, label):
        return any((e.get("AXLabel") or "") == label for e in self.elements())

    def tap_until(self, label, appears, attempts=4):
        """Taps `label` until an element labeled `appears` shows up (a busy simulator drops taps)."""
        for _ in range(attempts):
            self.tap(label)
            if self.has(appears):
                return
            time.sleep(1)
        raise RuntimeError(f"tapping {label!r} never showed {appears!r}")

    def scroll_above(self, label, max_y, x, attempts=5):
        """Swipes up at `x` until the element labeled `label` is centered above `max_y` (points), out
        from under a bar pinned to the bottom."""
        for attempt in range(attempts + 1):
            hits = [self.center(e) for e in self.elements() if (e.get("AXLabel") or "") == label]
            if hits and hits[0][1] <= max_y:
                return
            if attempt < attempts:
                self.swipe(x, 1000, x, 600)
        raise RuntimeError(f"could not bring {label!r} above y={max_y}")

    def swipe(self, x1, y1, x2, y2):
        subprocess.run(["idb", "ui", "swipe", "--udid", self.udid, str(x1), str(y1), str(x2), str(y2),
                        "--duration", "0.3"], check=True)
        time.sleep(0.8)

    def scroll_to_top(self):
        # Tapping the status bar scrolls the frontmost scroll view to the top.
        self.tap_point(220, 12, settle=1.2)

    def screenshot(self, path):
        subprocess.run(["xcrun", "simctl", "io", self.udid, "screenshot", str(path)], check=True,
                       capture_output=True)

    def wait_until_responsive(self, timeout=180):
        """Right after boot the simulator is slow and keeps drawing system overlays into screenshots.
        Waits until three screenshots in a row take about as long (how long depends on the device
        and the machine; small jitter is fine) and the last one is clean."""
        probe = Path(tempfile.gettempdir()) / f"probe-{self.udid}.png"
        durations = []
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            start = time.monotonic()
            self.screenshot(probe)
            durations = (durations + [time.monotonic() - start])[-3:]
            steady = len(durations) == 3 and max(durations) - min(durations) <= max(0.25, 0.3 * min(durations))
            if steady and not has_overlay(Image.open(probe)):
                return
            time.sleep(1)
        raise RuntimeError("the simulator stayed slow or kept drawing overlays")

    def shot(self, path, attempts=30):
        """Screenshot that waits out the system overlays the simulator sometimes draws."""
        for _ in range(attempts):
            self.screenshot(path)
            if not has_overlay(Image.open(path)):
                return
            time.sleep(0.5)
        raise RuntimeError(f"{path}: the simulator kept drawing a system overlay")


def has_overlay(image):
    """True when the simulator drew the Dynamic Island pill or the home indicator into a screenshot.
    Device screenshots show neither, and the simulator draws them only now and then. Both are dark
    shapes on the light status bar or bottom edge (screenshots are taken in light mode)."""
    gray = image.convert("L")
    w, h = gray.size

    def bright(xs, y, level=200):
        return sum(1 for x in xs if gray.getpixel((x, y)) > level) / len(xs)

    # The status bar is lighter than the pill even behind a sheet's dimming (about 195).
    if w in (1320, 1206) and bright(range(10, 60), 70, level=150) > 0.6:
        box = gray.crop((w // 2 - 90, 45, w // 2 + 90, 95))
        if sum(1 for p in box.getdata() if p < 40) > 0.6 * box.width * box.height:
            return True
    for y in range(h - 50, h - 15):
        bar = sum(1 for x in range(w // 2 - 200, w // 2 + 200) if gray.getpixel((x, y)) < 160)
        if bar > 350 and bright(range(w // 2 - 330, w // 2 - 250), y) > 0.6 \
                and bright(range(w // 2 + 250, w // 2 + 330), y) > 0.6:
            return True
    return False
