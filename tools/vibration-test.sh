#!/bin/bash
# Plays eight short patterns on the built-in controller and asks for a grade after each. Changes nothing permanently.
#   sudo bash tools/vibration-test.sh
# Linux knows two rumble channels, "strong" (A) and "weak" (B). This shows which one feels finer on your device.
set -uo pipefail
[ "$(cat /sys/class/dmi/id/product_name)" = "AYANEO 2S" ] || { echo "not an AYANEO 2S"; exit 1; }
[ "$EUID" = 0 ] || { echo "please run with sudo"; exit 1; }
E=
for d in /sys/class/input/event*; do
  [ "$(cat "$d/device/phys" 2>/dev/null)" = usb-0000:c4:00.3-4/input0 ] && [ "$(cat "$d/device/id/product")" = 028e ] && E=$(basename "$d")
done
[ -n "$E" ] || { echo "built-in controller not found"; exit 1; }
F=/dev/input/$E; [ -e "$F" ] || F=/dev/inputplumber/sources/$E   # InputPlumber moves the device it hides
python3 -I - "$F" <<'PY'
import sys, time
import evdev
from evdev import ecodes as e, ff
ask = open("/dev/tty")
dev = evdev.InputDevice(sys.argv[1])
def pulse(strong, weak, ms):
    r = ff.Rumble(strong_magnitude=0xFFFF * strong // 100, weak_magnitude=0xFFFF * weak // 100)
    i = dev.upload_effect(ff.Effect(e.FF_RUMBLE, -1, 0, ff.Trigger(0, 0), ff.Replay(ms, 0), ff.EffectType(ff_rumble_effect=r)))
    try:
        dev.write(e.EV_FF, i, 1); time.sleep(ms / 1000 + 0.02)
    finally:
        dev.write(e.EV_FF, i, 0); dev.erase_effect(i)
def ticks(strong, weak):
    for _ in range(5): pulse(strong, weak, 20); time.sleep(0.18)
def wave(a):
    for p in (20, 35, 50, 70, 100, 70, 50, 35, 20): pulse(*((p, 0) if a else (0, p)), 120)
PATTERNS = [("channel A, full", lambda: pulse(100, 0, 600)), ("channel B, full", lambda: pulse(0, 100, 600)),
            ("channel A, 40 %", lambda: pulse(40, 0, 600)), ("channel B, 40 %", lambda: pulse(0, 40, 600)),
            ("channel A, short clicks", lambda: ticks(100, 0)), ("channel B, short clicks", lambda: ticks(0, 100)),
            ("channel A, rising and falling", lambda: wave(True)), ("channel B, rising and falling", lambda: wave(False))]
print("Hold the device in both hands. Grade each pattern from 0 (bad) to 6 (great), or type w to feel it again.")
dev.write(e.EV_FF, e.FF_GAIN, 0xFFFF)
grades = []
for n, (name, play) in enumerate(PATTERNS, 1):
    while True:
        print(f"\n{n}/8  {name}", flush=True); time.sleep(0.5); play()
        print("Grade or w: ", end="", flush=True)
        a = ask.readline().strip()
        if a.lower() != "w": break
    grades.append((name, a))
print("\n" + "\n".join(f"{n:32s} {a}" for n, a in grades))
PY
