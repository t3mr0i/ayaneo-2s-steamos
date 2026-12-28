#!/usr/bin/python3
"""Compares fan curves on the AYANEO 2S. No sudo needed.

  python3 -I tools/fan-measure.py NAME [WATT] [SECONDS]     NAME: firmware, quiet, hhd or steps

Measures 12 s idle, SECONDS (default 60) with all CPU threads busy, then 16 s cooling down. Sets the power limit to WATT
(default 15) for that time. Puts the power limit and the fan mode back at the end and stops the load above 92 degrees C.
"steps" sets fixed speeds instead and shows which fan percentage gives which rpm. Do not play while this runs.
"""
import glob
import os
import subprocess
import sys
import time

FAN = "tdp.qam.fan"
CURVES = {
    "quiet": {40: 20, 45: 24, 50: 30, 55: 36, 60: 44, 65: 54, 70: 66, 80: 85, 90: 100},
    "hhd": {40: 30, 45: 30, 50: 40, 55: 45, 60: 55, 65: 60, 70: 70, 80: 85, 90: 100},
}
HW = {open(p).read().strip(): os.path.dirname(p) for p in glob.glob("/sys/class/hwmon/*/name")}


def read(path):
    try:
        with open(path) as f:
            return int(f.read())
    except (OSError, ValueError):
        return -1


def hhd(*args):
    return subprocess.run(["hhdctl", *args], capture_output=True, text=True, timeout=15).stdout.strip()


def value(key):
    return hhd("get", key).split("=")[-1]


def set_curve(curve):
    hhd("set", *[f"{FAN}.manual_edge.st{t}={v}" for t, v in curve.items()], f"{FAN}.mode=manual_edge")


def measure(name, seconds, load=False):
    ec, cpu, gpu = HW["ayaneo_ec"], HW["k10temp"], HW["amdgpu"]
    jobs = [subprocess.Popen(["sh", "-c", "while :; do :; done"]) for _ in range(os.cpu_count())] if load else []
    try:
        start = time.time()
        while time.time() - start < seconds:
            tctl = read(cpu + "/temp1_input") / 1000
            print(f"{name:16s} {time.time() - start:4.0f} s  {read(ec + '/fan1_input'):5d} rpm  CPU {tctl:4.1f}  "
                  f"GPU {read(gpu + '/temp1_input') / 1000:4.1f} C  {read(gpu + '/power1_input') / 1e6:4.1f} W", flush=True)
            if tctl > 92:
                print("too hot, stopped")
                break
            time.sleep(4)
    finally:
        for j in jobs:
            j.kill()


def main():
    name = sys.argv[1] if len(sys.argv) > 1 else ""
    if name not in (*CURVES, "firmware", "steps"):
        sys.exit(__doc__)
    watt = int(sys.argv[2]) if len(sys.argv) > 2 else 15
    seconds = int(sys.argv[3]) if len(sys.argv) > 3 else 60
    keys = ["tdp.qam.tdp", f"{FAN}.mode"] + [f"{FAN}.manual_edge.st{t}" for t in CURVES["quiet"]]
    before = {k: value(k) for k in keys}
    try:
        if name == "steps":
            for v in (20, 25, 30, 40, 50, 60):
                set_curve({t: v for t in CURVES["quiet"]})
                measure(f"fixed {v} %", 9)
            return
        hhd("set", f"{FAN}.mode=disabled") if name == "firmware" else set_curve(CURVES[name])
        hhd("set", f"tdp.qam.tdp={watt}")
        measure(name + " idle", 12)
        measure(name + " load", seconds, True)
        measure(name + " after", 16)
    finally:
        # Twice, because HHD 4.1.12 can fall back to 8 W on the first try
        for _ in range(2):
            hhd("set", *[f"{k}={v}" for k, v in before.items() if v])
            time.sleep(2)
        print("restored:", value("tdp.qam.tdp"), "W, fan mode", value(f"{FAN}.mode"))


if __name__ == "__main__":
    main()
