#!/usr/bin/python3
"""Battery charge limit for the AYANEO 2S, set in Steam's own settings.

Steam -> steamos-manager (Valve, unchanged) -> this service -> kernel driver ayaneo_ec

The 2S can only charge or pause. It knows no percentage, so this service watches the battery and switches between the two.
It runs as root because only root may write charge_behaviour. Its unit file takes every other privilege away.
"""
import asyncio
import glob
import os
import sys

from dbus_next import BusType, DBusError
from dbus_next.aio import MessageBus
from dbus_next.constants import NameFlag, PropertyAccess, RequestNameReply
from dbus_next.service import ServiceInterface, dbus_property

NAME = "org.ayaneo2s.ChargeLimit"
PATH = "/org/ayaneo2s/ChargeLimit"
ROOT = os.environ.get("AYA_TEST_ROOT", "")
POWER = ROOT + "/sys/class/power_supply"
STORE = ROOT + "/etc/ayaneo-charge/limit"
RESUME = 3  # charge again this many percent below the limit, so the battery is not topped up all the time
OFF = -1


def read(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return ""


def battery():
    """Folder of the battery whose charging can be paused, or None while the driver cannot do that."""
    found = glob.glob(POWER + "/*/charge_behaviour")
    return os.path.dirname(found[0]) if found else None


def plugged():
    return any(read(d + "/type") == "Mains" and read(d + "/online") == "1" for d in glob.glob(POWER + "/*"))


def decide(level, online, paused, limit):
    """True to pause charging, False to charge."""
    if not online or not 0 < limit < 100:
        return False
    return level >= limit or (paused and level > limit - RESUME)


def switch(bat, pause):
    with open(bat + "/charge_behaviour", "w") as f:
        f.write("inhibit-charge" if pause else "auto")


def apply(limit):
    bat = battery()
    level = read(f"{bat}/capacity")
    if not level.isdigit():
        return
    paused = "[inhibit-charge]" in read(bat + "/charge_behaviour")
    want = decide(int(level), plugged(), paused, limit)
    if want != paused:
        switch(bat, want)
        print(f"battery at {level} %: {'charging paused' if want else 'charging allowed'}", flush=True)


def load():
    try:
        value = int(read(STORE))
    except ValueError:
        return OFF
    return value if 0 < value <= 100 else OFF


def save(limit):
    with open(STORE + ".new", "w") as f:
        f.write(f"{limit}\n")
    os.replace(STORE + ".new", STORE)


class BatteryChargeLimit1(ServiceInterface):
    def __init__(self):
        super().__init__("com.steampowered.SteamOSManager1.BatteryChargeLimit1")
        self.limit = load()

    @dbus_property()
    def MaxChargeLevel(self) -> "i":
        return self.limit

    @MaxChargeLevel.setter
    def MaxChargeLevel(self, level: "i"):
        if not -1 <= level <= 100:
            raise DBusError("org.freedesktop.DBus.Error.InvalidArgs", f"{level} % is outside 1 to 100 %")
        self.limit = level if level > 0 else OFF
        print(f"limit: {self.limit} %" if level > 0 else "limit: off", flush=True)
        self.emit_properties_changed({"MaxChargeLevel": self.limit})
        try:
            save(self.limit)
            apply(self.limit)
        except OSError as e:  # watch() tries again
            print(f"could not apply the limit: {e}", flush=True)

    @dbus_property(access=PropertyAccess.READ)
    def SuggestedMinimumLimit(self) -> "i":
        return 10  # the same as on a Steam Deck. Steam itself starts its slider at 50 % unless you ask for the full range

    async def watch(self):
        while True:
            if self.limit != OFF:  # without a limit the switch belongs to whoever else wants it
                try:
                    apply(self.limit)
                except OSError as e:
                    print(f"could not switch charging: {e}", flush=True)
            await asyncio.sleep(20)


async def main():
    if not battery():
        print("waiting for a driver that can pause charging", flush=True)
    while not battery():
        await asyncio.sleep(5)
    bus = await MessageBus(bus_type=BusType.SYSTEM).connect()
    service = BatteryChargeLimit1()
    bus.export(PATH, service)
    if await bus.request_name(NAME, NameFlag.DO_NOT_QUEUE) != RequestNameReply.PRIMARY_OWNER:
        sys.exit("bus name is already taken")
    print(f"ready, limit: {'off' if service.limit == OFF else f'{service.limit} %'}", flush=True)
    watch = asyncio.create_task(service.watch())
    await bus.wait_for_disconnect()
    watch.cancel()
    sys.exit("lost the connection to D-Bus")


if __name__ == "__main__":
    if sys.argv[1:] == ["--release"]:  # the service ended, for whatever reason: never leave a battery that does not charge
        if battery() and load() != OFF:
            switch(battery(), False)
    else:
        asyncio.run(main())
