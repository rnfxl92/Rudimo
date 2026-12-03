"""Tests of the screenshot scripts, run without a simulator:

    python3 -m unittest discover -s Scripts/screenshots

The simulator is replaced by one that returns accessibility trees and records taps; idb and simctl
by a recorder of the commands they would have been given.
"""
import ast
import subprocess
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from PIL import Image, ImageDraw

import capture
import sim

HERE = Path(__file__).resolve().parent
STORE = HERE.parent.parent / "fastlane/screenshots"


def element(label=None, identifier=None, x=100, y=100, width=40, height=20):
    return {"AXLabel": label, "AXUniqueId": identifier,
            "frame": {"x": x, "y": y, "width": width, "height": height}}


class ScriptedSimulator(sim.Simulator):
    """Returns the given accessibility trees one read after the other (the last one stays) and
    records taps instead of sending them."""

    def __init__(self, *trees):
        super().__init__("SCRIPTED")
        self.trees = list(trees)
        self.reads = 0
        self.taps = []
        self.swipes = 0

    def elements(self, attempts=5):
        self.reads += 1
        return self.trees.pop(0) if len(self.trees) > 1 else self.trees[0]

    def tap_point(self, x, y, settle=0.8):
        self.taps.append((x, y))

    def swipe(self, x1, y1, x2, y2):
        self.swipes += 1


class NoWaiting(unittest.TestCase):
    """Sleeps return at once, so that waiting loops run through in no time."""

    def setUp(self):
        patcher = mock.patch.object(sim.time, "sleep", lambda seconds: None)
        patcher.start()
        self.addCleanup(patcher.stop)


class TapUntilTests(NoWaiting):
    def test_a_sheet_that_opens_slowly_is_not_an_error(self):
        # The history button opens a sheet. The first read after the tap shows the sheet's "Done"
        # only; its "Recent" title comes with the next read. The button is gone by then.
        button, done, recent = element("History", x=10, y=20), element("Done"), element("Recent")
        device = ScriptedSimulator([button], [done], [done, recent])
        device.tap_until("History", appears="Recent")
        self.assertEqual(device.taps, [(30, 30)])

    def test_a_dropped_tap_is_repeated(self):
        button, stop = element("Play", x=10, y=20), element("Stop")
        # The first tap is lost: the button is still there when the screen has had its reads (one
        # to find it, six to see what it opened, one more look before tapping again, one to find
        # it again). The second tap lands.
        device = ScriptedSimulator(*[[button]] * 9, [stop])
        device.tap_until("Play", appears="Stop")
        self.assertEqual(device.taps, [(30, 30), (30, 30)])

    def test_a_sheet_that_opens_after_all_the_looks_is_not_tapped_at_again(self):
        # Slower still: the sheet's title shows only when the tap would be repeated, and the button
        # that opened it is gone.
        button, done, recent = element("History", x=10, y=20), element("Done"), element("Recent")
        device = ScriptedSimulator([button], *[[done]] * 7, [done, recent])
        device.tap_until("History", appears="Recent")
        self.assertEqual(device.taps, [(30, 30)])

    def test_what_showed_up_in_the_meantime_is_seen_before_tapping_again(self):
        # The last look missed it by a moment, and the old button is still in the tree next to it.
        button, stop = element("Play", x=10, y=20), element("Stop")
        device = ScriptedSimulator([button], *[[button]] * 6, [button, stop])
        device.tap_until("Play", appears="Stop")
        self.assertEqual(device.taps, [(30, 30)])

    def test_a_point_is_not_tapped_again_on_the_screen_it_led_to(self):
        # The library shows up between the last look and the next tap: the back button's point
        # belongs to another button there.
        practice, library = [element("Play")], [element("Song stage", identifier="song-stages")]
        device = ScriptedSimulator(*[practice] * 6, library)
        device.tap_point_until(41, 84, identifier="song-stages")
        self.assertEqual(device.taps, [(41, 84)])

    def test_a_point_is_tapped_again_when_the_tap_was_lost(self):
        practice, library = [element("Play")], [element("Song stage", identifier="song-stages")]
        device = ScriptedSimulator(*[practice] * 8, library)
        device.tap_point_until(41, 84, identifier="song-stages")
        self.assertEqual(device.taps, [(41, 84), (41, 84)])

    def test_a_first_tree_without_the_button_is_looked_at_again(self):
        # Right after a launch idb can return a tree without the app's elements.
        button, stop = element("Play", x=10, y=20), element("Stop")
        device = ScriptedSimulator([], [], [button], [stop])
        device.tap_until("Play", appears="Stop")
        self.assertEqual(device.taps, [(30, 30)])

    def test_a_point_is_not_tapped_again_once_its_screen_is_gone(self):
        # The back tap worked, and the library came up without the element that is looked for (it
        # was scrolled): the practice screen's play button is gone, so the point is left alone.
        elsewhere = [element("Routines")]
        device = ScriptedSimulator(elsewhere)
        with self.assertRaisesRegex(RuntimeError, "never showed 'song-stages'"):
            device.tap_point_until(41, 84, still=dict(label="Play"), identifier="song-stages")
        self.assertEqual(device.taps, [(41, 84)])

    def test_the_button_can_be_found_by_part_of_its_label(self):
        device = ScriptedSimulator([element("Lv 12, 3 of 8")], [element("My progress")])
        device.tap_until("Lv ", appears="My progress", contains=True)
        self.assertEqual(len(device.taps), 1)

    def test_a_button_that_is_not_there_is_an_error(self):
        device = ScriptedSimulator([element("Something else")])
        with self.assertRaisesRegex(RuntimeError, "no element labeled 'History'"):
            device.tap_until("History", appears="Recent")
        self.assertEqual(device.taps, [])

    def test_it_gives_up_when_nothing_ever_shows(self):
        device = ScriptedSimulator([element("History")])
        with self.assertRaisesRegex(RuntimeError, "never showed 'Recent'"):
            device.tap_until("History", appears="Recent", attempts=3)
        self.assertEqual(len(device.taps), 3)


class WaitForTests(NoWaiting):
    def test_it_waits_for_a_label(self):
        device = ScriptedSimulator([], [], [element("Result")])
        device.wait_for(label="Result")
        self.assertEqual(device.reads, 3)

    def test_it_waits_for_an_identifier(self):
        device = ScriptedSimulator([element("Song stage", identifier="other")],
                                   [element("Song stage", identifier="song-stages")])
        device.wait_for(identifier="song-stages")
        self.assertEqual(device.reads, 2)

    def test_a_title_is_found_as_a_label_or_as_an_identifier(self):
        # A navigation bar is a group named by its title on one device and a heading on another.
        self.assertTrue(ScriptedSimulator([element(identifier="Single Ratamacue")]).has(either="Single Ratamacue"))
        self.assertTrue(ScriptedSimulator([element("Single Ratamacue")]).has(either="Single Ratamacue"))
        self.assertFalse(ScriptedSimulator([element("Single Paradiddle")]).has(either="Single Ratamacue"))

    def test_what_never_shows_is_an_error(self):
        device = ScriptedSimulator([element("Practice")])
        with self.assertRaisesRegex(RuntimeError, "'song-stages' never showed"):
            device.wait_for(identifier="song-stages", polls=4)
        self.assertEqual(device.reads, 4)


class ScrollAboveTests(NoWaiting):
    def test_a_button_above_the_screen_is_not_in_reach(self):
        device = ScriptedSimulator([element("History", x=80, y=-30)])
        with self.assertRaises(RuntimeError):
            device.scroll_above("History", max_y=500, x=8)

    def test_a_button_that_stays_put_in_reach_is(self):
        device = ScriptedSimulator([element("History", y=900)], [element("History", y=400)])
        device.scroll_above("History", max_y=500, x=8)
        self.assertEqual(device.swipes, 1)


class CommandTests(unittest.TestCase):
    def test_every_command_of_the_driver_has_a_time_limit(self):
        calls = []

        def record(command, **options):
            calls.append((command, options))
            return SimpleNamespace(returncode=0, stdout="[]", stderr="")

        with mock.patch.object(sim.subprocess, "run", record), mock.patch.object(sim.time, "sleep", lambda s: None):
            device = sim.Simulator("UDID", display=1)
            device.elements()
            device.tap_point(1, 2)
            device.swipe(1, 2, 3, 4)
            device.screenshot("/tmp/nowhere.png")
        self.assertEqual([command[:3] for command, _ in calls],
                         [["idb", "ui", "describe-all"], ["idb", "ui", "tap"], ["idb", "ui", "swipe"],
                          ["xcrun", "simctl", "io"]])
        for command, options in calls:
            self.assertGreater(options.get("timeout", 0), 0, command)

    def test_a_tap_that_idb_refuses_is_tried_again(self):
        # Right after a reboot: "layout has moved to a display that is not lit yet" (the Duo).
        answers = [1, 1, 0]
        calls = []

        def refuse_twice(command, **options):
            calls.append(command)
            return SimpleNamespace(returncode=answers.pop(0), stdout="",
                                   stderr="layout has moved to a display that is not lit yet")

        with mock.patch.object(sim.subprocess, "run", refuse_twice), mock.patch.object(sim.time, "sleep", lambda s: None):
            sim.Simulator("UDID").tap_point(418, 194)
        self.assertEqual(len(calls), 3)

    def test_a_tap_that_failed_for_another_reason_is_not_sent_again(self):
        # The tap may have been made and only its answer lost: sent again, it would land on the
        # screen the first one opened.
        calls = []

        def fail(command, **options):
            calls.append(command)
            return SimpleNamespace(returncode=1, stdout="", stderr="connection reset")

        with mock.patch.object(sim.subprocess, "run", fail), mock.patch.object(sim.time, "sleep", lambda s: None):
            with self.assertRaisesRegex(RuntimeError, "connection reset"):
                sim.Simulator("UDID").tap_point(418, 194)
        self.assertEqual(len(calls), 1)

    def test_a_tap_that_idb_keeps_refusing_is_an_error(self):
        def refuse(command, **options):
            return SimpleNamespace(returncode=1, stdout="", stderr="Simulator display is still changing")

        with mock.patch.object(sim.subprocess, "run", refuse), mock.patch.object(sim.time, "sleep", lambda s: None):
            with self.assertRaisesRegex(RuntimeError, r"tap \(418, 194\).*still changing"):
                sim.Simulator("UDID").tap_point(418, 194)

    def test_a_command_that_hangs_stops_the_run_with_its_name(self):
        def hang(command, **options):
            raise subprocess.TimeoutExpired(command, options["timeout"])

        with mock.patch.object(sim.subprocess, "run", hang):
            with self.assertRaisesRegex(sim.CommandTimeout, r"idb ui describe-all .* 30 s"):
                sim.Simulator("UDID").elements()
        # What a retry may cure is a RuntimeError (a tree that came back incomplete, a lost tap).
        # A command that hangs is not one of those.
        self.assertFalse(issubclass(sim.CommandTimeout, RuntimeError))

    def test_no_script_runs_a_command_without_the_limit(self):
        # Everything goes through sim.run; the one subprocess call left is the one inside it.
        for name, allowed in (("sim.py", 1), ("capture.py", 0)):
            tree = ast.parse((HERE / name).read_text())
            direct = [node.lineno for node in ast.walk(tree)
                      if isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute)
                      and isinstance(node.func.value, ast.Name) and node.func.value.id == "subprocess"]
            self.assertEqual(len(direct), allowed, f"{name}: subprocess called directly on lines {direct}")


def duo_frame(background, disk=None, square=None):
    """A frame the size of the Duo's cover display in one gray, with a black disk where the simulator
    draws the camera (it measured x 1199 to 1309, y 88 to 198) or a black square."""
    image = Image.new("L", (1398, 2034), background)
    draw = ImageDraw.Draw(image)
    if disk:
        draw.ellipse(disk, fill=0)
    if square:
        draw.rectangle(square, fill=0)
    return image


CAMERA = (1199, 88, 1309, 198)


class OverlayTests(unittest.TestCase):
    def test_the_duo_camera_is_found_on_the_stage_and_on_a_light_screen(self):
        self.assertTrue(sim.has_overlay(duo_frame(14, disk=CAMERA)))
        self.assertTrue(sim.has_overlay(duo_frame(245, disk=CAMERA)))

    def test_the_duo_camera_is_found_on_a_background_that_is_nearly_black(self):
        self.assertTrue(sim.has_overlay(duo_frame(6, disk=CAMERA)))

    def test_a_black_square_is_not_the_camera(self):
        # The square the old check looked at, and the whole box around the disk.
        self.assertFalse(sim.has_overlay(duo_frame(14, square=(1214, 103, 1294, 183))))
        self.assertFalse(sim.has_overlay(duo_frame(14, square=CAMERA)))
        # A dark panel that covers the corner.
        self.assertFalse(sim.has_overlay(duo_frame(14, square=(1000, 0, 1397, 400))))
        # Squares between the two: black where the disk is sampled inside and light where it is
        # sampled outside, unless both circles lie close to the disk's edge.
        for half in range(40, 62, 2):
            square = (1254 - half, 143 - half, 1254 + half, 143 + half)
            self.assertFalse(sim.has_overlay(duo_frame(14, square=square)), square)
        self.assertFalse(sim.has_overlay(duo_frame(14, square=(1210, 99, 1298, 187))))

    def test_a_screen_without_the_camera_is_clean(self):
        self.assertFalse(sim.has_overlay(duo_frame(14)))
        self.assertFalse(sim.has_overlay(duo_frame(245)))
        self.assertFalse(sim.has_overlay(duo_frame(0)))

    def test_the_store_screenshots_are_clean(self):
        shots = sorted((STORE / "ko").glob("*.png"))
        self.assertEqual(len(shots), 18)
        for shot in shots:
            self.assertFalse(sim.has_overlay(Image.open(shot)), shot.name)


class BlankTests(NoWaiting):
    def test_a_display_that_is_off_is_blank(self):
        self.assertTrue(sim.is_blank(Image.new("RGB", (1398, 2034), "black")))
        self.assertTrue(sim.is_blank(Image.new("RGB", (1398, 2034), (14, 14, 22))))

    def test_a_stray_pixel_does_not_make_a_display_that_is_off_a_screen(self):
        frame = Image.new("RGB", (1398, 2034), "black")
        frame.putpixel((0, 0), (255, 255, 255))
        self.assertTrue(sim.is_blank(frame))
        ImageDraw.Draw(frame).rectangle((0, 0, 30, 30), fill="white")
        self.assertTrue(sim.is_blank(frame))

    def test_the_app_is_not_blank(self):
        for shot in sorted((STORE / "ko").glob("*.png")):
            self.assertFalse(sim.is_blank(Image.open(shot)), shot.name)

    def test_a_blank_frame_is_never_returned_as_a_screenshot(self):
        class Dark(sim.Simulator):
            def screenshot(self, path):
                Image.new("RGB", (1398, 2034), "black").save(path)

        with tempfile.TemporaryDirectory() as folder:
            with self.assertRaisesRegex(RuntimeError, "shows nothing"):
                Dark("UDID", display=3).shot(Path(folder) / "shot.png", attempts=3)

    def test_a_display_that_shows_nothing_is_not_ready(self):
        class Dark(sim.Simulator):
            def screenshot(self, path):
                Image.new("RGB", (1398, 2034), "black").save(path)

        clock = iter(range(0, 10_000))
        with mock.patch.object(sim.time, "monotonic", lambda: next(clock)):
            with self.assertRaisesRegex(RuntimeError, "shows nothing"):
                Dark("UDID", display=3).wait_until_responsive(timeout=30)


class Screens(sim.Simulator):
    """A device with named screens. A tap moves from one screen to another when `moves` has an entry
    for the screen and the point; taps listed in `dropped` (by their number, from 1) are lost, as a
    busy simulator loses them. Screenshots are plain frames of the given size."""

    def __init__(self, trees, moves, size, start, dropped=()):
        super().__init__("SCREENS")
        self.trees, self.moves, self.size = trees, moves, size
        self.screen = start
        self.dropped = set(dropped)
        self.tap_count = 0
        self.shown_when_shot = []
        self.after_shot = None  # the screen that comes up right after a screenshot, if any
        self.empty_reads = 0    # how many of the next reads after a screenshot come back empty
        self._empty = 0

    def elements(self, attempts=5):
        if self._empty:
            self._empty -= 1
            return []
        return self.trees[self.screen]

    def tap_point(self, x, y, settle=0.8):
        self.tap_count += 1
        if self.tap_count not in self.dropped:
            self.screen = self.moves.get((self.screen, (x, y)), self.screen)

    def screenshot(self, path):
        self.shown_when_shot.append(self.screen)
        image = Image.new("RGB", self.size, "white")
        ImageDraw.Draw(image).rectangle((100, 400, 300, 900), fill="black")
        image.save(path)
        if self.after_shot:
            self.screen = self.after_shot
        self._empty, self.empty_reads = self.empty_reads, 0


class ScreenFlowTests(NoWaiting):
    """The library and the progress sheet of a phone: back from the practice screen, a shot, the
    level row, a shot."""

    BACK, LEVEL, SIZE = (41, 84), (120, 310), (1320, 2868)
    TREES = {
        "practice": [element("Play")],
        "library": [element("Song stage", identifier="song-stages"),
                    element("Lv 12", x=100, y=300)],
        "progress": [element("My progress")],
    }
    MOVES = {("practice", BACK): "library", ("library", LEVEL): "progress"}

    def shots(self, folder, dropped=()):
        device = Screens(self.TREES, self.MOVES, self.SIZE, "practice", dropped)
        layout = dict(prefix="iPhone", size=self.SIZE, back=self.BACK,
                      library=lambda L: [dict(identifier="song-stages")])
        labels = {"내 진행": "My progress", "재생": "Play"}
        shots = capture.Shots(device, layout, "iphone", labels.__getitem__, Path(folder) / "out",
                              Path(folder) / "work", launch=None)
        return device, shots

    def saved(self, folder):
        return sorted(path.name for path in (Path(folder) / "out").glob("*.png"))

    def test_both_screens_are_saved_under_their_names(self):
        with tempfile.TemporaryDirectory() as folder:
            device, shots = self.shots(folder)
            shots.capture_library_and_progress()
            self.assertEqual(self.saved(folder), [])  # not before the run has all of its shots
            shots.publish()
            self.assertEqual(self.saved(folder), ["iPhone-05-library.png", "iPhone-06-progress.png"])
            self.assertEqual(device.shown_when_shot, ["library", "progress"])

    def test_a_lost_tap_on_the_back_button_is_repeated(self):
        with tempfile.TemporaryDirectory() as folder:
            device, shots = self.shots(folder, dropped=[1])
            shots.capture_library_and_progress()
            self.assertEqual(device.shown_when_shot, ["library", "progress"])

    def test_a_lost_tap_on_the_level_row_is_repeated(self):
        with tempfile.TemporaryDirectory() as folder:
            # Tap 1 is the back button, tap 2 the status bar (to the top), tap 3 the level row.
            device, shots = self.shots(folder, dropped=[3])
            shots.capture_library_and_progress()
            self.assertEqual(device.shown_when_shot, ["library", "progress"])

    def test_the_practice_screen_is_never_saved_as_the_library(self):
        with tempfile.TemporaryDirectory() as folder:
            device, shots = self.shots(folder, dropped=range(1, 100))
            with self.assertRaises(RuntimeError):
                shots.capture_library_and_progress()
            self.assertEqual(device.shown_when_shot, [])

    def test_the_library_is_never_saved_as_the_progress_sheet(self):
        with tempfile.TemporaryDirectory() as folder:
            device, shots = self.shots(folder, dropped=range(3, 100))
            with self.assertRaises(RuntimeError):
                shots.capture_library_and_progress()
            self.assertEqual(device.shown_when_shot, ["library"])

    def test_a_run_that_stops_leaves_the_store_folder_as_it_was(self):
        # The library was taken and the progress sheet never opened. Saving as it went, the run
        # left a new library next to the old progress sheet: six files still, of two different runs.
        with tempfile.TemporaryDirectory() as folder:
            out = Path(folder) / "out"
            out.mkdir()
            for name in ("iPhone-05-library.png", "iPhone-06-progress.png"):
                (out / name).write_bytes(b"the shot of an earlier run")
            device, shots = self.shots(folder, dropped=range(3, 100))
            with self.assertRaises(RuntimeError):
                shots.capture_library_and_progress()
            for name in ("iPhone-05-library.png", "iPhone-06-progress.png"):
                self.assertEqual((out / name).read_bytes(), b"the shot of an earlier run", name)

    def test_a_screen_that_changes_while_it_is_captured_is_not_saved(self):
        # The marker was there before the screenshot; overlays can keep a screenshot waiting for
        # seconds, and the frame that is kept in the end may show something else.
        with tempfile.TemporaryDirectory() as folder:
            device, shots = self.shots(folder)
            device.after_shot = "practice"
            with self.assertRaisesRegex(RuntimeError, "05-library.*changed"):
                shots.capture_library_and_progress()
            shots.publish()
            self.assertEqual(self.saved(folder), [])

    def test_one_incomplete_tree_does_not_throw_a_good_run_away(self):
        # idb now and then returns a tree without the app's elements. The frame is taken again and
        # checked again, instead of ending the run.
        with tempfile.TemporaryDirectory() as folder:
            device, shots = self.shots(folder)
            device.empty_reads = 1
            shots.capture_library_and_progress()
            shots.publish()
            self.assertEqual(self.saved(folder), ["iPhone-05-library.png", "iPhone-06-progress.png"])
            self.assertEqual(device.shown_when_shot, ["library", "library", "progress"])

    def test_nothing_is_replaced_when_the_shots_cannot_all_be_put_in_place(self):
        # The second of two shots cannot be written (a full disk): the first must not be in the
        # store folder either, next to the old second one.
        with tempfile.TemporaryDirectory() as folder:
            out = Path(folder) / "out"
            out.mkdir()
            for name in ("iPhone-05-library.png", "iPhone-06-progress.png"):
                (out / name).write_bytes(b"the shot of an earlier run")
            device, shots = self.shots(folder)
            shots.capture_library_and_progress()
            copy, copies = capture.shutil.copyfile, []

            def full_disk(source, target):
                copies.append(target)
                if len(copies) == 2:
                    raise OSError("No space left on device")
                return copy(source, target)

            with mock.patch.object(capture.shutil, "copyfile", full_disk):
                with self.assertRaises(OSError):
                    shots.publish()
            self.assertEqual(sorted(path.name for path in out.iterdir()), ["iPhone-05-library.png", "iPhone-06-progress.png"])
            for name in ("iPhone-05-library.png", "iPhone-06-progress.png"):
                self.assertEqual((out / name).read_bytes(), b"the shot of an earlier run", name)

    def test_nothing_is_replaced_when_a_shot_cannot_be_moved_into_place(self):
        # Both shots are written next to their places; the second cannot replace the old one (a
        # file that is locked). The first must not stay replaced.
        with tempfile.TemporaryDirectory() as folder:
            out = Path(folder) / "out"
            out.mkdir()
            for name in ("iPhone-05-library.png", "iPhone-06-progress.png"):
                (out / name).write_bytes(b"the shot of an earlier run")
            device, shots = self.shots(folder)
            shots.capture_library_and_progress()
            replace, calls = capture.os.replace, []

            def locked(source, target):
                calls.append(target)
                if len(calls) == 4:  # old 1 aside, new 1 in, old 2 aside, new 2 in
                    raise PermissionError("Operation not permitted")
                return replace(source, target)

            with mock.patch.object(capture.os, "replace", locked):
                with self.assertRaises(PermissionError):
                    shots.publish()
            self.assertEqual(sorted(path.name for path in out.iterdir()), ["iPhone-05-library.png", "iPhone-06-progress.png"])
            for name in ("iPhone-05-library.png", "iPhone-06-progress.png"):
                self.assertEqual((out / name).read_bytes(), b"the shot of an earlier run", name)

    def test_a_shot_of_another_size_is_not_saved(self):
        with tempfile.TemporaryDirectory() as folder:
            device, shots = self.shots(folder)
            device.size = (1206, 2622)  # another iPhone
            with self.assertRaisesRegex(SystemExit, "1206x2622, not 1320x2868"):
                shots.capture_library_and_progress()
            shots.publish()
            self.assertEqual(self.saved(folder), [])


class StageFlowTests(NoWaiting):
    def test_a_command_that_hangs_ends_the_run_instead_of_playing_the_challenge_again(self):
        class Hanging(sim.Simulator):
            launches = 0

            def scroll_above(self, label, max_y, x, attempts=5):
                pass

            def tap_until(self, label, appears, attempts=4, contains=False, polls=6):
                pass

            def elements(self, attempts=5):
                raise sim.CommandTimeout("idb ui describe-all --udid gave no answer in 30 s")

        def launch(rudiment=None):
            Hanging.launches += 1

        with tempfile.TemporaryDirectory() as folder:
            layout = dict(prefix="iPhone", size=(1320, 2868), back=None, library=lambda L: [],
                          reveal_challenge=dict(max_y=760, x=10), sharp=(0.11, 0.10))
            shots = capture.Shots(Hanging("UDID"), layout, "iphone", lambda key, *values: key,
                                  Path(folder) / "out", Path(folder) / "work", launch)
            with self.assertRaises(sim.CommandTimeout):
                shots.capture_stage()
            self.assertEqual(Hanging.launches, 1)


if __name__ == "__main__":
    unittest.main()
