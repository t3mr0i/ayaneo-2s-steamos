#!/usr/bin/python3
"""Shows which buttons, sticks and triggers reach Steam's virtual Deck controller. Reads only.

  python3 -I tools/button-log.py [SECONDS]      default 120, press every button once

Bit positions follow HHD 4.1.12 (virtual/sd/const.py), which uses the report format of the Steam Deck.
"""
import glob
import os
import select
import sys
import time

BITS = {
    (8, 0): "A", (8, 1): "X", (8, 2): "B", (8, 3): "Y", (8, 4): "L1", (8, 5): "R1", (8, 6): "R2", (8, 7): "L2",
    (9, 1): "Menu", (9, 2): "STEAM", (9, 3): "View", (9, 4): "D-pad down", (9, 5): "D-pad left",
    (9, 6): "D-pad right", (9, 7): "D-pad up", (10, 1): "L3", (11, 5): "R3",
    (13, 5): "extra right", (13, 6): "extra left", (14, 5): "QUICK ACCESS",
}
AXES = {44: "R2", 46: "L2", 48: "left x", 50: "left y", 52: "right x", 54: "right y"}


def valve_devices():
    for p in glob.glob("/sys/class/hidraw/hidraw*"):
        try:
            with open(p + "/device/uevent") as f:
                if ":000028DE:" in f.read().upper():
                    yield os.open("/dev/" + os.path.basename(p), os.O_RDONLY | os.O_NONBLOCK)
        except OSError as x:
            print("cannot read", p, x)


def show(data, state):
    if len(data) < 60 or data[2] != 9:
        return
    for (byte, bit), name in BITS.items():
        on = bool(data[byte] & (0x80 >> bit))
        if on != state.get(name, False):
            print(time.strftime("%H:%M:%S"), name, "down" if on else "up", flush=True)
        state[name] = on
    for o, name in AXES.items():
        x = int.from_bytes(data[o:o + 2], "little", signed=True)
        zone = "max" if x > 20000 else "min" if x < -20000 else "centre"
        if zone != state.get("axis " + name, "centre"):
            print(time.strftime("%H:%M:%S"), "axis", name, zone, flush=True)
        state["axis " + name] = zone
    if not state.get("motion") and any(data[24:36]):
        state["motion"] = True
        print("motion sensor delivers values", flush=True)


def main():
    fds = {fd: {} for fd in valve_devices()}
    if not fds:
        sys.exit("no Valve controller found, is the module controller installed?")
    end = time.time() + (int(sys.argv[1]) if len(sys.argv) > 1 else 120)
    while time.time() < end and fds:
        for fd in select.select(list(fds), [], [], 1)[0]:
            try:
                show(os.read(fd, 128), fds[fd])
            except OSError:
                print("controller gone")
                del fds[fd]


if __name__ == "__main__":
    main()
