"""Small simulator driver on top of idb and simctl, used by capture.py.

Elements are found by their accessibility label, so flows work in every language as long as the
labels come from the String Catalog.
"""
import json
import math
import subprocess
import tempfile
import time
from pathlib import Path

from PIL import Image


class CommandTimeout(Exception):
    """idb or simctl did not answer in time. Not a RuntimeError: those are what trying again may cure
    (an accessibility tree that came back incomplete, a tap that got lost), and they are caught for
    that. A command that hangs ends the run."""


def run(command, timeout=60, **options):
    """`subprocess.run` with a time limit. idb and simctl now and then never answer (a simulator that
    is shutting down, a companion that lost its device), and no count of retries helps while a call
    is still waiting: a call that hangs stops the run, naming the command."""
    try:
        return subprocess.run(command, timeout=timeout, **options)
    except subprocess.TimeoutExpired:
        words = " ".join(str(word) for word in command[:4])
        raise CommandTimeout(f"{words} gave no answer in {timeout} s") from None


class Simulator:
    def __init__(self, udid, display=None):
        self.udid = udid
        # simctl captures one display of a device with two (the iPhone Duo) and refuses to guess which.
        self.display = display

    def elements(self, attempts=5):
        # Right after a reboot (every language change) idb can fail for a few seconds.
        for attempt in range(attempts):
            result = run(["idb", "ui", "describe-all", "--udid", self.udid], timeout=30,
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

    def tap_point(self, x, y, settle=0.8, attempts=3):
        # Right after a reboot idb can refuse a tap for a few seconds (on the Duo: "Simulator display
        # is still changing: layout has moved to a display that is not lit yet"). A tap it refused
        # that way was not made, and is tried again. After any other failure the tap may have been
        # made: sent again, it would land on whatever the first one opened.
        for attempt in range(attempts):
            result = run(["idb", "ui", "tap", "--udid", self.udid, str(x), str(y)], timeout=20,
                         capture_output=True, text=True)
            if result.returncode == 0:
                break
            said = (result.stderr or result.stdout or "").strip()[-200:]
            refused = "not lit yet" in said or "still changing" in said
            if not refused or attempt + 1 == attempts:
                raise RuntimeError(f"idb could not tap ({x}, {y}): {said}")
            time.sleep(2)
        time.sleep(settle)

    def find(self, label=None, contains=False, identifier=None, either=None):
        """The first element whose label equals (or contains) `label`, or whose accessibility
        identifier is `identifier`, or that has `either` as its label or its identifier (a
        navigation bar is a group named by its title on one device and a heading with that label on
        another); None when the screen has none."""
        return self.first(self.elements(), label, contains, identifier, either)

    @staticmethod
    def first(elements, label=None, contains=False, identifier=None, either=None):
        """`find` in a tree that was read already: what is decided from one read of the screen is
        decided about one moment."""
        for e in elements:
            text = e.get("AXLabel") or ""
            if either is not None:
                if either in (e.get("AXUniqueId"), text):
                    return e
            elif identifier is not None:
                if e.get("AXUniqueId") == identifier:
                    return e
            elif text == label or (contains and label in text):
                return e
        return None

    def tap(self, label, contains=False):
        """Taps the first element whose label equals (or contains) `label`."""
        element = self.find(label, contains)
        if element is None:
            raise RuntimeError(f"no element labeled {label!r}")
        self.tap_point(*self.center(element))

    def has(self, label=None, identifier=None, either=None):
        return self.find(label, identifier=identifier, either=either) is not None

    def wait_for(self, label=None, identifier=None, either=None, polls=10, pause=0.5):
        """Waits until the screen shows an element with this label or accessibility identifier.
        Before a screenshot gets its name, this is what tells that the screen is the one meant."""
        for _ in range(polls):
            if self.has(label, identifier, either):
                return
            time.sleep(pause)
        raise RuntimeError(f"{next(v for v in (identifier, either, label) if v is not None)!r} never showed")

    def tap_until(self, label, appears, attempts=4, contains=False, polls=6):
        """Taps `label` until an element labeled `appears` shows up (a busy simulator drops taps).
        What a tap opens can take a moment to draw: it gets `polls` reads to show before the tap is
        repeated, and one more look right before it would be. And the tap is not repeated once
        `label` is gone: a button that opened a sheet is not on screen any more, which used to end
        the run although the tap had worked."""
        for attempt in range(attempts):
            # One read for both: a tree with the old button and what it opened says "opened".
            elements = self.elements()
            if attempt and self.first(elements, appears) is not None:
                return
            target = self.first(elements, label, contains)
            if target is None and attempt == 0:
                # A tree can come back without the app's elements, right after a launch: the button
                # is looked for a few more times before it is called missing.
                for _ in range(polls):
                    time.sleep(0.5)
                    target = self.first(self.elements(), label, contains)
                    if target is not None:
                        break
                else:
                    raise RuntimeError(f"no element labeled {label!r}")
            if target is not None:
                self.tap_point(*self.center(target))
            for _ in range(polls):
                if self.has(appears):
                    return
                time.sleep(0.5)
        raise RuntimeError(f"tapping {label!r} never showed {appears!r}")

    def tap_point_until(self, x, y, attempts=3, polls=6, still=None, **shows):
        """Taps a point (a button the accessibility tree does not name) until the screen shows the
        element described by `shows`, as `wait_for` takes it. The point belongs to another button on
        the screen it leads to, so the tap is repeated only after that screen had `polls` reads to
        show and did not, not without one more look right before, and, when `still` names an
        element of the screen the tap leaves, only while that screen is still up."""
        for attempt in range(attempts):
            if attempt and self.has(**shows):
                return
            if attempt == 0 or still is None or self.has(**still):
                self.tap_point(x, y)
            for _ in range(polls):
                if self.has(**shows):
                    return
                time.sleep(0.5)
        raise RuntimeError(f"tapping ({x}, {y}) never showed {next(iter(shows.values()))!r}")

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
        run(["idb", "ui", "swipe", "--udid", self.udid, str(x1), str(y1), str(x2), str(y2),
             "--duration", "0.3"], timeout=20, check=True)
        time.sleep(0.8)

    def scroll_to_top(self):
        # Tapping the status bar scrolls the frontmost scroll view to the top.
        self.tap_point(220, 12, settle=1.2)

    def screenshot(self, path):
        display = [f"--display={self.display}"] if self.display is not None else []
        run(["xcrun", "simctl", "io", self.udid, "screenshot", *display, str(path)], timeout=30,
            check=True, capture_output=True)

    def wait_until_responsive(self, timeout=180):
        """Right after boot the simulator is slow and keeps drawing system overlays into screenshots.
        Waits until three screenshots in a row take about as long (how long depends on the device
        and the machine; small jitter is fine) and the last one is clean and shows something."""
        probe = Path(tempfile.gettempdir()) / f"probe-{self.udid}.png"
        durations = []
        blank = False
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            start = time.monotonic()
            self.screenshot(probe)
            durations = (durations + [time.monotonic() - start])[-3:]
            steady = len(durations) == 3 and max(durations) - min(durations) <= max(0.25, 0.3 * min(durations))
            image = Image.open(probe)
            blank = is_blank(image)
            if steady and not blank and not has_overlay(image):
                return
            time.sleep(1)
        raise RuntimeError(NOTHING_SHOWN if blank else "the simulator stayed slow or kept drawing overlays")

    def shot(self, path, attempts=30):
        """Screenshot that waits out the system overlays the simulator sometimes draws, and never
        returns a frame with nothing on it."""
        blank = False
        for _ in range(attempts):
            self.screenshot(path)
            image = Image.open(path)
            blank = is_blank(image)
            if not blank and not has_overlay(image):
                return
            time.sleep(0.5)
        raise RuntimeError(f"{path}: " + (NOTHING_SHOWN if blank else "the simulator kept drawing a system overlay"))


NOTHING_SHOWN = ("the display shows nothing; is it the one the app is on? (The iPhone Duo's cover "
                 "display is off while it is open, its inner display while it is folded.)")


def is_blank(image):
    """True for a frame of one color: a display that is off comes back black, and it has the right
    size and no overlay on it, so nothing else would stop it from getting a store name. One color
    but for a thousandth of the frame, that is: a stray pixel or a cursor does not make a screen.
    Every screen of the app has far more than that of text and shapes on it."""
    histogram = image.convert("L").histogram()
    peak = max(range(256), key=histogram.__getitem__)
    return sum(histogram[max(0, peak - 4):peak + 5]) >= 0.999 * sum(histogram)


def has_duo_camera(gray):
    """True when the simulator drew the iPhone Duo's front camera into a screenshot of its cover
    display: a black disk 37 pt across in the top right corner, above the status bar (it measured
    x 1199 to 1309 and y 88 to 198 of 1398×2034).

    A disk, not just something dark there: black on a circle just inside its edge, and lighter than
    that, even if only just (the challenge stage is a blue of about 14, and a darker screen still
    shows the disk), on a circle just outside it. Both circles lie close to the edge, four and five
    pixels from it: a black square that reaches the inner circle on the axes covers the outer one on
    the diagonals, and one that leaves the outer circle free does not reach the inner one. A dark
    panel and a screen that is black all over have no lighter ring at all."""
    cx, cy, radius = 1254, 143, 55
    if gray.size != (1398, 2034):
        return False

    def ring(scale, count=24):
        return [gray.getpixel((round(cx + scale * radius * math.cos(2 * math.pi * k / count)),
                               round(cy + scale * radius * math.sin(2 * math.pi * k / count))))
                for k in range(count)]

    inside = ring(0.93) + ring(0.5) + [gray.getpixel((cx, cy))]
    if max(inside) >= 5:
        return False
    outside = ring(1.1)
    return sum(1 for p in outside if p >= max(inside) + 3) >= 0.875 * len(outside)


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
    if has_duo_camera(gray):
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

    run_of_rows = []
    for y in range(h - 90, h - 2):
        if light_bar(y):
            run_of_rows.append(y)
            continue
        if 8 <= len(run_of_rows) <= 24 and run_of_rows[0] >= h - 60 and run_of_rows[-1] <= h - 4 \
                and dark_row(run_of_rows[0] - 3) and dark_row(run_of_rows[-1] + 3):
            return True
        run_of_rows = []
    return False
