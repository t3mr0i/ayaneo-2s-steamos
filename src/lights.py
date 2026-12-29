#!/usr/bin/python3 -I
"""Joystick lights show the battery while it charges: red when empty, yellow at half, green when full or at your charge limit.
Otherwise they have your own color, or none.

udev starts this with the driver and when a charger comes or goes. It keeps running only while one is connected. Two seconds after such a
change the firmware has painted the rings in a color of its own, so everything is sent again then.
If something else sets a color while the battery charges, this steps back until its own color is there again or the charger is gone.
Two settings in /etc/ayaneo-lights, both work at once:
  charging   how bright the charge is shown, 0 to 100. 0 leaves your own color on
  color      your own color: red, green, blue and brightness, each 0 to 255. If another program sets one, it is remembered here
"""
import os
import time

ROOT = os.environ.get("AYA_TEST_ROOT", "")
LED = ROOT + "/sys/class/leds/ayaneo:rgb:joystick_rings/"
POWER = ROOT + "/sys/class/power_supply/"
CHARGING, COLOR = ROOT + "/etc/ayaneo-lights/charging", ROOT + "/etc/ayaneo-lights/color"
LAST = ROOT + "/run/ayaneo-lights/last"  # what this service has painted, so that it is not taken for a color of yours
BRIGHT, DARK = 30, ("0 0 0", "0")


def read(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return ""


def write(path, text):
    with open(path, "w") as f:
        f.write(text)


def numbers(path, count, most):
    """The numbers in a setting, or None if it is missing or wrong."""
    words = read(path).split()
    return [int(w) for w in words] if len(words) == count and all(w.isdigit() and int(w) <= most for w in words) else None


def color(level):
    """Green light looks brighter than red, so it gets half."""
    level = min(max(level, 0), 100) / 100
    return f"{round(255 * min(1, 2 - 2 * level))} {round(128 * min(1, 2 * level))} 0"


def own():
    red, green, blue, bright = numbers(COLOR, 4, 255) or (0, 0, 0, 0)
    return f"{red} {green} {blue}", str(bright)


def charge():
    """(color, brightness) for the battery now, or None if nothing is being charged."""
    bright, status, level = (numbers(CHARGING, 1, 100) or [BRIGHT])[0], read(POWER + "BAT0/status"), read(POWER + "BAT0/capacity")
    if not bright or read(POWER + "ACAD/online") != "1" or not level.isdigit():
        return None
    if status == "Full" or "[inhibit-charge]" in read(POWER + "BAT0/charge_behaviour") or status == "Not charging" and int(level) >= 95:
        level = 100
    elif status != "Charging":
        return None
    return color(int(level)), str(round(bright * 2.55))


def rings():
    return read(LED + "multi_intensity"), read(LED + "brightness")


def paint(what):
    write(LED + "multi_intensity", what[0])
    write(LED + "brightness", what[1])  # each of them makes the driver send everything
    write(LAST, "\n".join(what))


def run(wait=time.sleep):
    wait(2)
    found, painted = rings(), None
    if found != tuple(read(LAST).split("\n")) and found != DARK:  # dark is also what the driver starts with
        write(COLOR, " ".join(found) + "\n")
    while True:
        plugged = read(POWER + "ACAD/online") == "1"
        if painted in (None, rings()):
            now = charge() or own()
            if now != painted:
                paint(now)
                painted = now
        if not plugged:
            return
        wait(2)


if __name__ == "__main__":
    run()
