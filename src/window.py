#!/usr/bin/python3
"""The window behind "AYANEO 2S". Runs install.sh and ayaneo-doctor and tells window.qml what to show.

window.qml is drawn by qml6, which is part of SteamOS. The two talk through a folder in memory that only you can open:
  in          a named pipe. The window writes into it what you tapped, and your password. A pipe keeps nothing, so it is never in a file
  state.json  what the window shows, written here and read there
  7.tick      gets the next number then. The window watches the folder for that, so it does not have to look again and again
From here the password goes to sudo through a second pipe, not through a command line, where other programs could see it. It stays in
memory for five minutes after the last use, like sudo itself does it, so that "Try again" does not ask for it again.
The settings need no password: their files belong to you, and the services behind them notice a change at once."""
import collections
import colorsys
import fcntl
import glob
import json
import os
import re
import resource
import select
import signal
import subprocess
import sys
import tempfile
import threading
import time

HERE = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
ROOT = os.environ.get("AYA_TEST_ROOT", "")
PARTS = {  # in the order of install.sh
    "controller": ("Buttons", "Like on a Steam Deck"),
    "tdp": ("Watts", "Slider from 4 to 30 W"),
    "vibration": ("Vibration", "Clicks instead of buzzing"),
    "fan": ("Fan", "Quiet while you play"),
    "charge": ("Charge limit", "You set the limit"),
    "leds": ("Lights", "Show the battery charging"),
    "standby": ("Sleep", "Falls asleep at once"),
    "sensor": ("Motion control", "Tilt to aim"),
    "display": ("Smooth picture", "48 to 60 Hz"),
    "headphones": ("Headphones", "Normal volume"),
}
DIALS = {  # what you can turn: name, file, part, option of install.sh, a line about it
    "vibration": ("Vibration", "/etc/ayaneo-haptics/level", "vibration", "--vibration-strength", "Clicks in menus, rumble in games. You feel every step."),
    "fan": ("Fan", "/etc/ayaneo-fan/curve", "fan", "--fan", ""),
    "color": ("Ring color", "/etc/ayaneo-lights/color", "leds", "", "The rings around both sticks change as you choose."),
    "lights": ("Charge lights", "/etc/ayaneo-lights/charging", "leds", "--charge-lights", "The rings show the battery while it charges. You set the brightness."),
}
STRENGTHS = {0: "Off", 3: "Very light", 5: "Light", 7: "Normal", 9: "Firm", 12: "Strong", 18: "Very strong", 30: "Heavy", 50: "Extreme", 100: "Maximum"}
BRIGHTS = {0: "Off", 10: "Dim", 30: "Normal", 60: "Bright", 100: "Full"}
CURVES = {"quiet": ("Quiet", "Quiet while you play."), "balanced": ("Balanced", "More air, less heat."), "cool": ("Cool", "The coolest and the loudest.")}
HUES = "Red", "Orange", "Yellow", "Lime", "Green", "Mint", "Cyan", "Sky", "Blue", "Violet", "Magenta", "Pink"  # every 30 degrees
SHINE = 80  # of 255, for a color that is new
RINGS, POWER = "/sys/class/leds/ayaneo:rgb:joystick_rings/", "/sys/class/power_supply/"
RUMBLE = ("busctl", "call", "org.shadowblip.InputPlumber", "/org/shadowblip/InputPlumber/CompositeDevice0", "org.shadowblip.Output.ForceFeedback", "Rumble", "d")
KEEP = 300  # seconds
# Runs as root. Keeps an ear on the pipe the password came through: one more line, or its end because the window is gone, stops
# install.sh the way Ctrl+C would. It then cleans up after itself. A user may not send signals to a program of root.
AS_ROOT = """set -m; exec 3<&0 4>&2 2>/dev/null
bash "$@" </dev/null 2>&4 3<&- 4>&- & work=$!
{ read -r _ <&3; kill -INT -- "-$work"; } & ear=$!
wait "$work"; rc=$?
kill -- "-$ear"; exit $rc"""

DROPS = "The controller drops out for a moment. Touch keeps working."
WAY_BACK = "If the device does not start: hold the power button until it is off, then switch it on again. It then starts without this package."
HHD = "This switches Handheld Daemon off. Remove the package and it is back."
BIOS_HELP = "How to get 2.15: github.com/t3mr0i/ayaneo-2s-steamos"
BIOS_SHORT = "BIOS 2.16 drains the battery during sleep. " + BIOS_HELP
OLD_BIOS = "BIOS 2.16 drains the battery during sleep. " + BIOS_HELP
AGAIN, LATER, CLOSE, OFF = ["Try again", "again"], ["Later", "close"], ["Close", "close"], ["Switch off now", "off"]
FIND, REMOVE = ["Find a problem", "doctor"], ["Remove all", "remove"]


def read(path):
    try:
        with open(ROOT + path, errors="replace") as f:
            return f.read().strip()
    except OSError:
        return ""


def quiet(*command, text=None, seconds=60):
    """Runs a command and returns its exit code and what it said. text goes in through a pipe."""
    try:
        p = subprocess.run(command, input=text, stdin=subprocess.DEVNULL if text is None else None, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           cwd=HERE, timeout=seconds, start_new_session=True)
        return p.returncode, p.stdout.decode(errors="replace")
    except (OSError, subprocess.TimeoutExpired):
        return 127, ""


def count(n, one="part"):
    return f"{n} {one}{'' if n == 1 else 's'}"


def names(ids):
    words = [PARTS[i][0] for i in ids]
    return " and ".join(filter(None, [", ".join(words[:-1]), words[-1]])) if words else ""


def capital(text):
    return text[:1].upper() + text[1:]


def sentence(text):
    text = capital(text.strip())
    return text + ("" if not text or text.endswith((".", "!", "?")) else ".")


def game_runs():
    return quiet("pgrep", "-f", "reaper SteamLaunch")[0] == 0


def locked():
    """Is install.sh at work already? After a SteamOS update it runs on its own."""
    try:
        with open(ROOT + "/run/ayaneo-2s.lock") as f:
            fcntl.flock(f, fcntl.LOCK_SH | fcntl.LOCK_NB)
    except BlockingIOError:
        return True
    except OSError:
        pass
    return False


def hhd():
    return any(map(os.path.exists, (ROOT + "/usr/bin/hhdctl", os.path.expanduser("~/.local/share/hhd/venv/bin/hhdctl"))))


def number(text, other):
    return int(text) if text.isdigit() and int(text) <= 100 else other


def whole(path):
    text = read(path)
    return int(text) if text.isdigit() else None


# --- the settings -------------------------------------------------------------------------------------------------------
def presets():
    return dict(re.findall(r'^    "([a-z]+)": "([\d: ]+)"', quiet("cat", HERE + "/src/fan.py")[1], re.M))


def led(hue):
    """This hue for the rings. Their green looks brighter than their red, so it gets half, but not among the blues."""
    red, green, blue = colorsys.hsv_to_rgb(hue / 360, 1, 1)
    return f"{round(255 * red)} {round(255 * green * min(1, max(0.5, (hue - 60) / 120)))} {round(255 * blue)}"


def seen(color):
    """[hue, saturation] on the screen for a color of the rings"""
    red, green, blue = map(int, color.split())
    return [round(v, 3) for v in colorsys.rgb_to_hsv(red, green if blue else min(255, green * 2), blue)[:2]]


def setting(name):
    """The value in use, as the key of a step."""
    text = read(DIALS[name][1])
    words = " ".join(line.split("#")[0] for line in text.splitlines()).split()
    if name == "fan":
        return next((key for key, curve in PRESETS.items() if curve.split() == words), " ".join(words) or "quiet")
    if name == "color":
        ok = len(words) == 4 and all(w.isdigit() and int(w) < 256 for w in words)
        return None if not ok else "off" if words[3] == "0" or not any(map(int, words[:3])) else " ".join(words[:3])
    word = words[1] if name == "vibration" and len(words) == 5 else words[0] if name == "lights" and len(words) == 1 else ""
    return str(number(word, 7 if name == "vibration" else 30))


def step(key, name, hint="", number=None, hue=None, curve=None):
    return {"key": str(key), "name": name, "hint": hint, "number": number, "hue": hue, "curve": curve}


def points(curve):
    """[[temperature, percent], ...] for the fan, or nothing if it is no curve"""
    return [[int(n) for n in point.split(":")] for point in curve.split()] if re.fullmatch(r"\d+:\d+( \d+:\d+)*", curve) else []


def steps(name, own):
    """Everything this setting can be, with your own value if it is another one."""
    if name == "fan":
        return [step(key, *CURVES[key], curve=points(PRESETS[key])) for key in CURVES if key in PRESETS] + [step(own, "Your own", "The curve you have written yourself.", curve=points(own or ""))] * (own is not None)
    if name == "color":
        wheel = [(i * 30 / 360, step(led(i * 30), word, hue=[i / 12, 1])) for i, word in enumerate(HUES)]
        if own:
            wheel.append((seen(own)[0], step(own, "Your own", hue=seen(own))))
        return [step("off", "Off"), step("255 255 255", "White", hue=[0, 0])] + [s for _, s in sorted(wheel, key=lambda w: w[0])]
    known = STRENGTHS if name == "vibration" else BRIGHTS
    return [step(n, known.get(n, "Your own"), number=n) for n in sorted({*known, int(own or 0)})]


def content(name, key):
    """The text for the file of a setting."""
    if name == "vibration":  # as in modules/vibration.sh
        n = int(key)
        return f"{n * 5 // 8} {n} {min(100, 20 + 2 * n)} 0 100" if n else "0 0 1 0 0"
    if name == "color":
        bright = read(DIALS[name][1]).split()[3:]
        return "0 0 0 0" if key == "off" else f"{key} {bright[0] if bright and bright[0] != '0' else SHINE}"
    if name == "fan":
        return "\n".join([line for line in read(DIALS[name][1]).splitlines() if line.startswith("#")] + [PRESETS.get(key, key)])
    return key


def overwrite(path, text):
    """In place and in one go, with blanks up to the old length: a service that reads just now must not find half of it."""
    file = os.open(ROOT + path, os.O_WRONLY)
    try:
        os.write(file, text.encode().ljust(os.fstat(file).st_size - 1) + b"\n")
    finally:
        os.close(file)


def paint(color, bright):
    for name, text in (("multi_intensity", color), ("brightness", bright)):  # each of them makes the driver send everything
        try:
            with open(ROOT + RINGS + name, "w") as f:
                f.write(text)
        except OSError:
            pass  # then the light service does it


def motionless():
    """Somebody who has switched off the animations of the desktop does not want any here."""
    return quiet("kreadconfig6", "--file", "kdeglobals", "--group", "KDE", "--key", "AnimationDurationFactor", seconds=5)[1].strip() == "0"


PRESETS = presets()


class Window:
    def __init__(self, folder):
        self.folder, self.lock = folder, threading.RLock()
        self.pipe = os.open(folder + "/in", os.O_RDWR | os.O_NONBLOCK)  # also for writing, so it never reports an end
        self.kind, self.parts, self.reasons, self.message = "looking", {i: ["none", ""] for i in PARTS}, [], ""
        self.job = self.process = self.asked = self.report = self.secret = None
        self.finished, self.starting, self.mine = set(), False, read("/home/.ayaneo-2s/modules").split()
        self.at, self.live, self.power = "", None, collections.deque(maxlen=15)
        self.own, self.painted, self.turned, self.playing = {}, False, None, threading.Lock()
        self.secret_until, self.line, self.now, self.stopped, self.greeted, self.still, self.written, self.tick = 0, "", "", False, False, motionless(), "", 0
        open(folder + "/0.tick", "w").close()

    # --- what the window shows ---------------------------------------------------------------------------------------
    def page(self):
        """Title, text, small print, large button, small buttons for the state we are in."""
        what = self.job[0] if self.job else "setup"
        by = lambda *marks: [i for i, p in self.parts.items() if p[0] in marks]
        there, bad = by("ok", "old", "off"), by("bad", "net")
        more = [FIND, REMOVE] if there else []
        bios = OLD_BIOS if read("/sys/class/dmi/id/bios_version").startswith("2.16") else ""
        before = " ".join(filter(None, [bios, HHD if "tdp" in by("none") and hhd() else ""]))
        rest = {"setup": "Everything else is set up. " if there else "", "remove": "Everything else is gone. "}.get(what, "It is as before. ")
        return {
            "looking": lambda: ("One moment", "Looking at the device…", "", None, []),
            "fresh": lambda: ("Make SteamOS fit your AYANEO 2S", "Ten fixes for SteamOS. 220 MB, a few minutes.", before, ["Set up", "setup"], []),
            "update": lambda: ("Update ready", f"A new version for {count(len(by('old', 'none')))}." + (" The rest stays as it is." if by("ok") else ""), before, ["Update", "setup"], more),
            "partly": lambda: ("Almost complete", f"Still missing: {names(by('none'))}.", before, ["Finish setup", "setup"], more),
            "installed": lambda: ("Everything is set up", f"{count(len(there))} on, {len(by('left'))} left out." if by("left") else "All ten parts are on.", bios, None, more),
            "restart": lambda: ("Switch it off once", "Switch the device off and on again. Then the new drivers run.", "", OFF, more),
            "paused": lambda: ("Paused", "Two starts failed, so the package stays off. Set it up again to switch it on.", "", ["Set up again", "setup"], [FIND, REMOVE])
                              if read("/home/.ayaneo-2s/state/starts").endswith("1 1") else
                              ("Paused", "The last start failed, so the package is off for now. Switch the device off and on again. Then it runs.", "", OFF, [FIND, REMOVE]),
            "game": lambda: ("A game is running", "Close it first, then go on here.", "", ["Check again", "look"], []),
            "busy": lambda: ("Already running", "The package is being installed or repaired. Go on here when that is finished.", "",
                             ["Check again", "look"], [FIND]),
            "running": lambda: ({"setup": "Setting up", "remove": "Removing"}.get(what, "One moment"), "This takes a few seconds." if what in DIALS else self.doing(what), "", None, [["Stop", "stop"]]),
            "stopping": lambda: ("Stopping", "Cleaning up, so nothing is left half done.", "", None, []),
            "stopped": lambda: ("Stopped", "What is finished stays. Go on whenever you like.", "", ["Continue", "again"], [CLOSE]),
            "done": lambda: ("Done", "Switch the device off and on again. Then everything works.", WAY_BACK, OFF, [LATER]),
            "removed": lambda: ("Removed", "Switch the device off and on again. Then it is as before.", "", OFF, [LATER]),
            "offline": lambda: ("No connection", f"Connect to Wi-Fi, then try again. Still missing: {names(by('net'))}.", "", AGAIN, [LATER]),
            "failed": lambda: (f"{count(len(bad))} failed", rest + "Try again, or look for the reason.", "", AGAIN, [FIND, LATER]),
            "refused": lambda: ("That did not start", self.message, "", AGAIN, [FIND, LATER]),
            "unfit": lambda: ("This does not fit", self.message, "", CLOSE, []),
        }[self.kind]()

    def doing(self, what):
        name, about = PARTS.get(self.now, ("", ""))
        return " ".join(filter(None, [f"{name}: {about[0].lower()}{about[1:]}." if name and what == "setup" else f"Now: {name}." if name else "", DROPS]))

    def publish(self):
        with self.lock:
            title, text, note, button, more = self.page()
            total = len(self.job[2]) if self.job else len(PARTS)
            marks = [mark for mark, _ in self.parts.values()]
            # parts: mark is ok, old, none, off (needs a restart), left (does not fit), wait, now, bad or net. dials: the settings, key is what
            # {"do": "set", "what": id, "to": key} wants, and without free that asks for the password. live: only after {"do": "at", "row": ...}
            state = {
                "kind": self.kind, "job": self.job[0] if self.job else "", "title": title, "text": text, "note": note, "warn": OLD_BIOS in note, "button": button, "more": more, "line": self.line if self.kind == "running" else "",
                "parts": [{"id": i, "name": PARTS[i][0], "text": why or PARTS[i][1], "mark": mark} for i, (mark, why) in self.parts.items()],
                "reasons": [[PARTS[i][0], sentence(why), self.parts[i][0]] for i, why in self.reasons] if self.kind in ("done", "installed", "failed") else [],
                "done": len(self.finished) if self.job else sum(m in ("ok", "off") for m in marks), "total": total, "working": self.kind in ("running", "stopping"),
                "ask": self.asked, "battery": number(read(POWER + "BAT0/capacity"), 100), "live": self.live, "ring": self.shine(), "dials": self.dials(), "report": self.report, "still": self.still,
                "ready": bool(self.mine) and self.kind in ("looking", "installed", "update", "partly", "restart") or self.kind in ("running", "stopping") and self.job[0] in DIALS,
                "bios": BIOS_SHORT if read("/sys/class/dmi/id/bios_version").startswith("2.16") else "",
            }
            data = json.dumps(state)
            if data == self.written:
                return
            self.written = data
            with open(self.folder + "/state.new", "w") as f:
                f.write(data)
            os.replace(self.folder + "/state.new", self.folder + "/state.json")  # in one step, so the window never reads half of it
            self.tick += 1
            os.replace(f"{self.folder}/{self.tick - 1}.tick", f"{self.folder}/{self.tick}.tick")

    def turn(self, kind):
        self.kind = kind
        self.publish()

    # --- the settings -------------------------------------------------------------------------------------------------
    def dials(self):
        """All settings of parts that are here, with their steps and the one in use."""
        found = []
        for name, (title, path, part, option, text) in DIALS.items():
            key = setting(name)
            if part not in self.mine or key is None:
                continue
            if key not in [s["key"] for s in steps(name, None)]:
                self.own[name] = key  # stays in the list when you turn on
            all_steps = steps(name, self.own.get(name))
            free = os.access(ROOT + path, os.W_OK)
            if free or option:
                found.append({"id": name, "name": title, "text": text, "steps": all_steps, "now": [s["key"] for s in all_steps].index(key), "free": free})
        return found

    def set(self, name, key):
        """Turned to another step."""
        dial = next((d for d in self.dials() if d["id"] == name), None)
        if not dial or key not in [s["key"] for s in dial["steps"]]:
            return
        text = content(name, key)
        try:
            overwrite(DIALS[name][1], text)
        except OSError:  # an older installation: the file still belongs to root
            _, _, part, option, _ = DIALS[name]
            if option and (name != "fan" or key in PRESETS):
                self.start(name, ["--no-questions", option, key, part], [part])
            return
        if name == "color":
            self.painted = True
            paint(*text.rsplit(" ", 1))
        if name == "vibration":
            threading.Thread(target=self.feel, args=(key,), daemon=True).start()
        self.publish()

    def feel(self, key):
        """A short rumble and a click with the new strength, once you stop turning for a moment."""
        me = self.turned = object()
        time.sleep(0.12)
        with self.playing:
            for strength, on, off in ((1.0, 0.22, 0.12), (0.6, 0.05, 0)):
                if key == "0" or self.turned is not me:
                    break
                quiet(*RUMBLE, str(strength), seconds=3)
                time.sleep(on)
                quiet(*RUMBLE, "0.0", seconds=3)
                time.sleep(off)

    def leave(self):
        """You are done with the color of the rings. With a charger the light service goes on as soon as it finds what it has painted last."""
        last = read("/run/ayaneo-lights/last").split("\n")
        if self.painted and len(last) == 2 and read(POWER + "ACAD/online") == "1":
            paint(*last)
        self.painted = False

    def measure(self):
        """Battery, chip and fan as numbers, without those that this device does not tell."""
        chips = {read(path[len(ROOT):] + "/name"): path[len(ROOT):] for path in glob.glob(ROOT + "/sys/class/hwmon/hwmon*")}
        sensor = lambda chip, name: whole(f"{chips[chip]}/{name}") if chip in chips else None
        status, now, full, flow = read(POWER + "BAT0/status"), *(whole(f"{POWER}BAT0/{name}") for name in ("energy_now", "energy_full", "power_now"))
        level, limit, plugged = number(read(POWER + "BAT0/capacity"), None), number(read("/etc/ayaneo-charge/limit"), 0), read(POWER + "ACAD/online") == "1"
        state = {"Charging": "charging", "Discharging": "battery", "Full": "full"}.get(status) or ("held" if "[inhibit-charge]" in read(POWER + "BAT0/charge_behaviour") else "plugged" if plugged else "battery")
        if self.live and self.live["state"] != state:
            self.power.clear()
        self.power.append(flow or 0)
        mean = sum(self.power) / len(self.power)  # of the last half minute, or the time would jump
        goal = limit if state == "charging" and (level or 0) < limit < 100 else 100
        way = {"charging": lambda: full * goal / 100 - now, "battery": lambda: now}.get(state)
        pwm, power, warm = sensor("ayaneo_ec", "pwm1"), sensor("amdgpu", "power1_average"), sensor("amdgpu", "temp1_input")
        self.live = {
            "state": state, "level": level, "goal": goal, "minutes": round(max(0, way()) / mean * 60) if way and now and full and mean > 1e6 else None,
            "battery_watts": round(flow / 1e6, 1) if flow is not None else None, "chip_watts": round(power / 1e6, 1) if power is not None else None, "degrees": round(warm / 1000) if warm is not None else None,
            "fan_rpm": sensor("ayaneo_ec", "fan1_input"), "fan_percent": round(pwm / 2.55) if pwm is not None and sensor("ayaneo_ec", "pwm1_enable") == 1 else None,
        }

    def shine(self):
        """The light the rings really have: [hue, saturation, brightness from 0 to 1], or None if they are dark."""
        color, bright = read(RINGS + "multi_intensity"), whole(RINGS + "brightness")
        return [*seen(color), round(min(bright, 255) / 255, 2)] if bright and re.fullmatch(r"\d+ \d+ \d+", color) and any(map(int, color.split())) else None

    # --- looking at the device ---------------------------------------------------------------------------------------
    def look(self):
        rc, out = quiet("bash", HERE + "/install.sh", "--check")
        parts, reasons, mine = {}, [], read("/home/.ayaneo-2s/modules").split()
        self.mine = mine
        for i, state in re.findall(r"^([a-z]+) +(.+)$", out, re.M):
            if i not in PARTS:
                continue
            state, about = state[:14].strip(), state[14:].strip()  # the columns of install.sh --check
            parts[i] = {"installed": ["ok", ""], "not needed": ["ok", "Not needed"], "not installed": ["none", ""], "outdated": ["old", "Update ready"],
                        "needs restart": ["off", "Works after a restart"], "cannot run": ["left", "Left out"]}.get(state, ["old", "Set up again"])
            if state == "cannot run":
                reasons.append((i, about))
            elif i not in mine and state != "not needed":  # SteamOS has a part of the controller itself, that alone is no update
                parts[i] = ["none", ""]
        with self.lock:
            self.job, self.message = None, sentence((out.strip().splitlines() or ["install.sh did not answer"])[-1])
            if rc or len(parts) != len(PARTS):
                return self.turn("unfit")
            self.parts, self.reasons = {i: parts[i] for i in PARTS}, reasons
            marks = [mark for mark, _ in parts.values()]
            self.turn("busy" if locked() else "paused" if os.path.exists(ROOT + "/run/ayaneo-2s.paused") else "fresh" if not mine else
                      "update" if "old" in marks else "partly" if "none" in marks else "restart" if "off" in marks else "installed")

    def check(self, save=False):
        """The page "Find a problem"."""
        old = self.report or {}
        self.report = {"busy": True, "lines": [] if not save else old.get("lines", []), "title": "Looking…" if not save else old.get("title", ""), "saved": ""}
        self.publish()
        rc, out = quiet(sys.executable, HERE + "/ayaneo-doctor", *["--report"] * save, seconds=120)
        lines = []
        for line in out.splitlines():
            if m := re.match(r"(ok|note|PROBLEM) +([^:]+): (.*)", line):
                lines.append([m[1].lower(), m[2], capital(m[3]), ""])
            elif lines and (m := re.match(r"\s+→ (.*)", line)):
                lines[-1][3] = re.sub(r"(: )?\b([Rr])un \./install\.sh again\b", lambda m: (": c" if m[1] else "C" if m[2] == "R" else "c") + "hoose Set up again", m[1])
        problems = sum(line[0] == "problem" for line in lines)
        title = "The check did not work" if not lines else f"{count(problems, 'problem')} found" if problems else "No problem found"
        saved = "" if not save else "Saved as ayaneo-report.txt in your home folder." if "\nWritten to " in out else "The report could not be saved."
        lines.sort(key=lambda line: ("problem", "note", "ok").index(line[0]))
        self.report = {"busy": False, "lines": lines, "title": title, "saved": saved, "again": any("hoose Set up again" in line[3] for line in lines)}
        self.publish()

    # --- the password --------------------------------------------------------------------------------------------------
    def begin(self, what, args, parts):
        """Starts install.sh, or asks for the password first."""
        try:
            self.ask_or_work(what, args, parts)
        finally:
            self.starting = False

    def ask_or_work(self, what, args, parts):
        with self.lock:
            self.job, self.finished = (what, args, parts), set()
        if game_runs():
            return self.turn("game")
        if self.secret and (time.monotonic() > self.secret_until or self.wrong(self.secret)):
            self.secret = None
        if self.secret is None and quiet("sudo", "-k", "-n", "true")[0]:  # some have switched off the question for it
            self.asked = {"new": " NP " in quiet("passwd", "-S")[1], "error": "", "busy": False}
            return self.publish()
        self.work()

    @staticmethod
    def wrong(typed):
        return quiet("sudo", "-S", "-k", "-p", "", "true", text=typed)[0] != 0

    def password(self, text, again):
        new, error, typed = self.asked["new"], "", text.encode() + b"\n"
        asked = self.asked = {"new": new, "error": "", "busy": True}
        self.publish()
        if not text or "\n" in text:
            error = "Type a password first."
        elif new and text != again:
            error = "The two passwords are not the same."
        elif new and quiet("passwd", text=typed * 2)[0]:
            error = "SteamOS did not take this password. Try a longer one."
        elif self.wrong(typed):
            new, error = False, "That is not the right password."
        if self.asked is not asked:  # cancelled in the meantime
            return
        if error:
            self.asked = {"new": new, "error": error, "busy": False}
            return self.publish()
        self.asked, self.secret = None, typed
        self.work()

    # --- install.sh ---------------------------------------------------------------------------------------------------
    def work(self):
        what, args, parts = self.job
        with self.lock:
            self.reasons, self.line, self.now, self.stopped = [], "", "", False
            before = dict(self.parts)
            self.parts.update({i: ["wait", ""] for i in parts})
        self.turn("running")
        self.starting = False
        self.process = p = subprocess.Popen(["sudo", "-S", "-k", "-p", "", "bash", "-c", AS_ROOT, "ayaneo-2s", HERE + "/install.sh", *args],
                                            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, cwd=HERE, start_new_session=True)
        if self.secret:
            p.stdin.write(self.secret)
            p.stdin.flush()
        summary, last = False, ""
        for line in p.stdout:
            line = line.decode(errors="replace").rstrip().rpartition("\r")[2]
            if line.startswith("== Summary"):
                summary = True
            elif m := re.match(r"== ([a-z]+): ", line):
                self.now, self.line = m[1] if m[1] in parts else self.now, ""
                self.parts[self.now] = ["now", "Working…"]
            elif line.startswith("Log: "):
                break  # the table ends here
            elif summary and (m := re.match(r"([a-z]+) +(.*)", line)) and m[1] in parts:
                self.result(m[1], m[2])
            elif line.strip():
                last = self.line = line.strip()
                if not summary and self.now and re.match(r"   (ok$|FAILED: |skipped: |left out: |no connection to the internet)", line):
                    self.result(self.now, last)
            self.publish()
        for _ in p.stdout:  # what is said after the table
            pass
        rc = p.wait()
        p.stdin.close()
        self.process, self.secret_until = None, time.monotonic() + KEEP
        with self.lock:
            self.parts.update({i: before[i] for i in parts if i not in self.finished})
            bad = [mark for mark, _ in self.parts.values() if mark in ("bad", "net")]
            self.reasons.sort(key=lambda r: (self.parts[r[0]][0] == "left", list(PARTS).index(r[0])))
            self.message = sentence(last)
            if rc == 130 or self.stopped and rc:
                kind = "stopped"
            elif rc == 0:
                kind = {"setup": "done", "remove": "removed"}.get(what)
            elif not summary:
                kind = "busy" if "already running" in last else "game" if "game is running" in last else "refused"
            else:
                kind = "offline" if bad and {*bad} == {"net"} else "failed"
            if kind:
                self.turn(kind)
        if not kind:  # a setting, and the start page shows it
            self.look()

    def result(self, i, said):
        """One module is through: ok, FAILED: why, skipped: why, left out: why, no connection ..."""
        word, _, why = said.partition(": ")
        self.finished.add(i)
        self.reasons = [r for r in self.reasons if r[0] != i]
        if word == "ok":
            self.parts[i] = ["none" if self.job[0] == "remove" else "ok", ""]
        elif word.startswith("no connection"):
            self.parts[i] = ["net", "Needs the internet"]
            self.reasons.append((i, "no connection to the internet"))
        else:
            self.parts[i] = ["left", "Left out"] if word == "left out" else ["bad", "Did not work"]
            self.reasons.append((i, why))

    def stop(self):
        p = self.process
        if p and not self.stopped:
            self.stopped = True
            self.turn("stopping")
            try:
                p.stdin.write(b"stop\n")
                p.stdin.flush()
            except OSError:
                pass  # it has just finished

    def idle(self):
        return self.kind not in ("running", "stopping") and self.asked is None and not self.starting

    def start(self, *job):
        if self.idle():
            self.starting = True  # a second tap must not start it twice
            threading.Thread(target=self.begin, args=job, daemon=True).start()

    # --- what was tapped ----------------------------------------------------------------------------------------------
    def obey(self, order):
        do = order.get("do")
        start = lambda work, *a: threading.Thread(target=work, args=a, daemon=True).start()
        idle = self.idle()
        jobs = {"setup": ("setup", ["--no-questions"], list(PARTS)), "remove": ("remove", ["--uninstall"], list(reversed(PARTS))), "again": self.job}
        if jobs.get(do):
            self.start(*jobs[do])
        elif do == "hello":
            self.greeted = True
        elif do == "set" and idle:
            self.set(order.get("what"), str(order.get("to")))
        elif do == "at":  # the setting somebody is on, or another word where the live values show, or nothing
            if self.at == "color" != order.get("row"):
                self.leave()
            self.at = order.get("row")
        elif do == "feel":  # the strength in use once more
            threading.Thread(target=self.feel, args=(setting("vibration"),), daemon=True).start()
        elif do == "password" and self.asked and not self.asked["busy"]:
            start(self.password, str(order.get("text", "")), str(order.get("again", "")))
        elif do == "cancel" and self.asked:
            self.asked = None
            self.publish()
        elif do == "stop":
            self.stop()
        elif do == "look" and idle:
            start(self.look)
        elif do in ("doctor", "save") and not (self.report or {}).get("busy"):
            start(self.check, do == "save")
        elif do == "off" and idle and quiet("systemctl", "poweroff")[0]:
            self.message = "SteamOS did not switch off. Use the power button instead."
            self.turn("refused")

    def listen(self, alive):
        """Until the window is closed."""
        rest, seen, measured = b"", time.monotonic(), 0
        while alive():
            if select.select([self.pipe], [], [], 0.3)[0]:
                *lines, rest = (rest + os.read(self.pipe, 65536)).split(b"\n")
                for line in lines:
                    try:
                        self.obey(json.loads(line))
                    except (ValueError, AttributeError):
                        pass
            if self.at and time.monotonic() - measured >= 2:
                measured = time.monotonic()
                self.measure()
                self.publish()
            if self.kind in ("busy", "game") and time.monotonic() - seen > 3:
                seen = time.monotonic()
                if not (locked() or game_runs()):
                    self.look()


def main():
    folder = os.environ.get("XDG_RUNTIME_DIR", "")
    if not os.path.isdir(folder):
        sys.exit("no folder in memory for this session")
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))  # a crash must not write the password to the disk
    for sign in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
        signal.signal(sign, lambda *_: sys.exit(0))
    env = dict(os.environ, QML_XHR_ALLOW_FILE_READ="1", QML_XHR_ALLOW_FILE_WRITE="1", QML_DISABLE_DISK_CACHE="1")
    with tempfile.TemporaryDirectory(prefix="ayaneo-2s.", dir=folder) as folder:
        os.mkfifo(folder + "/in", 0o600)
        w = Window(folder)
        w.publish()
        threading.Thread(target=w.look, daemon=True).start()
        screen = None
        try:
            for _ in range(3):  # if the window crashes in the middle of the work, it comes back
                screen = subprocess.Popen(["qml6", HERE + "/src/window.qml", "--", folder], env=env, stdin=subprocess.DEVNULL)
                w.listen(lambda: screen.poll() is None)
                if not w.process:
                    break
        except OSError as e:
            sys.exit(f"qml6 does not start: {e}")
        finally:
            for sign in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
                signal.signal(sign, signal.SIG_IGN)
            if screen and screen.poll() is None:
                screen.terminate()
                screen.wait()
            w.leave()
            w.stop()
            w.turned = None
            with w.playing:  # not while the motor runs
                pass
            while w.process:
                time.sleep(0.1)
        if not w.greeted:
            sys.exit("the window did not open")


if __name__ == "__main__":
    main()
