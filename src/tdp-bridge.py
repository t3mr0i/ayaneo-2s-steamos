#!/usr/bin/python3
"""Passes Steam's TDP slider on to Handheld Daemon (HHD).

Steam -> steamos-manager (Valve, unchanged) -> this service -> hhd.steamos -> HHD

Idea and interface mapping: https://github.com/OuinOuin74/hhd-steamos-bridge (MIT). This is a rewrite of the TDP part only.
Runs as the normal user and never touches hardware itself.
"""
import asyncio
import os
import sys

from dbus_next import BusType, DBusError
from dbus_next.aio import MessageBus
from dbus_next.constants import NameFlag, PropertyAccess, RequestNameReply
from dbus_next.service import ServiceInterface, dbus_property

NAME = "com.steampowered.HhdBridge.Tdp"
PATH = "/com/steampowered/HhdBridge"
ERR = "org.freedesktop.DBus.Error.Failed"
LOCAL = os.path.expanduser("~/.local/share/hhd/venv/bin")
BIN = "/usr/bin" if os.path.exists("/usr/bin/hhdctl") else LOCAL


async def run(*cmd):
    try:
        p = await asyncio.create_subprocess_exec(
            *cmd, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL
        )
    except OSError:  # HHD is gone, for example after a SteamOS update
        return -1, ""
    try:
        out, _ = await asyncio.wait_for(p.communicate(), 8)
    except asyncio.TimeoutError:
        p.kill()
        return -1, ""
    return p.returncode, out.decode().strip()


async def limits():
    """(min, max, default), or None while HHD offers no power limit."""
    code, out = await run(f"{BIN}/hhd.steamos", "steamos-tdp", "get")
    try:
        lo, hi, default = (int(v) for v in out.split())
    except ValueError:
        return None
    return (lo, hi, default) if code == 0 and 0 < lo < hi else None


async def current(default):
    _, out = await run(f"{BIN}/hhdctl", "get", "tdp.qam.tdp", "--values")
    return int(out) if out.isdigit() else default


class TdpLimit1(ServiceInterface):
    def __init__(self, lo, hi, now):
        super().__init__("com.steampowered.SteamOSManager1.TdpLimit1")
        self.lo, self.hi, self.now = lo, hi, now
        self.lock = asyncio.Lock()
        self.check = None

    @dbus_property()
    def TdpLimit(self) -> "u":
        return self.now

    @TdpLimit.setter
    async def TdpLimit(self, watt: "u"):
        if not self.lo <= watt <= self.hi:
            raise DBusError(ERR, f"{watt} W is outside {self.lo} to {self.hi} W")
        async with self.lock:
            code, _ = await run(f"{BIN}/hhd.steamos", "steamos-tdp", str(watt))
        if code == 3:  # HHD's code for "try again later", safe to ignore
            return
        if code != 0:
            raise DBusError(ERR, f"HHD refused {watt} W (code {code})")
        print(f"TDP -> {watt} W", flush=True)
        self.now = watt
        self.emit_properties_changed({"TdpLimit": watt})
        if self.check:
            self.check.cancel()
        self.check = asyncio.create_task(self.settle(watt))

    async def settle(self, watt):
        """HHD 4.1.12 falls back to 8 W when a change also switches to its power saving profile.

        Its profile service reports the profile "power" back to itself, which sets the default for that profile.
        The second time the profile no longer changes, so the value stays.
        """
        for _ in range(3):
            await asyncio.sleep(0.8)
            if await current(watt) == watt:
                return
            print(f"HHD is not at {watt} W, setting it again", flush=True)
            async with self.lock:
                await run(f"{BIN}/hhd.steamos", "steamos-tdp", str(watt))

    @dbus_property(access=PropertyAccess.READ)
    def TdpLimitMin(self) -> "u":
        return self.lo

    @dbus_property(access=PropertyAccess.READ)
    def TdpLimitMax(self) -> "u":
        return self.hi


async def main():
    print("waiting for HHD", flush=True)
    while not (lim := await limits()):
        await asyncio.sleep(3)
    lo, hi, default = lim
    bus = await MessageBus(bus_type=BusType.SYSTEM).connect()
    bus.export(PATH, TdpLimit1(lo, hi, await current(default)))
    if await bus.request_name(NAME, NameFlag.DO_NOT_QUEUE) != RequestNameReply.PRIMARY_OWNER:
        sys.exit("bus name is already taken")
    print(f"ready: {lo} to {hi} W, default {default} W", flush=True)
    await bus.wait_for_disconnect()


if __name__ == "__main__":
    asyncio.run(main())
