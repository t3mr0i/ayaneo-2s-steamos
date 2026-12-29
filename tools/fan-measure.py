#!/usr/bin/python3
"""Compares the firmware's fan control with the curve of this project on the AYANEO 2S.

  sudo python3 -I tools/fan-measure.py NAME [WATT] [SECONDS]     NAME: firmware, curve or steps

Measures 12 s idle, SECONDS (default 60) with all CPU threads busy, then 16 s cooling down. Sets the power limit to WATT
(default 15) for that time. Puts the power limit and the fan back at the end and stops the load above 92 degrees C.
"steps" sets fixed speeds instead and shows which fan percentage gives which rpm. Do not play while this runs.
"""
import glob
import os
import re
import subprocess
import sys
import time

POWER = ("org.ayaneo2s.Power", "/org/ayaneo2s/Power", "com.steampowered.SteamOSManager1.TdpLimit1", "TdpLimit")
HW = {}
for path in glob.glob("/sys/class/hwmon/*/name"):
    with open(path) as f:
        HW[f.read().strip()] = os.path.dirname(path)


def run(*cmd):
    return subprocess.run(cmd, capture_output=True, text=True, timeout=15)


def read(path):
    try:
        with open(path) as f:
            return int(f.read())
    except (OSError, ValueError):
        return -1


def write(name, value):
    with open(f"{HW['ayaneo_ec']}/{name}", "w") as f:
        f.write(str(value))


def measure(name, seconds, load=False):
    ec, cpu, gpu = HW["ayaneo_ec"], HW["k10temp"], HW["amdgpu"]
    jobs = [subprocess.Popen(["sh", "-c", "while :; do :; done"]) for _ in range(os.cpu_count())] if load else []
    try:
        start = time.time()
        while time.time() - start < seconds:
            tctl = read(cpu + "/temp1_input") / 1000
            print(f"{name:14s} {time.time() - start:4.0f} s  {read(ec + '/fan1_input'):5d} rpm  CPU {tctl:4.1f}  "
                  f"GPU {read(gpu + '/temp1_input') / 1000:4.1f} C  {read(gpu + '/power1_average') / 1e6:4.1f} W", flush=True)
            if tctl > 92:
                print("too hot, stopped")
                break
            time.sleep(4)
    finally:
        for j in jobs:
            j.kill()


def main():
    name, watt, seconds = (sys.argv[1:] + ["", "15", "60"][len(sys.argv) - 1:])[:3]
    if name not in ("firmware", "curve", "steps") or not watt.isdigit() or not seconds.isdigit():
        sys.exit(__doc__)
    if os.geteuid() != 0:
        sys.exit("Please run this with sudo.")
    ours = run("systemctl", "is-active", "ayaneo-fan").stdout.strip() == "active"
    if name == "curve" and not ours:
        sys.exit("The fan curve is not installed or does not run.")
    before = re.search(r"\d+$", run("busctl", "get-property", *POWER).stdout.strip())
    try:
        if name != "curve":
            run("systemctl", "stop", "ayaneo-fan")
        if name == "steps":
            for percent in (20, 25, 30, 40, 50, 60):
                write("pwm1_enable", 1)
                write("pwm1", round(percent * 2.55))
                measure(f"fixed {percent} %", 9)
            return
        run("busctl", "set-property", *POWER, "u", watt)
        measure(name + " idle", 12)
        measure(name + " load", int(seconds), True)
        measure(name + " after", 16)
    finally:
        write("pwm1_enable", 2)
        if ours:
            run("systemctl", "start", "ayaneo-fan")
        if before:
            run("busctl", "set-property", *POWER, "u", before[0])
        print("fan and power limit are back as before")


if __name__ == "__main__":
    main()
