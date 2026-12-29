#!/usr/bin/python3
"""Power limit (TDP) for the AYANEO 2S, set with Steam's own slider.

Steam -> steamos-manager (Valve, unchanged) -> this service -> firmware function ALIB, through the driver acpi_call

It sends the same bytes as Handheld Daemon 4.1.12 (adjustor/core/alib.py), for 4 to 30 W and nothing else. From outside only a
whole number of watts gets in. It runs as root because only root may write /proc/acpi/call.
"""
import asyncio
import glob
import os
import sys
import time

from dbus_next import BusType, DBusError
from dbus_next.aio import MessageBus
from dbus_next.constants import NameFlag, PropertyAccess, RequestNameReply
from dbus_next.service import ServiceInterface, dbus_property

NAME = "org.ayaneo2s.Power"
PATH = "/org/ayaneo2s/Power"
ROOT = os.environ.get("AYA_TEST_ROOT", "")
CALL = ROOT + "/proc/acpi/call"
KEEP = ROOT + "/run/ayaneo-tdp/watt"  # survives a restart of this service, not of the device
MIN, MAX = 4, 30
SETTLE = 4  # seconds after waking up or changing the power source before the limit is sent again


def limits(watt):
    """(lasting, 10 second, short peak) in watts. At 30 W, so without a limit in Steam, that is 30, 32 and 41 W, the values of Handheld Daemon.
    Below, the 10 second value is the limit itself, as on a Steam Deck. With 2 W more the chip took them for three minutes after every change."""
    return watt, watt if watt < MAX else watt + 2, watt * 41 // 30


def command(watt):
    if type(watt) is not int or not MIN <= watt <= MAX:
        raise ValueError(f"{watt!r} is not a whole number from {MIN} to {MAX}")
    lasting, slow, fast = limits(watt)
    data = b"".join(bytes([field]) + (value * 1000).to_bytes(4, "little") for field, value in ((0x06, fast), (0x07, slow), (0x2E, lasting), (0x05, lasting)))
    return f"\\_SB.ALIB 0x0c b{(len(data) + 2).to_bytes(2, 'little').hex()}{data.hex()}"


def send(watt):
    text = command(watt)
    with open(CALL, "w") as f:
        f.write(text)
    with open(CALL) as f:
        answer = f.read().strip("\0\n ")
    if answer.startswith("Error"):
        raise OSError(f"the firmware refused {watt} W: {answer}")


def load():
    try:
        with open(KEEP) as f:
            watt = int(f.read())
    except (OSError, ValueError):
        return MAX
    return watt if MIN <= watt <= MAX else MAX


def save(watt):
    with open(KEEP + ".new", "w") as f:
        f.write(f"{watt}\n")
    os.replace(KEEP + ".new", KEEP)


def asleep():
    """Seconds this device has slept since it was switched on."""
    return time.clock_gettime(time.CLOCK_BOOTTIME) - time.monotonic()


def plugged():
    for path in glob.glob(ROOT + "/sys/class/power_supply/AC*/online"):
        try:
            with open(path) as f:
                return f.read().strip()
        except OSError:
            pass


def prefer_efficiency():
    """The processor's own hint, the value Handheld Daemon used too. Boost and governor stay with SteamOS."""
    for path in glob.glob(ROOT + "/sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference"):
        try:
            with open(path, "w") as f:
                f.write("balance_power")
        except OSError as e:
            print(f"processor hint not set: {e}", flush=True)
            return


class TdpLimit1(ServiceInterface):
    def __init__(self):
        super().__init__("com.steampowered.SteamOSManager1.TdpLimit1")
        self.watt = load()

    @dbus_property()
    def TdpLimit(self) -> "u":
        return self.watt

    @TdpLimit.setter
    def TdpLimit(self, watt: "u"):
        try:
            send(watt)
        except (ValueError, OSError) as e:
            raise DBusError("org.freedesktop.DBus.Error.Failed", str(e))
        self.watt = watt
        print(f"{watt} W", flush=True)
        self.emit_properties_changed({"TdpLimit": watt})
        save(watt)

    @dbus_property(access=PropertyAccess.READ)
    def TdpLimitMin(self) -> "u":
        return MIN

    @dbus_property(access=PropertyAccess.READ)
    def TdpLimitMax(self) -> "u":
        return MAX

    async def watch(self):
        """The firmware may fall back to its own limit during sleep or when the charger comes and goes."""
        before, trouble = (asleep(), plugged()), ""
        while True:
            await asyncio.sleep(2)
            now = asleep(), plugged()
            if now[0] - before[0] > 0.5 or now[1] != before[1]:
                await asyncio.sleep(SETTLE)
                try:
                    send(self.watt)
                    print(f"{self.watt} W again after {'sleep' if now[0] - before[0] > 0.5 else 'a change of the power source'}", flush=True)
                    trouble = ""
                except OSError as e:  # "before" stays as it is, so the next round tries again
                    if str(e) != trouble:
                        print(e, flush=True)
                    trouble = str(e)
                    continue
            before = now


async def main():
    if not os.path.exists(CALL):
        print("waiting for the driver acpi_call", flush=True)
    while not os.path.exists(CALL):
        await asyncio.sleep(2)
    prefer_efficiency()
    service = TdpLimit1()
    send(service.watt)
    bus = await MessageBus(bus_type=BusType.SYSTEM).connect()
    bus.export(PATH, service)
    if await bus.request_name(NAME, NameFlag.DO_NOT_QUEUE) != RequestNameReply.PRIMARY_OWNER:
        sys.exit("bus name is already taken")
    print(f"ready, {service.watt} W of {MIN} to {MAX} W", flush=True)
    watch = asyncio.create_task(service.watch())
    await bus.wait_for_disconnect()
    watch.cancel()
    sys.exit("lost the connection to D-Bus")


if __name__ == "__main__":
    asyncio.run(main())
