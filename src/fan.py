#!/usr/bin/python3
"""Fan curve for the AYANEO 2S, through the kernel driver ayaneo_ec.

Follows the GPU temperature from point to point and moves slowly, so the fan does not howl up and down. The processor counts too,
less 13 degrees, because it is that much hotter than the GPU in an ordinary game. If this service ends,
hangs or cannot read a temperature, systemd gives the fan back to the firmware (--release). It never stops the fan.
A change in the file with the curve counts at once.
"""
import glob
import os
import socket
import sys
import time

ROOT = os.environ.get("AYA_TEST_ROOT", "")
FILE = ROOT + "/etc/ayaneo-fan/curve"
PRESETS = {  # GPU temperature in degrees C : fan in percent. Only the quiet one has been measured
    "quiet": "40:20 45:24 50:30 55:36 60:44 65:54 70:66 80:85 90:100",
    "balanced": "40:26 45:32 50:39 55:46 60:54 65:63 70:74 80:90 90:100",
    "cool": "35:35 40:42 45:49 50:56 55:63 60:70 65:78 70:87 80:100",
}
DEFAULT = PRESETS["quiet"]
LEAST = 20  # percent, about 1500 rpm
HOT_GPU, HOT_CPU = 90, 95  # full speed at once from here on
CPU_LESS = 13
NEEDED = (60, 30), (75, 55), (90, 85)  # any curve has to reach this speed by this temperature
UP, UP_WARM, DOWN = 1.7, 2.5, 1.25  # percent per second: speeding up, speeding up above 65 degrees C, slowing down


def curve(text):
    """[(temperature, percent), ...], or ValueError if this curve would not cool."""
    points = [tuple(int(v) for v in p.split(":")) for p in text.split()]
    if len(points) < 2 or any(len(p) != 2 for p in points):
        raise ValueError("needs at least two points like 50:30")
    if any(a[0] >= b[0] or a[1] > b[1] for a, b in zip(points, points[1:])):
        raise ValueError("temperatures have to rise, the fan must not slow down on the way")
    if points[0][1] < LEAST or points[-1][1] > 100 :
        raise ValueError(f"has to stay between {LEAST} and 100 %")
    for degrees, least in NEEDED:  # the fan keeps the speed of a point until the next one, it does not blend between them
        if not any(t <= degrees and p >= least for t, p in points):
            raise ValueError(f"needs a point with at least {least} % at {degrees} degrees C or below")
    return points


def changed():
    try:
        return os.stat(FILE).st_mtime_ns
    except OSError:
        return None


def load():
    try:
        with open(FILE) as f:
            return curve(" ".join(line.split("#")[0] for line in f))
    except OSError:
        pass
    except ValueError as e:
        print(f"{FILE}: {e}. Using the built-in curve.", flush=True)
    return curve(DEFAULT)


class Control:
    def __init__(self, points):
        self.points, self.at, self.speed, self.cpu = points, None, None, None

    def use(self, points):
        """Another curve. The fan goes to its new speed as slowly as always."""
        self.points, self.at = points, None

    def step(self, gpu, cpu, seconds):
        """The fan speed in percent for these temperatures, SECONDS after the last call."""
        last = len(self.points) - 1
        self.cpu = cpu if self.cpu is None else self.cpu + (cpu - self.cpu) * min(1, seconds / 5)  # it jumps by 20 degrees within a second
        gpu = max(gpu, self.cpu - CPU_LESS)
        if self.at is None:
            self.at = max([i for i, p in enumerate(self.points) if gpu >= p[0]], default=0)
            if self.speed is None:
                self.speed = float(self.points[self.at][1])
        # One point at a time, and back only below the point before: a temperature on the edge does not make the fan hunt
        elif self.at < last and gpu > self.points[self.at + 1][0]:
            self.at += 1
        elif self.at > 0 and gpu < self.points[self.at - 1][0]:
            self.at -= 1
        target = self.points[self.at][1]
        if gpu >= HOT_GPU or self.cpu >= HOT_CPU:
            self.speed = 100.0
        elif target > self.speed:
            self.speed = min(target, self.speed + seconds * (UP_WARM if gpu > 65 else UP))
        else:
            self.speed = max(target, self.speed - seconds * DOWN)
        return self.speed


def sensor(name):
    for path in glob.glob(ROOT + "/sys/class/hwmon/hwmon*/name"):
        if read(path) == name:
            return os.path.dirname(path)
    return None


def read(path):
    with open(path) as f:
        return f.read().strip()


def write(path, value):
    with open(path, "w") as f:
        f.write(str(value))


def alive():
    """Tells systemd that the loop still runs. Without this it kills the service after a few seconds."""
    if address := os.environ.get("NOTIFY_SOCKET"):
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as s:
            s.sendto(b"READY=1\nWATCHDOG=1", "\0" + address[1:] if address[0] == "@" else address)


def release():
    for _ in range(5):  # the embedded controller sometimes answers with an error once
        try:
            if not (fan := sensor("ayaneo_ec")):
                return
            write(fan + "/pwm1_enable", 2)
            if read(fan + "/pwm1_enable") == "2":
                return
        except OSError as e:
            print(e, flush=True)
        time.sleep(0.2)
    sys.exit("could not hand the fan back to the firmware")


def run():
    waited = False
    while not all(found := (sensor("ayaneo_ec"), sensor("amdgpu"), sensor("k10temp"))):
        if not waited:
            print("waiting for the drivers ayaneo_ec, amdgpu and k10temp", flush=True)
        waited = True
        alive()
        time.sleep(2)
    fan, gpu, cpu = found
    version, control, before = changed(), Control(load()), time.monotonic()
    print("curve: " + " ".join(f"{t}:{p}" for t, p in control.points), flush=True)
    while True:
        now = time.monotonic()
        if version != changed():
            version = changed()
            control.use(load())
            print("new curve: " + " ".join(f"{t}:{p}" for t, p in control.points), flush=True)
        speed = control.step(int(read(gpu + "/temp1_input")) / 1000, int(read(cpu + "/temp1_input")) / 1000, now - before)
        before, value = now, round(max(speed, LEAST) * 2.55)
        if read(fan + "/pwm1_enable") != "1":
            write(fan + "/pwm1_enable", 1)
        write(fan + "/pwm1", value)  # every time, so that a value the controller lost does not stay lost
        alive()
        time.sleep(1)


if __name__ == "__main__":
    if sys.argv[1:] == ["--release"]:
        release()
    elif sys.argv[1:2] == ["--check"]:  # --check CURVE: says whether a curve would be accepted
        curve(" ".join(sys.argv[2:]))
    else:
        run()
