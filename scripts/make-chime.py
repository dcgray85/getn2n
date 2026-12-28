#!/usr/bin/env python3
"""Makes the chime both apps play when a string comes into tune.

    python3 scripts/make-chime.py Tuner/Resources/chime.wav ../Tuner-Android/app/src/main/res/raw/chime.wav

Two soft bell notes, E6 then B6: well above the guitar's open strings, and
over in a third of a second, because the tuner ignores the microphone while it
plays. If you change its length, change the pause too (ChimeCue in each app).
"""
import array
import math
import sys
import wave

RATE = 44_100
SECONDS = 0.35
NOTES = [(1318.51, 0.0), (1975.53, 0.08)]       # Hz, start
PARTIALS = [(1, 1.0), (2, 0.25), (3, 0.08)]     # a little brightness

samples = []
for n in range(int(RATE * SECONDS)):
    t = n / RATE
    value = 0.0
    for hz, start in NOTES:
        since = t - start
        if since < 0:
            continue
        attack = min(since / 0.004, 1)
        for multiple, level in PARTIALS:
            value += level * attack * math.exp(-since * 11 * multiple) * math.sin(2 * math.pi * hz * multiple * since)
    samples.append(value * min((SECONDS - t) / 0.03, 1))     # no click at the end

peak = max(abs(s) for s in samples)
data = array.array("h", (round(s / peak * 0.6 * 32_767) for s in samples))
for path in sys.argv[1:]:
    with wave.open(path, "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(data.tobytes())
