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
    def __init__(self, udid, display=None):
        self.udid = udid
        # simctl captures one display of a device with two (the iPhone Duo) and refuses to guess which.
        self.display = display

    def elements(self, attempts=5):
        # Right after a reboot (every language change) idb can fail for a few seconds.
        for attempt in range(attempts):
            result = subprocess.run(["idb", "ui", "describe-all", "--udid", self.udid],
                                    capture_output=True, text=True)
            if result.returncode == 0:
                return json.loads(result.stdout or "[]")
            if attempt + 1 < attempts:
                time.sleep(2)
        result.check_returncode()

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
        from under a bar pinned to the bottom, and waits until it stays put. A scroll view that is still
        gliding or bouncing back from its end takes a tap as "stop" and doesn't pass it on: on the
        Duo's short cover display a swipe often ends past the end of the practice screen in the
        longer languages, and the tap on the history button got lost that way."""
        previous, swipes = None, 0
        for _ in range(attempts + 10):
            hits = [self.center(e) for e in self.elements() if (e.get("AXLabel") or "") == label]
            here = hits[0] if hits else None
            if here and 0 < here[1] <= max_y:
                if here == previous:
                    return
                time.sleep(0.3)
            elif swipes < attempts:
                # Start where the element has to end up, so the swipe stays on the scroll view on
                # every screen size.
                self.swipe(x, max_y, x, max_y - 400)
                swipes += 1
            else:
                break
            previous = here
        raise RuntimeError(f"could not bring {label!r} above y={max_y}")

    def swipe(self, x1, y1, x2, y2):
        subprocess.run(["idb", "ui", "swipe", "--udid", self.udid, str(x1), str(y1), str(x2), str(y2),
                        "--duration", "0.3"], check=True)
        time.sleep(0.8)

    def scroll_to_top(self):
        # Tapping the status bar scrolls the frontmost scroll view to the top.
        self.tap_point(220, 12, settle=1.2)

    def screenshot(self, path):
        display = [f"--display={self.display}"] if self.display is not None else []
        subprocess.run(["xcrun", "simctl", "io", self.udid, "screenshot", *display, str(path)], check=True,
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
    """True when the simulator drew the Dynamic Island pill (the iPhone Duo's front camera on its
    cover display) or the home indicator into a screenshot. Device screenshots show none of them, and
    the simulator draws them only now and then. They are dark shapes on the light status bar or bottom
    edge (screenshots are taken in light mode); on the dark challenge stage the pill and the camera
    are black on very dark blue and the home indicator a light bar."""
    gray = image.convert("L")
    w, h = gray.size

    def bright(xs, y, level=200):
        return sum(1 for x in xs if gray.getpixel((x, y)) > level) / len(xs)

    if w in (1320, 1206):
        box = gray.crop((w // 2 - 90, 45, w // 2 + 90, 95))
        pill = 0.6 * box.width * box.height
        # The status bar is lighter than the pill even behind a sheet's dimming (about 195).
        if bright(range(10, 60), 70, level=150) > 0.6 and sum(1 for p in box.getdata() if p < 40) > pill:
            return True
        # On the dark challenge stage the pill is pure black on a very dark blue (about 14): faint,
        # but there. A screen that is black all over has no pill to tell.
        beside = gray.crop((w // 2 - 330, 45, w // 2 - 230, 95))
        if sum(1 for p in box.getdata() if p < 5) > pill \
                and sum(1 for p in beside.getdata() if p >= 8) > 0.6 * beside.width * beside.height:
            # Shaped like the pill too: about 120 pt wide (it measured 361 and 374 px) and clear of
            # the top edge, where a black block hanging from the edge is not.
            stretch = longest = 0
            for x in range(w // 2 - 250, w // 2 + 250):
                stretch = stretch + 1 if gray.getpixel((x, 70)) < 5 else 0
                longest = max(longest, stretch)
            if longest >= 300 and gray.getpixel((w // 2, 20)) >= 8:
                return True
    if (w, h) == (1398, 2034):
        # The Duo's camera is a black disk 37 pt across in the top right corner, above the status bar
        # (it measured x 1199 to 1309, y 88 to 198): take a square inside it. Beside it the app shows at
        # least the stage's dark blue (about 14); a screen that is black all over has no disk to tell.
        disk = gray.crop((1214, 103, 1294, 183))
        beside = gray.crop((1150, 103, 1190, 183))
        if sum(1 for p in disk.getdata() if p < 5) > 0.9 * disk.width * disk.height \
                and sum(1 for p in beside.getdata() if p >= 8) > 0.6 * beside.width * beside.height:
            return True
    for y in range(h - 50, h - 15):
        bar = sum(1 for x in range(w // 2 - 200, w // 2 + 200) if gray.getpixel((x, y)) < 160)
        if bar > 350 and bright(range(w // 2 - 330, w // 2 - 250), y) > 0.6 \
                and bright(range(w // 2 + 250, w // 2 + 330), y) > 0.6:
            return True

    def light_bar(y):
        # One unbroken light stretch across the middle, dark on both sides of it.
        stretch = longest = 0
        for x in range(w // 2 - 200, w // 2 + 200):
            stretch = stretch + 1 if gray.getpixel((x, y)) > 180 else 0
            longest = max(longest, stretch)
        return longest > 350 and bright(range(w // 2 - 330, w // 2 - 250), y, level=100) < 0.2 \
            and bright(range(w // 2 + 250, w // 2 + 330), y, level=100) < 0.2

    # A light shape at the bottom of a dark screen can also be a label or a button, so the bar has to
    # be as thin as the indicator too: 5 pt, which is 10 px on a 2x screen and 15 px on a 3x one (it
    # was measured at rows h-39 to h-25 on the iPhone; the iPad simulator never drew it). It may sit
    # anywhere in the bottom 60 px as long as the screen is dark again above and below it (three rows
    # on, past the bar's soft edge).
    def dark_row(y):
        return bright(range(w // 2 - 200, w // 2 + 200), y, level=100) < 0.2

    run = []
    for y in range(h - 90, h - 2):
        if light_bar(y):
            run.append(y)
            continue
        if 8 <= len(run) <= 24 and run[0] >= h - 60 and run[-1] <= h - 4 \
                and dark_row(run[0] - 3) and dark_row(run[-1] + 3):
            return True
        run = []
    return False
