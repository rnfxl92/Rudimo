#!/usr/bin/env python3
"""Writes a believable userdata.json for App Store screenshots: two weeks of practice, a level-7
profile, earned badges and a rising challenge history. The format follows UserLibrary.Snapshot
(JSONEncoder defaults, so dates are seconds since 2001-01-01).

Usage: python3 Scripts/screenshots/demo_data.py OUTPUT.json
capture.py runs it and copies the result to the app's Application Support/userdata.json.
"""
import datetime as dt
import json
import random
import re
import sys
from pathlib import Path

REFERENCE = dt.datetime(2001, 1, 1, tzinfo=dt.timezone.utc)
SCORING_VERSION = 2  # ScoreKeeper.scoringVersion

random.seed(7)
now = dt.datetime.now().astimezone()
today = now.date()


def stamp(day_offset, hour=19, minute=0):
    # Screenshots show 9:41 in the status bar, so nothing today may be later than that.
    if day_offset == 0:
        hour = min(hour, 8)
    day = today - dt.timedelta(days=day_offset)
    local = dt.datetime(day.year, day.month, day.day, hour, minute, tzinfo=now.tzinfo)
    return (local - REFERENCE).total_seconds()


def day_key(day_offset):
    return (today - dt.timedelta(days=day_offset)).isoformat()


def slug(name):
    out, word = [], ""
    for ch in name.lower().replace("#", ""):
        if ch.isalnum():
            word += ch
        elif word:
            out.append(word)
            word = ""
    if word:
        out.append(word)
    return "builtin." + "-".join(out)


# name: (practice minutes, last BPM, best BPM, best stars, best accuracy, best score, ladder BPM, favorite)
RUDIMENTS = {
    "Single Stroke Roll": (95, 132, 140, 3, 0.97, 9820, 135, True),
    "Double Stroke Open Roll": (70, 112, 120, 2, 0.91, 7640, 115, False),
    "Five Stroke Roll": (34, 96, 100, 2, 0.88, 5210, None, False),
    "Single Paradiddle": (88, 118, 124, 3, 0.98, 10450, 124, True),
    "Double Paradiddle": (26, 100, 104, 2, 0.86, 4980, None, False),
    "Flam": (22, 90, 96, 2, 0.89, 3870, None, False),
    "Flam Accent": (31, 104, 108, 2, 0.90, 6120, 100, False),
    "Flam Tap": (40, 110, 116, 3, 0.95, 8340, 110, True),
    "Flamacue": (24, 90, 94, 2, 0.93, 6480, 90, False),
    "Flam Paradiddle": (52, 96, 102, 2, 0.92, 7020, 95, False),
    "Swiss Army Triplet": (18, 120, 126, 1, 0.78, 3310, None, False),
    "Drag": (15, 88, 92, 1, 0.74, 2650, None, False),
    "Single Ratamacue": (20, 84, 90, 1, 0.81, 3020, None, False),
    "Seven Stroke Roll": (12, 92, 92, None, None, None, None, False),
}

stats = {}
for i, (name, (minutes, last, best, stars, acc, score, ladder, fav)) in enumerate(RUDIMENTS.items()):
    s = {"practiceSeconds": minutes * 60.0, "favorite": fav, "lastPracticed": stamp(i % 6, 20, i * 3)}
    if last:
        s["lastBPM"] = last
        s["bestBPM"] = best
    if stars is not None:
        s.update(bestStars=stars, bestAccuracy=acc, bestScore=score, scoringVersion=SCORING_VERSION)
    if ladder:
        s["ladderBPM"] = ladder
    stats[slug(name)] = s

# The same minutes spread over the days: a 12-day streak ending today (26 min so far), after a gap.
total_minutes = sum(r[0] for r in RUDIMENTS.values())
weights = {o: random.uniform(0.8, 1.6) for o in range(1, 12)}
weights.update({o: random.uniform(0.4, 0.9) for o in (14, 15, 17, 19, 20)})
scale = (total_minutes - 26) / sum(weights.values())
day_minutes = {o: round(w * scale) for o, w in weights.items()}
day_minutes[1] += total_minutes - 26 - sum(day_minutes.values())  # absorb rounding
day_minutes[0] = 26
daily = {day_key(o): m * 60.0 for o, m in day_minutes.items()}

# Accuracy and tempo climbing over two weeks on the Single Paradiddle.
history = []
for k, (offset, bpm, acc, mean, spread) in enumerate([
        (14, 100, 0.84, 9.0, 31.0), (11, 104, 0.87, 7.5, 28.0), (10, 104, 0.89, 6.0, 26.0),
        (8, 108, 0.90, 5.5, 24.0), (7, 112, 0.88, 6.5, 25.0), (5, 112, 0.93, 4.0, 21.0),
        (4, 116, 0.92, 3.5, 20.0), (2, 120, 0.95, 2.5, 17.0), (1, 120, 0.96, 2.0, 15.0),
        (0, 124, 0.98, -1.5, 12.0)]):
    stars = 3 if acc >= 0.95 else 2 if acc >= 0.85 else 1
    history.append({"offset": offset, "date": stamp(offset, 19, 10 + k), "bpm": bpm, "accuracy": acc,
                    "stars": stars, "meanMs": mean, "spreadMs": spread, "microphone": k % 4 == 3})
assert stats[slug("Single Paradiddle")]["ladderBPM"] == max(h["bpm"] for h in history if h["accuracy"] >= 0.9)

# Daily challenges done on streak days whose pick (DailyChallenge.forDay: FNV-1a over the day key,
# over the PAS rudiments in library order) is one this profile already plays at two stars or more.
library = (Path(__file__).resolve().parents[2] / "Rudiment/Model/RudimentLibrary.swift").read_text()
PAS = re.findall(r'number: \d+, name: "([^"]+)"', library)
def daily_pick(key):
    h = 0xCBF29CE484222325
    for byte in key.encode():
        h = ((h ^ byte) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return PAS[h % len(PAS)]
daily_done = {}
for o in range(1, 12):
    name = daily_pick(day_key(o))
    best_stars = RUDIMENTS[name][3] if name in RUDIMENTS else None
    if (best_stars or 0) >= 2:
        daily_done[day_key(o)] = slug(name)

# XP by the app's rules (Leveling), day by day: practice seconds / 10, challenges, routines (five, the
# last two days ago) and daily challenges. Challenges outside the history are spread over the days.
CHALLENGES, MIC_CHALLENGES, ROUTINE_DAYS = 46, 6, (9, 6, 4, 3, 2)
def challenge_xp(stars, accuracy, mic):
    return 10 + stars * 20 + int(accuracy * 20) + (10 if mic else 0)
day_xp = {o: m * 60 // 10 for o, m in day_minutes.items()}
for h in history:
    day_xp[h["offset"]] += challenge_xp(h["stars"], h["accuracy"], h["microphone"])
mics_left = MIC_CHALLENGES - sum(h["microphone"] for h in history)
days = sorted(day_minutes, reverse=True)
mic_days = [h["offset"] for h in history if h["microphone"]]
for n in range(CHALLENGES - len(history)):
    day = days[n % len(days)]
    day_xp[day] += challenge_xp(2, 0.88, n < mics_left)
    if n < mics_left:
        mic_days.append(day)
for o in ROUTINE_DAYS:
    day_xp[o] += 50
for key in daily_done:
    day_xp[(today - dt.date.fromisoformat(key)).days] += 100
xp = sum(day_xp.values())

def level_for(points):
    level = 1
    while points >= 100 * level:
        points -= 100 * level
        level += 1
    return level
level = level_for(xp)

# Badges, dated on the day their condition was first met.
def first_day(reached):
    running = 0.0
    for o in sorted(day_minutes, reverse=True):
        running += day_minutes[o] * 60
        if reached(running):
            return o
cleared_120 = [h["offset"] for h in history if h["bpm"] >= 120 and h["accuracy"] >= 0.9]
earned = [("first-steps", max(day_minutes)), ("first-challenge", max(day_minutes)),
          ("hour", first_day(lambda s: s >= 3600)),
          ("explorer", 14), ("three-stars", 11), ("real-pad", max(mic_days)), ("streak-7", 5),
          ("ladder-120", max(cleared_120)), ("routine", min(ROUTINE_DAYS))]
if total_minutes * 60 >= 36000:
    earned.append(("ten-hours", first_day(lambda s: s >= 36000)))
if level >= 10:
    running = 0
    for o in days:
        running += day_xp[o]
        if level_for(running) >= 10:
            earned.append(("level-10", o))
            break
assert all(offset in day_minutes for _, offset in earned), "a badge dated on a day without practice"
badges = {bid: stamp(offset) for bid, offset in earned}
assert all(h["offset"] in day_minutes for h in history), "a challenge on a day without practice"
for h in history:
    del h["offset"]

snapshot = {
    "customRudiments": [],
    "customRoutines": [],
    "stats": stats,
    "dailySeconds": daily,
    "badges": badges,
    "dailyCompleted": daily_done,
    "xp": xp,
    "challengesPlayed": CHALLENGES,
    "micChallengesPlayed": MIC_CHALLENGES,
    "routinesCompleted": len(ROUTINE_DAYS),
    "challengeHistory": {slug("Single Paradiddle"): history},
}

with open(sys.argv[1], "w", encoding="utf-8") as f:
    json.dump(snapshot, f)
print("wrote", sys.argv[1], f"- {total_minutes} min over {len(daily)} days, {xp} XP (level {level}),",
      f"badges: {', '.join(b for b, _ in earned)}")
