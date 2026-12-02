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
"""
import argparse
import json
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from PIL import Image

from sim import Simulator, has_overlay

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
        to_library=lambda s: (s.tap_point(41, 84), s.scroll_to_top()),  # back from the practice screen
        # The challenge card is the last one: lift it above the transport bar. Swipe in the margin
        # beside the cards, where no slider or button is under the finger.
        reveal_challenge=dict(max_y=760, x=10),
        # Largest blur ratios still sharp (score, combo): settled digits measure 0.06 to 0.08 on both
        # devices, rolling ones 0.11 and up.
        sharp=(0.11, 0.10)),
    "ipad": dict(
        prefix="iPad",
        size=(2064, 2752),
        to_library=lambda s: None,  # the sidebar is always there
        reveal_challenge=dict(max_y=1150, x=680),  # lift the challenge card above the transport bar
        sharp=(0.11, 0.10)),
    # The cover display (1; display 3 is the inner one, black while folded) is 466×678 points and
    # puts the navigation bar's buttons in a column on the right, the back button first.
    "duo": dict(
        prefix="iPhoneDuo",
        size=(1398, 2034),
        display=1,
        to_library=lambda s: (s.tap_point(418, 194), s.scroll_to_top()),
        reveal_challenge=dict(max_y=500, x=8),  # the transport bar starts at y=547
        sharp=(0.11, 0.10)),
}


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

    layout = LAYOUT[args.device]
    sim = Simulator(args.udid, layout.get("display"))
    prefix = layout["prefix"]
    out = args.out / folder
    out.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="rudimo-shots-"))

    def launch(rudiment=None):
        subprocess.run(["xcrun", "simctl", "terminate", args.udid, BUNDLE], capture_output=True)
        extra = ["-screenshotRudiment", rudiment] if rudiment else []
        subprocess.run(["xcrun", "simctl", "launch", args.udid, BUNDLE, "-AppleLanguages", f"({apple_lang})",
                        "-AppleLocale", apple_locale, "-autoplayChallenges", *extra], check=True,
                       capture_output=True)
        time.sleep(2.5)

    def save(name, image_path):
        image = Image.open(image_path).convert("RGB")
        # The App Store takes one size per device: a shot of another display, or of a simulator that
        # is not the model this layout is for, must not get a store file name.
        if image.size != layout["size"]:
            sys.exit(f"{name}: the screenshot is {image.size[0]}x{image.size[1]}, not "
                     f"{layout['size'][0]}x{layout['size'][1]}; is this the right simulator?")
        image.save(out / f"{prefix}-{name}.png")
        print("saved", out / f"{prefix}-{name}.png")

    def shot(name):
        raw = work / f"{name}.png"
        sim.shot(raw)
        save(name, raw)

    # The status bar (the iPad shows the date) follows the system language, not the app's.
    set_system_language(args.udid, apple_lang, apple_locale)

    # Fresh install state: demo data, default settings, light mode, a clean status bar.
    subprocess.run(["xcrun", "simctl", "ui", args.udid, "appearance", "light"], check=True)
    subprocess.run(["xcrun", "simctl", "terminate", args.udid, BUNDLE], capture_output=True)
    subprocess.run(["xcrun", "simctl", "install", args.udid, str(args.app)], check=True)
    container = Path(subprocess.run(["xcrun", "simctl", "get_app_container", args.udid, BUNDLE, "data"],
                                    capture_output=True, text=True, check=True).stdout.strip())
    support = container / "Library/Application Support"
    support.mkdir(parents=True, exist_ok=True)
    subprocess.run([sys.executable, str(HERE / "demo_data.py"), str(support / "userdata.json")], check=True)
    reset_settings(args.udid, container)
    subprocess.run(["xcrun", "simctl", "status_bar", args.udid, "override", "--time", "9:41",
                    "--dataNetwork", "wifi", "--wifiMode", "active", "--wifiBars", "3", "--cellularMode",
                    "active", "--cellularBars", "4", "--batteryState", "discharging", "--batteryLevel", "100"],
                   check=True)

    def capture_screens():
        # Library and progress, from the seeded data.
        layout["to_library"](sim)
        shot("05-library")
        if args.device != "ipad":
            sim.tap("Lv ", contains=True)
        else:
            sim.tap_point(240, 53)  # "More" menu; sidebar rows aren't exposed to accessibility on iPad
            sim.tap(L("내 진행 · 배지"))
        time.sleep(1.5)
        shot("06-progress")

        # Staff notation (the default style) while playing.
        launch("builtin.single-ratamacue")
        sim.tap_until(L("재생"), appears=L("정지"))
        time.sleep(3)
        shot("03-practice-staff")
        sim.tap(L("정지"))

        # Challenge history of the Single Paradiddle.
        launch("builtin.single-paradiddle")
        sim.scroll_above(L("기록"), **layout["reveal_challenge"])
        sim.tap_until(L("기록"), appears=L("최근 기록"))
        time.sleep(1.5)
        shot("04-history")

    def capture_stage():
        # The challenge plays itself. Fever starts after 30 notes; burst through about five Flamacue
        # cycles (each ends in a quarter-note gap where the HUD settles) and keep the sharpest frame.
        # A run without a usable frame is played again.
        for attempt in range(4):
            launch("builtin.flamacue")
            sim.scroll_above(L("지금 템포 (%lld)", 90), **layout["reveal_challenge"])
            sim.tap_until(L("지금 템포 (%lld)", 90), appears=L("정지"))
            tapped = time.monotonic()
            time.sleep(11)
            try:
                boxes = stage_boxes(sim)
            except RuntimeError as error:
                # The accessibility tree sometimes comes back incomplete: play again rather than give up.
                print(f"{error}; playing again")
                continue
            frames = []
            while len(frames) < 24 and time.monotonic() - tapped < 20:
                frames.append(work / f"stage-{attempt}-{len(frames):02d}.png")
                sim.screenshot(frames[-1])
            # The run ends about 24 s after the tap; the result then counts up and reveals its stars.
            time.sleep(max(0, tapped + 31 - time.monotonic()))
            stage = sharpest_stage_frame(frames, boxes, layout["sharp"])
            if stage:
                shot("02-result")
                save("01-stage", stage)
                return
            print(f"no usable stage frame in {len(frames)} frames; playing again")
        sys.exit("no usable stage frame after four runs")

    launch()
    sim.wait_until_responsive()
    if args.only != "stage":
        capture_screens()
    if args.only != "screens":
        capture_stage()


def reset_settings(udid, container):
    """Clears the app's settings through the simulator's own `defaults`, in both places the app reads
    them from: its container, and the device-wide file that `simctl spawn defaults write <bundle id>`
    writes. Deleting the container's file alone changes nothing when the app has just been used (the
    preferences daemon still holds its copy) or when the device-wide file has a value. Stops the run
    if a setting survives: the screenshots would show it instead of the defaults."""
    preferences = container / f"Library/Preferences/{BUNDLE}.plist"
    domains = (str(preferences)[:-len(".plist")], BUNDLE)
    for domain in domains:
        subprocess.run(["xcrun", "simctl", "spawn", udid, "defaults", "delete", domain], capture_output=True)
    preferences.unlink(missing_ok=True)
    subprocess.run(["xcrun", "simctl", "spawn", udid, "killall", "cfprefsd"], capture_output=True)
    for domain in domains:
        left = subprocess.run(["xcrun", "simctl", "spawn", udid, "defaults", "read", domain, "practiceSettings.v1"],
                              capture_output=True)
        if left.returncode == 0:
            sys.exit(f"the practice settings in {domain} could not be cleared")


def set_system_language(udid, lang, locale):
    """Sets the simulator's language and region, rebooting it only when they change."""
    def spawn(*command):
        return subprocess.run(["xcrun", "simctl", "spawn", udid, *command], capture_output=True, text=True)
    languages = spawn("defaults", "read", "NSGlobalDomain", "AppleLanguages").stdout
    first = languages.strip("()\n ").split(",")[0].strip().strip('"')
    if first == lang and spawn("defaults", "read", "NSGlobalDomain", "AppleLocale").stdout.strip() == locale:
        return
    spawn("defaults", "write", "NSGlobalDomain", "AppleLanguages", "-array", lang)
    spawn("defaults", "write", "NSGlobalDomain", "AppleLocale", "-string", locale)
    subprocess.run(["xcrun", "simctl", "shutdown", udid], check=True)
    subprocess.run(["xcrun", "simctl", "boot", udid], check=True)
    subprocess.run(["xcrun", "simctl", "bootstatus", udid, "-b"], check=True, capture_output=True)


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
