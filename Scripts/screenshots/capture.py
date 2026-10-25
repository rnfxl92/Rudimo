#!/usr/bin/env python3
"""Captures the App Store screenshots of one device and language on a booted simulator.

    python3 Scripts/screenshots/capture.py --udid UDID --device iphone|ipad --lang ko [--app PATH]

Needs a Debug build of the app for the simulator (the `-autoplayChallenges` and
`-screenshotRudiment` launch arguments only exist in Debug), idb, and Pillow. The iPhone must be a
6.9" model (1320×2868, e.g. iPhone 17 Pro Max) and the iPad a 13" one (2064×2752).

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

# Points (or screenshot pixels for the boxes) that differ per device.
LAYOUT = {
    "iphone": dict(
        to_library=lambda s: (s.tap_point(41, 84), s.scroll_to_top()),  # back from the practice screen
        notation=(219, 238),
        reveal_challenge=None,  # the challenge buttons are on screen
        # Boxes in screenshot pixels: score digits, combo digits, judgment title, a patch of highway.
        score=(60, 420, 660, 520), combo=(1080, 410, 1260, 520), title=(360, 440, 960, 560),
        highway=(100, 900, 1220, 1500),
        # Largest blur ratios still sharp: settled digits measure about 0.34 (score) and 0.13 (combo).
        sharp=(0.5, 0.5)),
    "ipad": dict(
        to_library=lambda s: None,  # the sidebar is always there
        notation=(680, 250),
        reveal_challenge=dict(max_y=1150, x=680),  # lift the challenge buttons above the transport bar
        score=(720, 230, 1100, 350), combo=(1830, 230, 1990, 340), title=(1180, 240, 1600, 360),
        highway=(800, 900, 1900, 1400),
        sharp=(0.15, 0.4)),  # settled: about 0.10 and 0.15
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

    sim = Simulator(args.udid)
    layout = LAYOUT[args.device]
    prefix = "iPhone" if args.device == "iphone" else "iPad"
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
        Image.open(image_path).convert("RGB").save(out / f"{prefix}-{name}.png")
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
    (container / f"Library/Preferences/{BUNDLE}.plist").unlink(missing_ok=True)
    subprocess.run(["xcrun", "simctl", "spawn", args.udid, "killall", "cfprefsd"], capture_output=True)
    subprocess.run(["xcrun", "simctl", "status_bar", args.udid, "override", "--time", "9:41",
                    "--dataNetwork", "wifi", "--wifiMode", "active", "--wifiBars", "3", "--cellularMode",
                    "active", "--cellularBars", "4", "--batteryState", "discharging", "--batteryLevel", "100"],
                   check=True)

    def capture_screens():
        # Library and progress, from the seeded data.
        layout["to_library"](sim)
        shot("05-library")
        if args.device == "iphone":
            sim.tap("Lv ", contains=True)
        else:
            sim.tap_point(240, 53)  # "More" menu; sidebar rows aren't exposed to accessibility on iPad
            sim.tap(L("내 진행 · 배지"))
        time.sleep(1.5)
        shot("06-progress")

        # Staff notation while playing.
        launch("builtin.single-ratamacue")
        sim.tap_point(*layout["notation"])
        sim.tap_until(L("재생"), appears=L("정지"))
        time.sleep(3)
        shot("03-practice-staff")
        sim.tap(L("정지"))

        # Challenge history of the Single Paradiddle.
        launch("builtin.single-paradiddle")
        sim.tap(L("기록"))
        time.sleep(1.5)
        shot("04-history")

    def capture_stage():
        # The challenge plays itself. Fever starts after 30 notes; burst through about five Flamacue
        # cycles (each ends in a quarter-note gap where the HUD settles) and keep the sharpest frame.
        # A run without a usable frame is played again.
        for attempt in range(4):
            launch("builtin.flamacue")
            if layout["reveal_challenge"]:
                sim.scroll_above(L("지금 템포 (%lld)", 90), **layout["reveal_challenge"])
            sim.tap_until(L("지금 템포 (%lld)", 90), appears=L("정지"))
            tapped = time.monotonic()
            time.sleep(11)
            frames = []
            while len(frames) < 24 and time.monotonic() - tapped < 20:
                frames.append(work / f"stage-{attempt}-{len(frames):02d}.png")
                sim.screenshot(frames[-1])
            # The run ends about 24 s after the tap; the result then counts up and reveals its stars.
            time.sleep(max(0, tapped + 31 - time.monotonic()))
            stage = sharpest_stage_frame(frames, layout)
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


def sharpest_stage_frame(frames, b):
    """Mid-run the HUD digits roll and titles cross-fade, so most frames look smeared. A frame counts
    when it shows the stage (dark highway with notes on it), no system overlay, the green "Perfect"
    title and settled digits: a rolling digit turns solid pixels into mid-gray ones (score) or faded
    ones (combo), so their ratio to the solid ones rises. Returns the sharpest, or None."""
    scored = []
    for f in frames:
        im = Image.open(f).convert("RGB")
        highway = im.crop(b["highway"])
        gray = list(highway.convert("L").getdata())
        if has_overlay(im) or sum(gray) / len(gray) > 90:
            continue
        # After the last note the HUD is sharp too, but the highway is empty.
        notes = sum(1 for r, g, bl in highway.getdata()
                    if (r > 200 and 90 < g < 190 and bl < 100) or (bl > 200 and r < 100))
        if notes < 2000:
            continue
        if sum(1 for r, g, bl in im.crop(b["title"]).getdata() if g > 160 and r < 120 and bl < 140) <= 500:
            continue
        score = list(im.crop(b["score"]).convert("L").getdata())
        score_blur = sum(1 for p in score if 70 < p < 200) / max(1, sum(1 for p in score if p <= 70))
        combo = list(im.crop(b["combo"]).getdata())
        faded = sum(1 for r, g, bl in combo if r > 200 and 120 < g < 215 and 110 < bl < 210)
        combo_blur = faded / max(1, sum(1 for r, g, bl in combo if r > 200 and g < 120 and bl < 110))
        if score_blur <= b["sharp"][0] and combo_blur <= b["sharp"][1]:
            scored.append((score_blur + combo_blur, f))
    return min(scored)[1] if scored else None


if __name__ == "__main__":
    main()
