#!/usr/bin/python3
"""Checks src/charge-limit.py and src/tdp-bridge.py without D-Bus, HHD or an AYANEO.   python3 tests/test_services.py"""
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

bridge = load("tdp-bridge")
bridge.STATE, hhd, asked = (tmp.name + "/missing.yml", tmp.name + "/state.yml"), [7], []


def state(entry, stamp):
    write(tmp.name + "/state.yml", f"version: 1\ntdp:\n  other:\n    tdp: 99\n  qam:\n    boost: default\n    tdp: {entry}\n    fan:\n      mode: x\nhhd:\n  qam:\n    tdp: 1\n")
    os.utime(tmp.name + "/state.yml", ns=(stamp, stamp))


state(7, 1)
ok("finds the watts in HHD's file", bridge.saved(), "7")


async def follow():
    async def current(_):
        asked.append(1)
        return hhd[0]

    async def pause(_, real=asyncio.sleep):
        await real(0.005)

    bridge.current, bridge.asyncio = current, types.SimpleNamespace(**{**vars(asyncio), "sleep": pause})
    tdp = bridge.TdpLimit1(4, 30, 7)
    task = asyncio.create_task(tdp.follow())
    await asyncio.sleep(0.05)
    ok("same value, no message", tdp.sent, [])
    state(7, 2)
    await asyncio.sleep(0.05)
    ok("file rewritten without a change: HHD is not asked again", len(asked), 1)
    hhd[0] = 12
    state(12, 3)
    await asyncio.sleep(0.05)
    ok("a change in HHD reaches SteamOS once", tdp.sent, [{"TdpLimit": 12}])
    async with tdp.lock:
        hhd[0] = 8
        state("default", 4)
        await asyncio.sleep(0.05)
        ok("keeps out while Steam sets a value", tdp.now, 12)
    await asyncio.sleep(0.05)
    ok("and catches up afterwards", tdp.now, 8)
    task.cancel()


asyncio.run(follow())


def signal(interface=bridge.GPU, **props):
    return types.SimpleNamespace(message_type=4, member="PropertiesChanged", body=[interface, {k: types.SimpleNamespace(value=v) for k, v in props.items()}, []])


async def gpu():
    clock, key = bridge.GpuClock(), "tdp.amd_energy.gpu_freq"
    ok("no wish, nothing for HHD", clock.setting(), None)
    clock.heard(signal("some.other.Interface", GpuPerformanceLevel="manual"))
    ok("ignores other settings", clock.want, {})
    clock.heard(signal(GpuPerformanceLevel="manual"))
    ok("waits for the clock", clock.setting(), None)
    clock.heard(signal(ManualGpuClock=1200))
    ok("fixed clock", clock.setting(), [f"{key}.mode=manual", f"{key}.manual.frequency=1200"])
    clock.heard(signal(GpuPerformanceLevel="auto"))
    ok("back to automatic", clock.setting(), [f"{key}.mode=auto"])


asyncio.run(gpu())
print(f"{failed} FAILED" if failed else "ALL OK")
sys.exit(failed > 0)
