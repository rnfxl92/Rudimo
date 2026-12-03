#!/usr/bin/env python3
"""Captures the App Store screenshots of one device and language on a booted simulator.

    python3 Scripts/screenshots/capture.py --udid UDID --device iphone|ipad|duo --lang ko [--app PATH]

Needs a Debug build of the app for the simulator (the `-autoplayChallenges` and
`-screenshotRudiment` launch arguments only exist in Debug), idb, and Pillow. The iPhone must be a
6.9" model (1320×2868, e.g. iPhone 17 Pro Max) and the iPad a 13" one (2064×2752). `duo` is the
iPhone Duo, folded: the app runs on its cover display, which is what gets captured (1398×2034).

Every run starts from fresh demo data (demo_data.py) and default settings, opens each screen by
relaunching with `-screenshotRudiment`, and plays the challenge by itself. Results go to
fastlane/screenshots/<locale>/ as flattened RGB PNGs, the format App Store Connect accepts.

A screenshot gets its store name only while the simulator shows the screen it is named after; the
run stops when a screen does not come up, the display shows nothing, a shot has another size than
the device's, or idb or simctl stop answering. Shots reach the store folder when the run has all of
them: a run that stops leaves the folder as it was.
"""
import argparse
import json
import os
import shutil
import sys
import tempfile
import time
from pathlib import Path

from PIL import Image

from sim import Simulator, has_overlay, run

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
BUNDLE = "com.sungmin.rudimo"
DEFAULT_APP = REPO / "DerivedData/Build/Products/Debug-iphonesimulator/Rudimo.app"

# lang: (AppleLanguages, AppleLocale, String Catalog language, fastlane metadata folder)
LOCALES = {
    "ko": ("ko", "ko_KR", "ko", "ko"),
    "en": ("en", "en_US", "en", "en-US"),
    "ja": ("ja", "ja_JP", "ja", "ja"),
    "zh-Hans": ("zh-Hans", "zh_CN", "zh-Hans", "zh-Hans"),
    "zh-Hant": ("zh-Hant", "zh_TW", "zh-Hant", "zh-Hant"),
    "es": ("es", "es_ES", "es", "es-ES"),
    "fr": ("fr", "fr_FR", "fr", "fr-FR"),
    "de": ("de", "de_DE", "de", "de-DE"),
    "pt-BR": ("pt-BR", "pt_BR", "pt-BR", "pt-BR"),
    "ru": ("ru", "ru_RU", "ru", "ru"),
}

# What differs per device: the file name prefix, the display to capture, and points.
LAYOUT = {
    "iphone": dict(
        prefix="iPhone",
        size=(1320, 2868),
        back=(41, 84),  # back from the practice screen to the library
        # What only the library shows: the way into the song stage.
        library=lambda L: [dict(identifier="song-stages")],
        # The challenge card is the last one: lift it above the transport bar. Swipe in the margin
        # beside the cards, where no slider or button is under the finger.
        reveal_challenge=dict(max_y=760, x=10),
        # Largest blur ratios still sharp (score, combo): settled digits measure 0.06 to 0.08 on both
        # devices, rolling ones 0.11 and up.
        sharp=(0.11, 0.10)),
    "ipad": dict(
        prefix="iPad",
        size=(2064, 2752),
        back=None,  # the sidebar is always there
        # Its rows are not in the accessibility tree; its navigation bar is, under its title. Next
        # to it a practice screen that is not playing, with no sheet over it.
        library=lambda L: [dict(identifier=L("루디먼트")), dict(label=L("재생"))],
        reveal_challenge=dict(max_y=1150, x=680),  # lift the challenge card above the transport bar
        sharp=(0.11, 0.10)),
    # The cover display (1; display 3 is the inner one, black while folded) is 466×678 points and
    # puts the navigation bar's buttons in a column on the right, the back button first.
    "duo": dict(
        prefix="iPhoneDuo",
        size=(1398, 2034),
        display=1,
        back=(418, 194),
        library=lambda L: [dict(identifier="song-stages")],
        reveal_challenge=dict(max_y=500, x=8),  # the transport bar starts at y=547
        sharp=(0.11, 0.10)),
}


class Shots:
    """The screens of one device in one language. `L` gives a label in that language, `launch`
    restarts the app (on a rudiment, when given one). Shots are kept in `work` until `publish`
    moves them to `out`."""

    def __init__(self, sim, layout, device, L, out, work, launch):
        self.sim, self.layout, self.device, self.L, self.launch = sim, layout, device, L, launch
        self.out, self.work = Path(out), Path(work)
        self.work.mkdir(parents=True, exist_ok=True)
        # The elements that tell the library from every other screen.
        self.library = layout["library"](L)
        self.taken = []

    def save(self, name, image_path):
        image = Image.open(image_path).convert("RGB")
        # The App Store takes one size per device: a shot of another display, or of a simulator that
        # is not the model this layout is for, must not get a store file name.
        size = self.layout["size"]
        if image.size != tuple(size):
            sys.exit(f"{name}: the screenshot is {image.size[0]}x{image.size[1]}, not "
                     f"{size[0]}x{size[1]}; is this the right simulator?")
        path = self.work / f"{self.layout['prefix']}-{name}.png"
        image.save(path)
        self.taken.append(path)

    def publish(self):
        """Moves the shots of this run to the store folder. Saved one by one as they were taken, a
        run that stopped half way left new shots next to old ones: six files still, of two runs."""
        self.out.mkdir(parents=True, exist_ok=True)
        # All of them next to their places first: what can go wrong with a disk goes wrong here,
        # before any shot of an earlier run is replaced. Then each into place, a rename.
        arrived = []
        try:
            for path in self.taken:
                arrived.append((self.out / f".{path.name}.new", self.out / path.name))
                shutil.copyfile(path, arrived[-1][0])
        except BaseException:
            for new, _ in arrived:
                new.unlink(missing_ok=True)
            raise
        # The shots they replace are set aside and put back if one of the renames fails.
        aside, placed = [], []
        try:
            for new, final in arrived:
                if final.exists():
                    aside.append((final.with_name(f".{final.name}.old"), final))
                    os.replace(final, aside[-1][0])
                os.replace(new, final)
                placed.append(final)
        except BaseException:
            for final in placed:
                final.unlink(missing_ok=True)
            for old, final in aside:
                if old.exists():
                    os.replace(old, final)
            for new, _ in arrived:
                new.unlink(missing_ok=True)
            raise
        for old, _ in aside:
            old.unlink(missing_ok=True)
        for final in placed:
            print("saved", final)
        self.taken = []

    def shot(self, name, *markers):
        """Takes the screen under a store name, if it shows the elements that only the screen of
        that name has (each of `markers` as `Simulator.wait_for` takes it) before the screenshot and
        still after it. Taps get lost on a busy simulator, and the screen that stays up instead
        looks like any other to everything else here; and a screenshot can be kept waiting for
        seconds by the system's overlays."""
        raw = self.work / f"{name}.png"
        for attempt in range(3):
            try:
                for marker in markers:
                    self.sim.wait_for(**marker)
            except RuntimeError:
                if attempt == 0:
                    raise
                break  # it was there before the first frame and has not come back
            self.sim.shot(raw)
            # One read of the screen for all of them. A tree that lacks one may only be incomplete
            # (idb returns such now and then): the frame is then taken again, not the run ended.
            elements = self.sim.elements()
            gone = [marker for marker in markers if self.sim.first(elements, **marker) is None]
            if not gone:
                self.save(name, raw)
                return
        raise RuntimeError(f"{name}: the screen changed while it was captured "
                           f"({next(iter(gone[0].values()))!r} is gone)")

    def capture_library_and_progress(self):
        # Library and progress, from the seeded data. A phone starts on a practice screen.
        if self.layout.get("back"):
            # The back button is tapped again only while the practice screen, with its play button,
            # is still up.
            self.sim.tap_point_until(*self.layout["back"], still=dict(label=self.L("재생")), **self.library[0])
            self.sim.scroll_to_top()
        self.shot("05-library", *self.library)
        if self.device != "ipad":
            self.sim.tap_until("Lv ", appears=self.L("내 진행"), contains=True)
        else:
            self.sim.tap_point(240, 53)  # "More" menu; sidebar rows aren't exposed to accessibility on iPad
            self.sim.tap(self.L("내 진행 · 배지"))
        time.sleep(1.5)
        self.shot("06-progress", dict(label=self.L("내 진행")))

    def capture_screens(self):
        self.capture_library_and_progress()

        # Staff notation (the default style) while playing. Rudiment names are not translated: the
        # navigation bar carries the name on every device.
        self.launch("builtin.single-ratamacue")
        self.sim.tap_until(self.L("재생"), appears=self.L("정지"))
        time.sleep(3)
        self.shot("03-practice-staff", dict(label=self.L("정지")), dict(either="Single Ratamacue"),
                  dict(identifier="notation-staff"))
        self.sim.tap(self.L("정지"))

        # Challenge history of the Single Paradiddle.
        self.launch("builtin.single-paradiddle")
        self.sim.scroll_above(self.L("기록"), **self.layout["reveal_challenge"])
        self.sim.tap_until(self.L("기록"), appears=self.L("최근 기록"))
        time.sleep(1.5)
        self.shot("04-history", dict(label=self.L("최근 기록")))

    def capture_stage(self):
        # The challenge plays itself. Fever starts after 30 notes; burst through about five Flamacue
        # cycles (each ends in a quarter-note gap where the HUD settles) and keep the sharpest frame.
        # A run without a usable frame is played again.
        for attempt in range(4):
            self.launch("builtin.flamacue")
            self.sim.scroll_above(self.L("지금 템포 (%lld)", 90), **self.layout["reveal_challenge"])
            self.sim.tap_until(self.L("지금 템포 (%lld)", 90), appears=self.L("정지"))
            tapped = time.monotonic()
            time.sleep(11)
            try:
                boxes = stage_boxes(self.sim)
            except RuntimeError as error:
                # The accessibility tree sometimes comes back incomplete: play again rather than give up.
                print(f"{error}; playing again")
                continue
            frames = []
            while len(frames) < 24 and time.monotonic() - tapped < 20:
                frames.append(self.work / f"stage-{attempt}-{len(frames):02d}.png")
                self.sim.screenshot(frames[-1])
            # The run ends about 24 s after the tap; the result then counts up and reveals its stars.
            time.sleep(max(0, tapped + 31 - time.monotonic()))
            stage = sharpest_stage_frame(frames, boxes, self.layout["sharp"])
            if stage:
                self.shot("02-result", dict(label=self.L("챌린지 결과")))
                self.save("01-stage", stage)
                return
            print(f"no usable stage frame in {len(frames)} frames; playing again")
        sys.exit("no usable stage frame after four runs")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--udid", required=True)
    parser.add_argument("--device", choices=LAYOUT, required=True)
    parser.add_argument("--lang", choices=LOCALES, required=True)
    parser.add_argument("--app", type=Path, default=DEFAULT_APP)
    parser.add_argument("--out", type=Path, default=REPO / "fastlane/screenshots")
    parser.add_argument("--only", choices=["stage", "screens"],
                        help="retake only the challenge stage and result, or only the other screens")
    args = parser.parse_args()

    apple_lang, apple_locale, catalog_lang, folder = LOCALES[args.lang]
    catalog = json.loads((REPO / "Rudimo/Localizable.xcstrings").read_text())["strings"]

    def L(key, *values):
        text = catalog[key]["localizations"][catalog_lang]["stringUnit"]["value"]
        for value in values:
            text = text.replace("%lld", str(value), 1)
        return text

    def launch(rudiment=None):
        run(["xcrun", "simctl", "terminate", args.udid, BUNDLE], capture_output=True)
        extra = ["-screenshotRudiment", rudiment] if rudiment else []
        run(["xcrun", "simctl", "launch", args.udid, BUNDLE, "-AppleLanguages", f"({apple_lang})",
             "-AppleLocale", apple_locale, "-autoplayChallenges", *extra], check=True, capture_output=True)
        time.sleep(2.5)

    layout = LAYOUT[args.device]
    sim = Simulator(args.udid, layout.get("display"))
    work = tempfile.mkdtemp(prefix="rudimo-shots-")
    shots = Shots(sim, layout, args.device, L, args.out / folder, work, launch)

    # The status bar (the iPad shows the date) follows the system language, not the app's.
    set_system_language(args.udid, apple_lang, apple_locale)

    # Fresh install state: demo data, default settings, light mode, a clean status bar.
    run(["xcrun", "simctl", "ui", args.udid, "appearance", "light"], check=True)
    run(["xcrun", "simctl", "terminate", args.udid, BUNDLE], capture_output=True)
    run(["xcrun", "simctl", "install", args.udid, str(args.app)], timeout=180, check=True)
    container = Path(run(["xcrun", "simctl", "get_app_container", args.udid, BUNDLE, "data"],
                         capture_output=True, text=True, check=True).stdout.strip())
    support = container / "Library/Application Support"
    support.mkdir(parents=True, exist_ok=True)
    run([sys.executable, str(HERE / "demo_data.py"), str(support / "userdata.json")], check=True)
    reset_settings(args.udid, container)
    run(["xcrun", "simctl", "status_bar", args.udid, "override", "--time", "9:41",
         "--dataNetwork", "wifi", "--wifiMode", "active", "--wifiBars", "3", "--cellularMode",
         "active", "--cellularBars", "4", "--batteryState", "discharging", "--batteryLevel", "100"],
        check=True)

    try:
        launch()
        sim.wait_until_responsive()
        if args.only != "stage":
            shots.capture_screens()
        if args.only != "screens":
            shots.capture_stage()
    except BaseException:
        print(f"stopped: nothing was saved to {shots.out}. The frames of this run are in {work}", file=sys.stderr)
        raise
    shots.publish()
    shutil.rmtree(work, ignore_errors=True)


def reset_settings(udid, container):
    """Clears the app's settings through the simulator's own `defaults`, in both places the app reads
    them from: its container, and the device-wide file that `simctl spawn defaults write <bundle id>`
    writes. Deleting the container's file alone changes nothing when the app has just been used (the
    preferences daemon still holds its copy) or when the device-wide file has a value. Stops the run
    if a setting survives: the screenshots would show it instead of the defaults."""
    preferences = container / f"Library/Preferences/{BUNDLE}.plist"
    domains = (str(preferences)[:-len(".plist")], BUNDLE)
    for domain in domains:
        run(["xcrun", "simctl", "spawn", udid, "defaults", "delete", domain], capture_output=True)
    preferences.unlink(missing_ok=True)
    run(["xcrun", "simctl", "spawn", udid, "killall", "cfprefsd"], capture_output=True)
    for domain in domains:
        left = run(["xcrun", "simctl", "spawn", udid, "defaults", "read", domain, "practiceSettings.v1"],
                   capture_output=True)
        if left.returncode == 0:
            sys.exit(f"the practice settings in {domain} could not be cleared")


def set_system_language(udid, lang, locale):
    """Sets the simulator's language and region, rebooting it only when they change."""
    def spawn(*command):
        return run(["xcrun", "simctl", "spawn", udid, *command], capture_output=True, text=True)
    languages = spawn("defaults", "read", "NSGlobalDomain", "AppleLanguages").stdout
    first = languages.strip("()\n ").split(",")[0].strip().strip('"')
    if first == lang and spawn("defaults", "read", "NSGlobalDomain", "AppleLocale").stdout.strip() == locale:
        return
    spawn("defaults", "write", "NSGlobalDomain", "AppleLanguages", "-array", lang)
    spawn("defaults", "write", "NSGlobalDomain", "AppleLocale", "-string", locale)
    # Shutting down and booting take long on a busy machine; they still end.
    run(["xcrun", "simctl", "shutdown", udid], timeout=180, check=True)
    run(["xcrun", "simctl", "boot", udid], timeout=180, check=True)
    run(["xcrun", "simctl", "bootstatus", udid, "-b"], timeout=600, check=True, capture_output=True)


def stage_boxes(sim):
    """Where the HUD's score, judgment and combo and the highway are, as fractions of the screen, read
    from their accessibility frames so the script follows the stage's layout on every device."""
    elements = sim.elements()
    if not elements:
        raise RuntimeError("the accessibility tree is empty")
    screen = elements[0]["frame"]

    def frame(identifier):
        for e in elements:
            if e.get("AXUniqueId") == identifier:
                f = e["frame"]
                return (f["x"] / screen["width"], f["y"] / screen["height"],
                        (f["x"] + f["width"]) / screen["width"], (f["y"] + f["height"]) / screen["height"])
        raise RuntimeError(f"no element {identifier!r} on the stage")

    score, title, combo = frame("hud-score"), frame("hud-judgment"), frame("hud-combo")
    # The score grows to the right and the combo to the left as their digits come in: take the row up
    # to the judgment in the middle.
    return dict(score=(score[0], score[1], title[0], score[3]), title=title,
                combo=(title[2], combo[1], combo[2], combo[3]), highway=frame("note-highway"))


def sharpest_stage_frame(frames, boxes, sharp):
    """Mid-run the HUD digits roll and titles cross-fade, so most frames look smeared. A frame counts
    when it shows the stage with notes on the highway, no system overlay, the green "Perfect" title and
    settled digits: a rolling digit turns solid pixels into faded ones, so their ratio to the solid
    ones rises. Returns the sharpest, or None."""
    scored = []
    for f in frames:
        im = Image.open(f).convert("RGB")
        if has_overlay(im):
            continue

        def crop(name):
            x0, y0, x1, y1 = boxes[name]
            return im.crop((round(x0 * im.width), round(y0 * im.height), round(x1 * im.width), round(y1 * im.height)))

        # After the last note the HUD is sharp too, but the highway is empty: look for mint and apricot
        # heads. The receivers' outlines and the beat chip are those colors as well and cover about 2% of
        # the highway; with notes on it the share measured 7% and more.
        highway = crop("highway")
        notes = sum(1 for r, g, bl in highway.getdata()
                    if (r < 150 and g > 200 and bl > 170) or (r > 230 and 130 < g < 195 and 70 < bl < 150))
        if notes < 0.04 * highway.width * highway.height:
            continue
        if sum(1 for r, g, bl in crop("title").getdata() if g > 160 and r < 120 and bl < 140) <= 300:
            continue
        # White score digits on the dark stage: mid tones against solid ones.
        score = list(crop("score").convert("L").getdata())
        score_blur = sum(1 for p in score if 70 < p < 180) / max(1, sum(1 for p in score if p >= 180))
        # The combo is orange to red in fever: dimmed warm pixels against saturated ones.
        combo = list(crop("combo").getdata())
        faded = sum(1 for r, g, bl in combo if 90 < r < 200 and bl < 100 and r > g)
        combo_blur = faded / max(1, sum(1 for r, g, bl in combo if r >= 200 and bl < 120))
        if score_blur <= sharp[0] and combo_blur <= sharp[1]:
            scored.append((score_blur + combo_blur, f))
    return min(scored)[1] if scored else None


if __name__ == "__main__":
    main()
