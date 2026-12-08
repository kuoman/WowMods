"""SoundHome - listens to system audio (WASAPI loopback) and presses Home twice
when the volume crosses a threshold.

Setup:   pip install -r requirements.txt
Run:     python soundhome.py        (run as admin if the game is elevated)

Live controls (console window must be focused):
    Up / Down      raise / lower threshold (by THRESHOLD_STEP)
    Right / Left   raise / lower delay between the two Home presses
    Q              quit
"""
import msvcrt
import random
import time

import numpy as np
import pyaudiowpatch as pa
import pydirectinput as di

# ---------------- CONFIG (edit here, or adjust live with arrow keys) ----------
THRESHOLD = 170          # RMS level (0-32767) that counts as "the sound"
THRESHOLD_STEP = 250
DELAY_BETWEEN_HOMES = 1.0 # seconds between the first and second Home press
DELAY_STEP = 0.1
DELAY_BEFORE_FIRST = 1.0  # seconds to wait after detection before first press
DELAY_BEFORE_FIRST_JITTER = 0.3   # +/- seconds of random variance on the first delay
DELAY_BETWEEN_HOMES_JITTER = 0.3  # +/- seconds of random variance on the between-Homes delay
COOLDOWN = 3.0           # seconds to ignore sound after a trigger
AUTO_HOME_INTERVAL = 31.0 # press Home once if this long passes with no Home press
CHUNK = 2048              # audio frames per read
# ------------------------------------------------------------------------------

di.PAUSE = 0.0


def jittered(base, jitter):
    """base +/- up to `jitter` seconds, uniformly random, never negative."""
    return max(0.0, base + random.uniform(-jitter, jitter))


def handle_keys():
    """Process console key presses; returns False to quit."""
    global THRESHOLD, DELAY_BETWEEN_HOMES
    while msvcrt.kbhit():
        ch = msvcrt.getwch()
        if ch in ("\x00", "\xe0"):  # arrow keys come as a 2-char sequence
            ch = msvcrt.getwch()
            if ch == "H":
                THRESHOLD += THRESHOLD_STEP
            elif ch == "P":
                THRESHOLD = max(0, THRESHOLD - THRESHOLD_STEP)
            elif ch == "M":
                DELAY_BETWEEN_HOMES += DELAY_STEP
            elif ch == "K":
                DELAY_BETWEEN_HOMES = max(0.0, DELAY_BETWEEN_HOMES - DELAY_STEP)
        elif ch in ("q", "Q"):
            return False
    return True


def main():
    p = pa.PyAudio()
    dev = p.get_default_wasapi_loopback()
    stream = p.open(
        format=pa.paInt16,
        channels=dev["maxInputChannels"],
        rate=int(dev["defaultSampleRate"]),
        input=True,
        input_device_index=dev["index"],
        frames_per_buffer=CHUNK,
    )
    print(f"Listening on: {dev['name']}")
    print("Up/Down = threshold, Left/Right = delay between Homes, Q = quit\n")

    last_trigger = 0.0
    last_home = time.time()
    try:
        while handle_keys():
            if time.time() - last_home >= AUTO_HOME_INTERVAL:
                print(f"\n  -> {AUTO_HOME_INTERVAL:.0f}s elapsed, pressing Home")
                di.press("home")
                last_home = time.time()
            # loopback delivers no data during silence, so don't block on read
            if stream.get_read_available() < CHUNK:
                time.sleep(0.01)
                continue
            data = np.frombuffer(stream.read(CHUNK, exception_on_overflow=False), dtype=np.int16)
            rms = float(np.sqrt(np.mean(data.astype(np.float64) ** 2)))
            print(f"\rlevel {rms:7.0f} | threshold {THRESHOLD:6d} | delay {DELAY_BETWEEN_HOMES:.1f}s   ",
                  end="", flush=True)

            if rms > THRESHOLD and time.time() - last_trigger > COOLDOWN:
                print(f"\n  -> triggered at level {rms:.0f} (threshold {THRESHOLD})")
                d1 = jittered(DELAY_BEFORE_FIRST, DELAY_BEFORE_FIRST_JITTER)
                d2 = jittered(DELAY_BETWEEN_HOMES, DELAY_BETWEEN_HOMES_JITTER)
                print(f"     delays: {d1:.2f}s, then {d2:.2f}s")
                time.sleep(d1)
                di.press("home")
                time.sleep(d2)
                di.press("home")
                last_home = last_trigger = time.time()
                stream.read(stream.get_read_available() or 1, exception_on_overflow=False)  # drop backlog
    finally:
        stream.close()
        p.terminate()


if __name__ == "__main__":
    main()
