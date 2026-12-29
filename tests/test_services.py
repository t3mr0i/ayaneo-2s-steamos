#!/usr/bin/python3
"""Checks the services in src/ without D-Bus or an AYANEO.   python3 tests/test_services.py"""
import asyncio
import importlib.util
import os
import sys
import tempfile
import types


class ServiceInterface:
    def __init__(self, name):
        self.sent = []

    def emit_properties_changed(self, change):
        self.sent.append(change)


def dbus_property(access=None):
    return property


names = {"dbus_next": {"BusType": None, "Message": None, "MessageType": types.SimpleNamespace(SIGNAL=4, METHOD_RETURN=2), "DBusError": type("DBusError", (Exception,), {"__init__": lambda s, *a: None})},
         "dbus_next.aio": {"MessageBus": None}, "dbus_next.service": {"ServiceInterface": ServiceInterface, "dbus_property": dbus_property},
         "dbus_next.constants": {"NameFlag": None, "PropertyAccess": types.SimpleNamespace(READ=1), "RequestNameReply": None}}
for name, members in names.items():
    sys.modules[name] = types.ModuleType(name)
    vars(sys.modules[name]).update(members)

tmp = tempfile.TemporaryDirectory()
os.environ["AYA_TEST_ROOT"] = tmp.name
BAT, AC, ETC = (tmp.name + p for p in ("/sys/class/power_supply/BAT0", "/sys/class/power_supply/ACAD", "/etc/ayaneo-charge"))
failed = 0


def load(file):
    spec = importlib.util.spec_from_file_location(file, f"{os.path.dirname(os.path.abspath(__file__))}/../src/{file}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


def switch():
    with open(BAT + "/charge_behaviour") as f:
        return f.read()


def ok(what, got, want):
    global failed
    print("ok   " if got == want else "FAIL ", what, "" if got == want else f"(got {got!r}, wanted {want!r})")
    failed += got != want


charge = load("charge-limit")
for level, online, paused, limit, want in [
    (79, True, False, 80, False), (80, True, False, 80, True), (95, True, False, 80, True),  # stops at the limit
    (79, True, True, 80, True), (78, True, True, 80, True), (77, True, True, 80, False),  # no topping up
    (95, False, True, 80, False),  # on battery the switch goes back
    (100, True, True, 100, False), (100, True, True, -1, False),  # no limit
]:
    ok(f"{level} %, plugged {online}, paused {paused}, limit {limit}", charge.decide(level, online, paused, limit), want)

ok("no driver", charge.battery(), None)
write(BAT + "/type", "Battery"), write(BAT + "/capacity", "85\n"), write(AC + "/type", "Mains\n"), write(AC + "/online", "1\n")
write(BAT + "/charge_behaviour", "[auto] inhibit-charge\n"), write(ETC + "/limit", "nonsense")
service = charge.BatteryChargeLimit1()
ok("unreadable setting means no limit", service.limit, -1)
service.MaxChargeLevel = 80
ok("pauses at once", switch(), "inhibit-charge")
ok("tells SteamOS", service.sent, [{"MaxChargeLevel": 80}])
ok("remembers the limit", charge.load(), 80)
write(BAT + "/charge_behaviour", "auto [inhibit-charge]\n")
service.MaxChargeLevel = -1
ok("switching the limit off charges again", switch(), "auto")
for value in (101, -2):
    try:
        service.MaxChargeLevel = value
        ok(f"refuses {value}", False, True)
    except charge.DBusError:
        ok(f"refuses {value}", service.limit, -1)

# --- power limit ---
tdp = load("tdp")
CALL = tmp.name + "/proc/acpi/call"
# What Handheld Daemon 4.1.12 sent on a 2S for the same watts, taken from its log. Below 30 W its second value was 2 W higher
for watt, data in ((30, "b16000628a0000007007d00002e307500000530750000"), (15, "b160006204e000007983a00002e983a000005983a0000"), (12, "b160006803e000007e02e00002ee02e000005e02e0000"),
                   (10, "b160006c832000007102700002e102700000510270000"), (8, "b1600061027000007401f00002e401f000005401f0000")):
    ok(f"{watt} W: the same bytes", tdp.command(watt), "\\_SB.ALIB 0x0c " + data)
ok("limits at 30 W", tdp.limits(30), (30, 32, 41))
for watt in range(4, 31):
    lasting, slow, fast = tdp.limits(watt)
    if not (lasting == watt and slow == (watt if watt < 30 else 32) and slow <= fast <= 41 and fast == int(watt * (41 / 30))):
        ok(f"limits at {watt} W", tdp.limits(watt), "lasting == slow <= fast <= 41")

write(CALL, "0x0"), write(tmp.name + "/run/ayaneo-tdp/x", "")


def sent():
    with open(CALL) as f:
        return f.read()


power = tdp.TdpLimit1()
ok("starts at 30 W", power.watt, 30)
power.TdpLimit = 12
ok("sends the limit", sent(), tdp.command(12))
ok("tells SteamOS", power.sent, [{"TdpLimit": 12}])
ok("keeps it for a restart of the service", tdp.load(), 12)
for value in (3, 31, 0, -1, 2**32 - 1, 12.0, True, "12", "12\n\\_SB.PCI0", None):
    write(CALL, "untouched")
    try:
        power.TdpLimit = value
        ok(f"refuses {value!r}", False, True)
    except tdp.DBusError:
        ok(f"refuses {value!r}", (sent(), power.watt), ("untouched", 12))
for text in ("99", "nonsense", ""):
    write(tdp.KEEP, text)
    ok(f"stored value {text!r} means 30 W", tdp.load(), 30)


class Refusing:
    """The firmware answers every call with an error."""
    def __init__(self, *_):
        pass

    def __enter__(self):
        return self

    def __exit__(self, *_):
        pass

    def write(self, _):
        pass

    def read(self):
        return "Error: AE_NOT_FOUND\0"


tdp.open = Refusing
try:
    power.TdpLimit = 20
    ok("reports an error of the firmware", False, True)
except tdp.DBusError:
    ok("reports an error of the firmware", power.watt, 12)
del tdp.open


async def wake():
    slept, cable, calls = [0.0], ["0"], []

    async def pause(_, real=asyncio.sleep):
        await real(0)

    async def rounds():  # enough for the watch to go round several times, however slow this computer is
        for _ in range(60):
            await asyncio.sleep(0)

    tdp.asyncio = types.SimpleNamespace(**{**vars(asyncio), "sleep": pause})
    tdp.asleep, tdp.plugged, tdp.send = (lambda: slept[0]), (lambda: cable[0]), calls.append
    task = asyncio.create_task(power.watch())
    await rounds()
    ok("nothing happened: sends nothing", calls, [])
    slept[0] = 3600.0
    await rounds()
    ok("after sleep: sends the limit once more", calls, [12])
    cable[0] = "1"
    await rounds()
    ok("charger plugged in: once more", calls, [12, 12])
    task.cancel()


asyncio.run(wake())

# --- fan ---
fan = load("fan")
standard = fan.curve(fan.DEFAULT)
ok("all presets cool enough, the cool one the most", all(fan.curve(fan.PRESETS["cool"])[i][1] > p[1] for i, p in enumerate(standard) if i < 8) and len(fan.curve(fan.PRESETS["balanced"])), 9)
for text, good in ((fan.DEFAULT, True), ("40:25 60:30 75:55 90:85", True), ("40:20 90:100", False), ("40:25 60:29 75:55 90:85", False), ("40:25 60:30 80:85", False), ("40:0 90:100", False), ("40:19 90:100", False), ("50:30", False), ("50:30 40:100", False), ("40:50 60:30 90:100", False),
                   ("40:20 95:100", False), ("40:20 90:84", False), ("40:20 90:101", False), ("nonsense", False), ("", False), ("40:20:3 90:100", False)):
    try:
        fan.curve(text)
        ok(f"curve {text!r}", True, good)
    except ValueError:
        ok(f"curve {text!r} refused", False, good)
write(tmp.name + "/etc/ayaneo-fan/curve", "# comment\n40:30 60:55\n90:100 # end\n")
ok("reads the file with comments", fan.load(), [(40, 30), (60, 55), (90, 100)])
write(tmp.name + "/etc/ayaneo-fan/curve", "40:0 90:0\n")
ok("a curve that stops the fan: uses its own", fan.load(), standard)


def after(seconds, gpu, cpu=45, start=(45, 45)):
    control = fan.Control(standard)
    control.step(*start, 0)
    speeds = [control.step(gpu, cpu, 1) for _ in range(seconds)]
    return speeds


ok("settles on the point below 62 degrees", after(60, 62)[-1], 44)
ok("80 degrees or more: 85 %", after(60, 81)[-1], 85)
ok("90 degrees: full speed at once", after(1, 90)[-1], 100.0)
ok("processor at 100 degrees for a while: full speed", after(20, 60, 100)[-1], 100.0)
ok("an ordinary game, processor 13 degrees hotter: as quiet as the GPU allows", after(60, 60, 73)[-1], after(60, 60, 45)[-1])
ok("processor at 90 degrees counts, even if the GPU is cool", after(60, 60, 90)[-1], 66)
hot = fan.Control(standard)
hot.step(68, 94, 0)
near = [hot.step(68, 94 + (n % 20 > 9) * 2, 1) for n in range(200)][100:]
ok("processor around 95 degrees: no howling up and down", max(near) - min(near) <= 15, True)
ok("one second of 100 degrees at the processor: not yet", after(1, 60, 100)[-1] < 40, True)
ok("never below 20 %", min(after(120, 20, 20, (85, 85))) >= 20, True)
ok("speeds up by at most 2.5 % a second", max(b - a for a, b in zip(after(60, 85), after(60, 85)[1:])) <= 2.5, True)
control = fan.Control(standard)
control.step(50, 50, 0)
hunting = {round(control.step(t, 50, 1)) for t in [51, 49, 51, 49, 51, 49] * 5}
ok("a temperature on the edge does not make it hunt", hunting, {30})

for number, name in enumerate(("ayaneo_ec", "amdgpu", "k10temp")):
    write(f"{tmp.name}/sys/class/hwmon/hwmon{number}/name", name + "\n")
    write(f"{tmp.name}/sys/class/hwmon/hwmon{number}/temp1_input", "50000\n")
FAN = tmp.name + "/sys/class/hwmon/hwmon0"
write(FAN + "/pwm1_enable", "2\n"), write(FAN + "/pwm1", "0\n")


class Done(Exception):
    pass


def seconds(count, during=lambda n: None):
    left = [count]

    def tick(_):
        left[0] -= 1
        during(count - left[0])
        if left[0] <= 0:
            raise Done
    fan.time = types.SimpleNamespace(sleep=tick, monotonic=lambda: float(count - left[0]))
    try:
        fan.run()
    except Done:
        pass


seconds(3)
ok("takes the fan over", (fan.read(FAN + "/pwm1_enable"), fan.read(FAN + "/pwm1")), ("1", str(round(30 * 2.55))))
seconds(4, lambda n: write(FAN + "/pwm1_enable", "2") if n == 1 else None)
ok("takes it back if something else let go of it", fan.read(FAN + "/pwm1_enable"), "1")
write(FAN + "/pwm1", "7")
seconds(2)
ok("writes the speed again if the controller lost it", fan.read(FAN + "/pwm1"), str(round(30 * 2.55)))
real, tries = fan.write, []


def flaky(path, value):
    tries.append(path)
    if len(tries) < 3:
        raise OSError("the controller does not answer")
    real(path, value)


fan.write, fan.time = flaky, types.SimpleNamespace(sleep=lambda _: None)
fan.release()
fan.write = real
ok("--release tries again if the controller does not answer", (len(tries), fan.read(FAN + "/pwm1_enable")), (3, "2"))
write(tmp.name + "/etc/ayaneo-fan/curve", fan.PRESETS["cool"])
sure = fan.Control(standard)
sure.step(52, 40, 1), sure.use(fan.curve("40:40 60:60 90:100"))
ok("another curve: no jump, then its own speed", (round(sure.step(52, 40, 1), 1), [sure.step(52, 40, 1) for _ in range(60)][-1]), (31.7, 40))
write(FAN + "/pwm1_enable", "1")
fan.release()
ok("--release gives it to the firmware", fan.read(FAN + "/pwm1_enable"), "2")
os.remove(tmp.name + "/sys/class/hwmon/hwmon1/temp1_input")
try:
    seconds(3)
    ok("unreadable temperature ends the service, so systemd releases the fan", False, True)
except OSError:
    ok("unreadable temperature ends the service, so systemd releases the fan", True, True)

# --- joystick lights ---
LED, SET, RUN = (tmp.name + p for p in ("/sys/class/leds/ayaneo:rgb:joystick_rings", "/etc/ayaneo-lights", "/run/ayaneo-lights"))
OWN, DARK = ("0 0 255", "120"), ("0 0 0", "0")
lights = load("lights")


def lamp(shade, brightness):
    write(LED + "/multi_intensity", shade), write(LED + "/brightness", brightness)


def battery(level, status="Charging", behaviour="[auto] inhibit-charge"):
    write(BAT + "/capacity", f"{level}\n"), write(BAT + "/status", status), write(BAT + "/charge_behaviour", behaviour), write(AC + "/online", "1\n")


def plugged(*steps):
    """Plugs a charger in and does one step in each pause of the service, then pulls it out. Gives what the rings show before each step and
    after the last, with the second start of the service that udev causes."""
    seen, steps = [], [lambda: None, *steps, lambda: write(AC + "/online", "0\n")]

    def wait(_):
        seen.append(lights.rings())
        steps.pop(0)()
    lights.run(wait)
    lights.run(lambda _: None)
    write(AC + "/online", "1\n")
    return seen[1:] + [lights.rings()]


battery(35), write(SET + "/charging", "40\n"), write(SET + "/color", "0 0 255 120\n"), write(RUN + "/x", ""), lamp(*DARK)
ok("35 % is orange, then your own color again", plugged(), [("255 90 0", "102"), OWN])
ok("red, yellow and green", [lights.color(n) for n in (0, 50, 100, 104)], ["255 0 0", "255 128 0", "0 128 0", "0 128 0"])
ok("follows the battery", [s[0] for s in plugged(lambda: battery(80), lambda: battery(100, "Full"))][:3], ["255 90 0", "102 128 0", "0 128 0"])
battery(80, "Not charging", "auto [inhibit-charge]")
ok("green at your charge limit", plugged()[0][0], "0 128 0")
battery(80, "Discharging")
ok("the charger is too weak: your own color", plugged()[0], OWN)
battery(80)
ok("another brightness counts at once", [s[1] for s in plugged(lambda: write(SET + "/charging", "10  \n"), lambda: write(SET + "/charging", "0"))], ["102", "26", "120", "120"])
write(SET + "/charging", "40")
ok("steps back while the window tries colors", plugged(lambda: lamp("9 9 9", "200"), lambda: battery(81), lambda: lamp("102 128 0", "102"))[1:4], [("9 9 9", "200"), ("9 9 9", "200"), ("97 128 0", "102")])
ok("  and your color is still the old one", lights.own(), OWN)
ok("a color from another program stays and is remembered", (plugged(lambda: lamp("9 9 9", "200"))[-1], lights.read(SET + "/color")), (("9 9 9", "200"), "9 9 9 200"))
write(AC + "/online", "0"), write(SET + "/color", "0 0 255 120"), lamp(*DARK), os.remove(RUN + "/last")
lights.run(lambda _: None)
ok("after a restart: your color comes back", lights.rings(), OWN)
write(SET + "/color", "0 0 256 120")
ok("a typing error in a setting: dark, and the usual brightness", (lights.own(), write(SET + "/charging", "bright"), battery(0), lights.charge()), (DARK, None, None, ("255 0 0", "76")))

print(f"{failed} FAILED" if failed else "ALL OK")
sys.exit(failed > 0)
