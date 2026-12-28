#!/usr/bin/python3
"""Passes Steam's TDP slider and fixed GPU clock on to Handheld Daemon (HHD).

Steam -> steamos-manager (Valve, unchanged) -> this service -> hhd.steamos -> HHD

Idea and interface mapping: https://github.com/OuinOuin74/hhd-steamos-bridge (MIT). This is a rewrite of the TDP part only.
Runs as the normal user and never touches hardware itself.
"""
import asyncio
import os
import re
import sys

from dbus_next import BusType, DBusError, Message, MessageType
from dbus_next.aio import MessageBus
from dbus_next.constants import NameFlag, PropertyAccess, RequestNameReply
from dbus_next.service import ServiceInterface, dbus_property

NAME = "com.steampowered.HhdBridge.Tdp"
PATH = "/com/steampowered/HhdBridge"
MANAGER = "com.steampowered.SteamOSManager1"
MANAGER_PATH = "/com/steampowered/SteamOSManager1"
GPU = "com.steampowered.SteamOSManager1.GpuPerformanceLevel1"
ERR = "org.freedesktop.DBus.Error.Failed"
LOCAL = os.path.expanduser("~/.local/share/hhd/venv/bin")
BIN = "/usr/bin" if os.path.exists("/usr/bin/hhdctl") else LOCAL
STATE = "/etc/hhd/state.yml", os.path.expanduser("~/.config/hhd/state.yml")  # HHD saves every change here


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


def saved():
    """The watt entry in HHD's settings file, a number or "default". HHD rewrites that file every few seconds, mostly unchanged,
    and asking HHD itself starts a program. So HHD is only asked when this entry changes.
    """
    for file in STATE:
        try:
            with open(file) as f:
                if m := re.search(r"^tdp:\n(?:  .*\n)*?  qam:\n(?:    .*\n)*?    tdp: *(.*)$", f.read(), re.M):
                    return m[1]
        except OSError:
            pass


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

    def busy(self):
        return self.lock.locked() or bool(self.check and not self.check.done())

    async def follow(self):
        """The limit can also be changed in HHD's own menu. Report that value to SteamOS as well."""
        seen = None
        while True:
            await asyncio.sleep(2)
            if self.busy():
                continue
            entry = saved() or [os.stat(f).st_mtime_ns for f in STATE if os.path.exists(f)]
            if entry == seen:
                continue
            watt = await current(self.now)
            if self.busy():
                continue
            seen = entry
            if watt != self.now:
                print(f"HHD was set to {watt} W", flush=True)
                self.now = watt
                self.emit_properties_changed({"TdpLimit": watt})

    @dbus_property(access=PropertyAccess.READ)
    def TdpLimitMin(self) -> "u":
        return self.lo

    @dbus_property(access=PropertyAccess.READ)
    def TdpLimitMax(self) -> "u":
        return self.hi


class GpuClock:
    """Steam sets a fixed GPU clock without HHD. HHD then resets it whenever the watts switch its power profile, and after
    sleep. So HHD gets the same setting and puts it back by itself.
    """

    def __init__(self):
        self.want, self.news = {}, asyncio.Event()

    def heard(self, msg):
        if msg.message_type == MessageType.SIGNAL and msg.member == "PropertiesChanged" and msg.body[0] == GPU:
            self.learn(msg.body[1])

    def learn(self, props):
        self.want.update({k: v.value for k, v in props.items()})
        self.news.set()

    def setting(self):
        """What HHD has to know, or None while Steam's wish is incomplete."""
        key, level, clock = "tdp.amd_energy.gpu_freq", self.want.get("GpuPerformanceLevel"), self.want.get("ManualGpuClock")
        if level == "manual":
            return [f"{key}.mode=manual", f"{key}.manual.frequency={clock}"] if clock else None
        return [f"{key}.mode=auto"] if level else None

    async def run(self):
        bus = await MessageBus(bus_type=BusType.SESSION).connect()
        bus.add_message_handler(self.heard)
        rule = f"type='signal',interface='org.freedesktop.DBus.Properties',path='{MANAGER_PATH}',arg0='{GPU}'"
        dbus = "org.freedesktop.DBus"
        await bus.call(Message(destination=dbus, path="/org/freedesktop/DBus", interface=dbus, member="AddMatch", signature="s", body=[rule]))
        now = await bus.call(Message(destination=MANAGER, path=MANAGER_PATH, interface=dbus + ".Properties", member="GetAll", signature="s", body=[GPU]))
        if now.message_type == MessageType.METHOD_RETURN and now.body[0]["GpuPerformanceLevel"].value == "manual":
            self.learn(now.body[0])
        while True:
            await self.news.wait()
            await asyncio.sleep(0.4)  # Steam sends mode and clock one after the other
            self.news.clear()
            if setting := self.setting():
                code, _ = await run(f"{BIN}/hhdctl", "set", *setting)
                print(f"GPU clock -> {setting[-1].split('=')[1]}{'' if code == 0 else ', HHD refused'}", flush=True)


async def main():
    print("waiting for HHD", flush=True)
    while not (lim := await limits()):
        await asyncio.sleep(3)
    lo, hi, default = lim
    bus = await MessageBus(bus_type=BusType.SYSTEM).connect()
    service = TdpLimit1(lo, hi, await current(default))
    bus.export(PATH, service)
    if await bus.request_name(NAME, NameFlag.DO_NOT_QUEUE) != RequestNameReply.PRIMARY_OWNER:
        sys.exit("bus name is already taken")
    print(f"ready: {lo} to {hi} W, default {default} W", flush=True)
    tasks = [asyncio.create_task(service.follow()), asyncio.create_task(GpuClock().run())]
    await bus.wait_for_disconnect()
    for t in tasks:
        t.cancel()


if __name__ == "__main__":
    asyncio.run(main())
