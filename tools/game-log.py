#!/usr/bin/env python3
"""Finds out why a game stutters. Writes temperature, clocks, watts and waiting times once a second, only while a game runs.

  python3 -I tools/game-log.py [HOURS]     record, 4 hours unless told otherwise. Stop with Ctrl+C
  python3 -I tools/game-log.py --report    show each minute, and the seconds that stand out

Reads only, needs no root. The file is ~/.local/state/ayaneo-2s/game-log.csv, a new recording replaces it.
"""
import csv, glob, os, struct, sys, time

FILE = os.path.expanduser("~/.local/state/ayaneo-2s/game-log.csv")
FIELDS = ["time", "game", "gpu_busy", "gpu_mhz", "mem_mhz", "cpu_mhz", "temp", "chip_w", "battery_w", "fan", "throttle",
          "cpu_wait", "mem_wait", "io_wait", "swap_mb", "free_mb", "load", "repaired"]
# what a second has to look like to be worth a line in the report, and what it means
SIGNS = [
    ("temp", lambda v, r: v >= 95, "chip at %d degrees, it slows itself down"),
    ("load", lambda v, r: v >= 20, "%d jobs waiting in the kernel, see docs/findings.md, Falling asleep slowly"),
    ("mem_wait", lambda v, r: v >= 10, "programs waited for memory %d %% of the second"),
    ("swap_mb", lambda v, r: v >= 50, "%d MB moved to or from swap"),
    ("io_wait", lambda v, r: v >= 30, "programs waited for the SSD %d %% of the second"),
    ("cpu_wait", lambda v, r: v >= 50, "programs waited for a free processor %d %% of the second"),
    ("gpu_mhz", lambda v, r: v < 1000 and r["gpu_busy"] >= 90, "graphics chip busy, but only at %d MHz"),
]


def text(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return ""


def number(path, unit=1):
    t = text(path)
    return round(int(t) / unit, 1) if t.lstrip("-").isdigit() else 0


def sensor(name):
    return next((os.path.dirname(p) for p in glob.glob("/sys/class/hwmon/hwmon*/name") if text(p) == name), "")


def game():
    """The Steam number of the running game, or ''."""
    for p in glob.glob("/proc/[0-9]*/cmdline"):
        c = text(p)
        if "SteamLaunch\0AppId=" in c:
            return c.split("AppId=")[1].split("\0")[0]
    return ""


def metrics(path):
    """Fastest core in MHz and the throttle bits out of the driver's gpu_metrics, version 2.x for processors with graphics."""
    try:
        with open(path, "rb") as f:
            b = f.read()
    except OSError:
        b = b""
    if len(b) < 112 or b[2] != 2:
        return 0, 0
    return max(struct.unpack_from("<8H", b, 88)), struct.unpack_from("<I", b, 108)[0]


def repaired():
    """Memory transfers with an error that the hardware corrected since the start, on all channels."""
    return sum(number(p) for p in glob.glob("/sys/devices/system/machinecheck/machinecheck0/umc_*/misc_umc/error_count"))


def level(path):
    """The clock that a pp_dpm file marks with a star."""
    return next((int("".join(c for c in l.split()[1] if c.isdigit())) for l in text(path).splitlines() if l.endswith("*")), 0)


def counters():
    """Microseconds that programs spent waiting, and pages swapped. Both only ever grow."""
    c = [int(text("/proc/pressure/" + k).split("total=")[1].split()[0]) if text("/proc/pressure/" + k) else 0 for k in ("cpu", "memory", "io")]
    v = dict(l.split() for l in text("/proc/vmstat").splitlines())
    return c + [int(v.get("pswpin", 0)) + int(v.get("pswpout", 0))]


def record(hours):
    gpu = os.path.dirname((glob.glob("/sys/class/drm/card*/device/gpu_metrics") or [""])[0])
    amd, core, fan = sensor("amdgpu"), sensor("k10temp"), sensor("ayaneo_ec")
    os.makedirs(os.path.dirname(FILE), exist_ok=True)
    end, app, look, old, t = time.time() + hours * 3600, "", 0, counters(), time.monotonic()
    with open(FILE, "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(FIELDS)
        while time.time() < end:
            if time.monotonic() >= look:  # looking through all programs is the expensive part
                app, errors, look = game(), repaired(), time.monotonic() + 15
            time.sleep(1 if app else 15)
            new, now = counters(), time.monotonic()
            d, s, old, t = [n - o for n, o in zip(new, old)], now - t, new, now
            if not app or s > 5:
                continue
            cpu, bits = metrics(gpu + "/gpu_metrics")
            wait = [round(min(100, x / s / 1e4)) for x in d[:3]]
            free = next((int(l.split()[1]) // 1024 for l in text("/proc/meminfo").splitlines() if l.startswith("MemAvailable")), 0)
            w.writerow([time.strftime("%F %T"), app, number(gpu + "/gpu_busy_percent"), number(amd + "/freq1_input", 1e6),
                        level(gpu + "/pp_dpm_mclk"), cpu,
                        number(core + "/temp1_input", 1e3), number(amd + "/power1_average", 1e6),
                        number("/sys/class/power_supply/BAT0/power_now", 1e6), number(fan + "/fan1_input"), "%x" % bits, *wait,
                        round(d[3] * 4096 / 1e6), free, text("/proc/loadavg").split()[0], errors])
            f.flush()


def report():
    with open(FILE, newline="") as f:
        rows = list(csv.DictReader(f))
    for r in rows:
        r.update((k, float(r[k])) for k in FIELDS[2:] if k != "throttle")
    if not rows:
        return print("No game ran while this was recording.")
    minutes = {}
    for r in rows:
        minutes.setdefault(r["time"][:16], []).append(r)
    print("minute            GPU %  MHz   hottest  chip W  battery W  fan   waited for CPU/memory/SSD %")
    for m, x in minutes.items():
        a = {k: sum(r[k] for r in x) / len(x) for k in FIELDS[2:] if k != "throttle"}
        print("%s  %4d  %5d  %6d  %6d  %8d  %5d   %d/%d/%d" % (m, a["gpu_busy"], a["gpu_mhz"], max(r["temp"] for r in x), a["chip_w"],
              a["battery_w"], a["fan"], a["cpu_wait"], a["mem_wait"], a["io_wait"]))
    print("\nSeconds that stand out:")
    for k, test, says in SIGNS:
        hit = [r for r in rows if test(r[k], r)]
        if hit:
            worst = (min if k == "gpu_mhz" else max)(hit, key=lambda r: r[k])
            print("  %d x " % len(hit) + says % worst[k] + ", worst at " + worst["time"][11:])
    if not any(test(r[k], r) for k, test, _ in SIGNS for r in rows):
        print("  none")
    n = sum(max(0, b["repaired"] - a["repaired"]) for a, b in zip(rows, rows[1:]))
    if n:
        print("\n%d memory transfers failed and were corrected, see docs/findings.md, Memory errors" % n)


if __name__ == "__main__":
    a = sys.argv[1:]
    if a == ["--report"]:
        report()
    elif not a or a[0].replace(".", "", 1).isdigit():
        try:
            record(float(a[0]) if a else 4)
        except KeyboardInterrupt:
            pass
    else:
        sys.exit(__doc__)
