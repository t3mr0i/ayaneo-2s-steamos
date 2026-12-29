#!/usr/bin/python3
"""Checks src/window.py, the part behind the window, with a made-up install.sh, sudo and doctor. Needs neither Qt nor an AYANEO.
python3 tests/test_window.py [SECTION]
The sections do not know of each other and run at the same time, each with a device of its own."""
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time

SECTIONS = "start_page", "set_up", "goes_wrong", "stops", "first_password", "settings", "doctor", "program"
if len(sys.argv) < 2:
    runs = [subprocess.Popen([sys.executable, "-I", os.path.abspath(__file__), name], stdout=subprocess.PIPE, stderr=subprocess.STDOUT) for name in SECTIONS]
    sums = [0, 0]
    for name, run in zip(SECTIONS, runs):
        *said, last = run.communicate()[0].decode(errors="replace").strip().split("\n")
        done = last.split() if last.endswith(" failed") else [0, "", 1]
        sums = [sums[0] + int(done[0]), sums[1] + int(done[2])]
        if int(done[2]):
            print(f"--- {name}", *said, *[last] * (last[-7:] != " failed"), sep="\n")
    print(f"{sums[0]} ok, {sums[1]} failed")
    sys.exit(sums[1] > 0)

SRC = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "src")
MARK = "Zebra-7 \"$x' ü"  # the password. Nothing but sudo and passwd may ever see it
tmp = tempfile.TemporaryDirectory(prefix="aya-window.")
T = tmp.name
R, BIN, PKG = T + "/root", T + "/bin", T + "/pkg"
for d in (R + "/run", R + "/etc/ayaneo-haptics", R + "/etc/ayaneo-lights", R + "/etc/ayaneo-fan", R + "/run/ayaneo-lights", R + "/sys/class/power_supply/BAT0", R + "/sys/class/power_supply/ACAD", R + "/sys/class/leds/ayaneo:rgb:joystick_rings",
          R + "/sys/class/hwmon/hwmon3", R + "/sys/class/hwmon/hwmon4", R + "/sys/class/dmi/id", R + "/home/.ayaneo-2s", BIN, PKG + "/src", T + "/home", T + "/xdg"):
    os.makedirs(d)
for name in ("window.py", "fan.py"):
    shutil.copy(SRC + "/" + name, PKG + "/src/" + name)
os.environ.update(AYA_TEST_ROOT=R, HOME=T + "/home", XDG_RUNTIME_DIR=T + "/xdg", PATH=BIN + ":" + os.environ["PATH"])
sys.path[:0] = [PKG + "/src", SRC]
sys.dont_write_bytecode = True
import window  # noqa: E402

FAKES = {
    BIN + "/sudo": """echo "sudo $*" >>"$R/calls"; ask=1
while :; do case $1 in -n) ask=; shift ;; -S | -k) shift ;; -p) shift 2 ;; *) break ;; esac; done
[ ! -e "$R/no-question" ] || exec "$@"
[ -n "$ask" ] || exit 1
for _ in 1 2 3; do IFS= read -r p || exit 1; [ "$p" != "$(cat "$R/password")" ] || exec "$@"; echo "Sorry, try again."; done; exit 1""",
    BIN + "/passwd": """echo "passwd $*" >>"$R/calls"
if [ "$1" = -S ]; then if [ -s "$R/password" ]; then echo "deck P 2026-12-01"; else echo "deck NP 2026-12-01"; fi; exit; fi
IFS= read -r a; IFS= read -r b; [ "$a" = "$b" ] && [ ${#a} -gt 3 ] && printf '%s\\n' "$a" >"$R/password" """,
    BIN + "/pgrep": """[ -e "$R/game" ]""",
    BIN + "/kreadconfig6": """cat "$R/animation" 2>/dev/null""",
    BIN + "/systemctl": """echo "systemctl $*" >>"$R/calls"; [ ! -e "$R/stays-on" ]""",
    BIN + "/busctl": """echo "busctl $*" >>"$R/calls" """,
    PKG + "/install.sh": """case " $* " in *" --check "*) cat "$R/check"; exit "$(cat "$R/check-rc" 2>/dev/null || echo 0)" ;; esac
echo "install.sh $*" >>"$R/calls"; { ps -axww -o args; env; } >"$R/seen"
trap 'trap "" INT TERM HUP; echo; echo "== Interrupted. Run the same command again, it finishes the rest."; echo cleaned up >>"$R/calls"; exit 130' INT TERM HUP
. "$R/plan" """,
}
for path, text in FAKES.items():
    with open(path, "w") as f:
        f.write(f"#!/bin/bash\nR='{R}'\n{text}\n")
    os.chmod(path, 0o755)
with open(PKG + "/ayaneo-doctor", "w") as f:
    f.write("""import os, sys
print("ok      Package: version 3.0")
print("PROBLEM Fan: runs at 100 %: far too fast\\n        → Run ./install.sh again")
print("note    Battery: charge limit is 80 %")
print("\\n1 problem found. Start with the first one.")
if sys.argv[1:] == ["--report"]:
    print("\\nWritten to " + os.path.expanduser("~/ayaneo-report.txt") + ". Look through it")
sys.exit(1)
""")

good = bad = 0
IDS = list(window.PARTS)


def ok(name, true, *shown):
    global good, bad
    if true:
        good += 1
    else:
        bad += 1
        print("FAILED:", name, *shown)


def put(name, text):
    with open(R + "/" + name, "w") as f:
        f.write(text)


def get(name):
    try:
        with open(R + "/" + name) as f:
            return f.read()
    except OSError:
        return ""


def drop(*names):
    for name in names:
        if os.path.exists(R + "/" + name):
            os.unlink(R + "/" + name)


def device(states=None, default="not installed", **files):
    """What install.sh --check says, and nothing left over from the test before."""
    for name in ("etc/ayaneo-haptics/level", "etc/ayaneo-fan/curve", "etc/ayaneo-lights/color", "etc/ayaneo-lights/charging"):
        drop(name)
    drop("run/ayaneo-lights/last", "calls", "game", "no-question", "stays-on", "check-rc", "run/ayaneo-2s.paused", "seen", "animation")
    states = states or {}
    put("check", "".join(f"{i:<11} {states.get(i, (default,))[0]:<14} {(states.get(i, ('',)) + ('about it',))[1]}\n" for i in IDS))
    put("home/.ayaneo-2s/modules", " ".join(i for i in IDS if states.get(i, (default,))[0] not in ("not installed", "cannot run")) + "\n")
    put("password", MARK + "\n")
    put("sys/class/dmi/id/bios_version", files.get("bios", "2.15_S20") + "\n")
    put("etc/ayaneo-haptics/level", "5 9 38 0 100\n")
    put("etc/ayaneo-fan/curve", "# Fan curve\n# A change counts at once.\n40:26 45:32 50:39 55:46 60:54 65:63 70:74 80:90 90:100\n")
    put("etc/ayaneo-lights/color", "255 64 0 100\n")
    put("etc/ayaneo-lights/charging", "30\n")
    put("sys/class/power_supply/ACAD/online", "0\n")
    put("sys/class/power_supply/BAT0/status", "Discharging\n")


def plan(results, rc=0, before=""):
    """The output of an installation. results: module -> last line."""
    lines = [f"echo; echo '== {i}: about'; echo '   doing something'; echo '   {r}'" for i, r in results.items()]
    table = "".join(f"echo '{i:<11} {r}'\n" for i, r in results.items())
    put("plan", before + "\n" + "\n".join(lines) + f"\necho; echo '== Summary (install)'\n{table}echo 'Log: x'; echo 'Something did not work.'; exit {rc}\n")


class Tapper:
    """One window: taps on it and waits for what it shows."""

    def __init__(self):
        self.folder = tempfile.mkdtemp(dir=T)
        os.mkfifo(self.folder + "/in")
        self.w = window.Window(self.folder)
        self.open = True
        self.thread = threading.Thread(target=self.w.listen, args=(lambda: self.open,), daemon=True)
        self.thread.start()
        self.w.look()

    def tap(self, do, **more):
        with open(self.folder + "/in", "w") as f:
            f.write(json.dumps({"do": do, **more}) + "\n")
        return self

    @property
    def s(self):
        with open(self.folder + "/state.json") as f:
            return json.load(f)

    def until(self, true, seconds=15):
        if isinstance(true, str):
            kind = true
            true = lambda s: s["kind"] == kind
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            s = self.s
            if true(s):
                return s
            time.sleep(0.02)
        print("  waited in vain, kind is", s["kind"], s["ask"])
        return s

    def login(self, text=MARK, again=""):
        self.until(lambda s: s["ask"] and not s["ask"]["busy"])
        return self.tap("password", text=text, again=again)

    def end(self):
        self.open = False
        self.thread.join()


def marks(s):
    return {i: p["mark"] for i, p in zip(IDS, s["parts"])}


def clean():
    """The password is in no command line, no environment, no log and no file of the window."""
    seen = get("seen") + get("calls")
    for folder, _, files in os.walk(T):
        for name in files:
            path = os.path.join(folder, name)
            if path != R + "/password" and os.path.isfile(path):
                with open(path, errors="replace") as f:
                    if "Zebra-7" in f.read():
                        print("  found in", path)
                        return False
    return "Zebra-7" not in seen


# --- what the start page says ----------------------------------------------------------------------------------------
def start_page():
    device()
    t = Tapper()
    s = t.s
    ok("a new device", s["kind"] == "fresh" and s["button"] == ["Set up", "setup"] and s["more"] == [], s)
    ok("tells the window that there is something new", [f for f in os.listdir(t.folder) if f.endswith(".tick")] == [f"{t.w.tick}.tick"] and t.w.tick > 0, os.listdir(t.folder))
    ok("ten parts, none there", [p["mark"] for p in s["parts"]] == ["none"] * 10 and s["parts"][1]["name"] == "Watts")
    ok("and nothing to warn of", s["note"] == "" and not s["warn"], s["note"])
    device({"controller": ("outdated",)})
    put("home/.ayaneo-2s/modules", "")
    t.w.look()
    ok("a new device whose controller SteamOS knows already", t.s["kind"] == "fresh" and marks(t.s)["controller"] == "none", t.s["kind"])
    put("home/.ayaneo-2s/modules", " fan\n")
    t.w.look()
    ok("nor is it an update for somebody who wanted only the fan", t.s["kind"] == "partly" and marks(t.s)["controller"] == "none", t.s["kind"])
    device(bios="2.16_S20")
    t.tap("look")
    s = t.until(lambda s: s["warn"])
    ok("BIOS 2.16", "drains the battery" in s["note"] and s["warn"], s["note"])
    for name, states, default, kind in (
            ("all there", {}, "installed", "installed"), ("one is old", {"fan": ("outdated",)}, "installed", "update"), ("a driver is missing after an update", {"tdp": ("driver missing",)}, "installed", "update"),
            ("one is missing", {"display": ("not installed",)}, "installed", "partly"), ("wants a restart", {"charge": ("needs restart",)}, "installed", "restart"),
            ("does not need the headphones", {"headphones": ("not needed",)}, "installed", "installed"), ("only those that fit", {"display": ("cannot run", "another panel")}, "installed", "installed"),
            ("none there, one does not fit", {"display": ("cannot run", "another panel")}, "not installed", "fresh")):
        device(states, default)
        t.w.look()
        s = t.s
        ok(name, s["kind"] == kind, s["kind"])
        ok(name + ": buttons", bool(s["button"]) == (kind != "installed") and (kind == "fresh" or ["Remove all", "remove"] in s["more"]) and s["ready"] == (kind != "fresh"), s["button"], s["more"])
    device({"display": ("not installed",), "fan": ("outdated",)}, "installed")
    t.w.look()
    ok("counts what is up to date", (t.s["done"], t.s["total"]) == (8, 10), t.s["done"], t.s["total"])
    device({"display": ("cannot run", "this 2S has another panel")}, "installed")
    t.w.look()
    ok("why something is left out", t.s["reasons"] == [["Smooth picture", "This 2S has another panel.", "left"]] and marks(t.s)["display"] == "left", t.s["reasons"])
    put("run/ayaneo-2s.paused", "")
    t.w.look()
    ok("a start without the package", t.s["kind"] == "paused" and (t.s["button"] or [0, 0])[1] == "off", t.s["button"])
    os.makedirs(R + "/home/.ayaneo-2s/state", exist_ok=True)
    put("home/.ayaneo-2s/state/starts", "7.2 1 1\n")
    t.w.look()
    ok("two failed starts: setting it up again is the way", t.s["kind"] == "paused" and (t.s["button"] or [0, 0])[1] == "setup", t.s["button"])
    drop("home/.ayaneo-2s/state/starts")
    device(default="installed")
    with open(R + "/run/ayaneo-2s.lock", "w") as lock:
        window.fcntl.flock(lock, window.fcntl.LOCK_EX)
        t.w.look()
        ok("the repair is running", t.s["kind"] == "busy")
    s = t.until("installed")
    ok("goes on by itself afterwards", s["kind"] == "installed")
    put("check", "   This is not SteamOS. Nothing was changed.\n")
    put("check-rc", "1")
    t.w.look()
    ok("not SteamOS", t.s["kind"] == "unfit" and t.s["text"] == "This is not SteamOS. Nothing was changed.", t.s["text"])
    t.end()


# --- set up ----------------------------------------------------------------------------------------------------------
def set_up():
    device()
    plan({i: "ok" for i in IDS}, before=f"until [ -e '{R}/go' ]; do sleep 0.05; done; echo '== controller: about'; echo '   downloading'; until [ -e '{R}/go2' ]; do sleep 0.05; done")
    t = Tapper()
    s = t.tap("setup").until(lambda s: s["ask"])
    ok("asks for the password", s["ask"] == {"new": False, "error": "", "busy": False} and "install.sh" not in get("calls"), s["ask"])
    s = t.login("wrong").until(lambda s: s["ask"] and s["ask"]["error"])
    ok("wrong password: says so and asks again", "not the right" in s["ask"]["error"] and s["kind"] == "fresh" and "install.sh" not in get("calls"), s["ask"])
    s = t.login("").until(lambda s: s["ask"] and "first" in s["ask"]["error"])
    ok("empty password", s["kind"] == "fresh")
    s = t.login().until("running")
    ok("right password: starts", s["ask"] is None and s["working"] and s["button"] is None and s["more"] == [["Stop", "stop"]], s)
    ok("all wait", set(marks(s).values()) == {"wait"} and s["done"] == 0 and s["total"] == 10, marks(s))
    put("go", "")
    s = t.until(lambda s: marks(s)["controller"] == "now" and s["line"] == "downloading")
    ok("shows the part and what it does", s["text"].startswith("Buttons: like on a Steam Deck.") and "drops out" in s["text"] and s["job"] == "setup" and s["line"] == "downloading", s["text"], s["line"])
    t.tap("setup").tap("remove").tap("off")
    put("go2", "")
    s = t.until("done")
    ok("all lit", set(marks(s).values()) == {"ok"} and s["button"] == ["Switch off now", "off"] and "power button" in s["note"], s)
    ok("ran once, without questions", get("calls").count("install.sh") == 2 and "install.sh --no-questions\n" in get("calls"), get("calls"))
    ok("does not switch off by itself", "poweroff" not in get("calls"))
    ok("the password is nowhere", clean())
    t.tap("off")
    time.sleep(0.6)
    ok("switches off", "systemctl poweroff" in get("calls"))
    drop("go", "go2")
    t.end()

    device()
    plan({**{i: "ok" for i in IDS}, "display": "left out: this 2S has another panel than the tested one"})
    put("no-question", "")
    t = Tapper()
    s = t.tap("setup").tap("setup").until("done")
    ok("tapped twice, runs once", get("calls").count("\ninstall.sh") == 1, get("calls"))
    ok("sudo does not ask: no question here either, and it runs to the end", s["kind"] == "done" and marks(s)["display"] == "left", s["kind"])
    ok("says what is left out", s["reasons"] == [["Smooth picture", "This 2S has another panel than the tested one.", "left"]], s["reasons"])
    put("stays-on", "")
    s = t.tap("off").until("refused")
    ok("SteamOS does not switch off", "power button" in s["text"], s["text"])
    t.end()


# --- things that go wrong --------------------------------------------------------------------------------------------
def goes_wrong():
    device()
    plan({**{i: "ok" for i in IDS}, "leds": "FAILED: the LED driver shows no joystick lights", "fan": "skipped: Handheld Daemon still controls the fan", "sensor": "no connection to the internet, try again later"}, 1)
    t = Tapper()
    s = t.tap("setup").login().until("failed")
    ok("three did not work", s["title"] == "3 parts failed" and s["button"][0] == "Try again" and ["Find a problem", "doctor"] in s["more"], s["title"], s["more"])
    ok("with the reasons", s["reasons"] == [["Fan", "Handheld Daemon still controls the fan.", "bad"], ["Lights", "The LED driver shows no joystick lights.", "bad"], ["Motion control", "No connection to the internet.", "net"]], s["reasons"])
    plan({i: "ok" for i in IDS})
    s = t.tap("again").until("done")
    ok("again, without another question", s["kind"] == "done" and s["ask"] is None, s["kind"], s["ask"])
    put("password", "changed\n")
    s = t.tap("setup").until(lambda s: s["ask"])
    ok("the password has changed: asks", s["ask"] is not None)
    s = t.tap("cancel").until(lambda s: not s["ask"])
    ok("cancel changes nothing", s["kind"] == "done" and s["ask"] is None)
    t.w.secret_until = 0
    put("password", MARK + "\n")
    s = t.tap("setup").until(lambda s: s["ask"])
    ok("after five minutes it asks again", s["ask"] is not None and t.w.secret is None)
    t.end()

    device({"controller": ("installed",)})
    plan({**{i: "no connection to the internet, try again later" for i in IDS}, "controller": "ok"}, 1)
    t = Tapper()
    s = t.tap("setup").login().until("offline")
    ok("no connection", s["title"] == "No connection" and "Watts" in s["text"] and s["button"][0] == "Try again", s["title"], s["text"])
    for said, kind in (("the script is already running. After a SteamOS update it does that on its own.", "busy"), ("A game is running. Please close it and start again.", "game"), ("only 900 MB free in /home", "refused")):
        put("plan", f"echo '   {said}' >&2; exit 1\n")
        seen = []
        turn, t.w.turn = t.w.turn, lambda k, turn=t.w.turn: (turn(k), seen.append(k))
        t.tap("setup").until(lambda s: kind in seen)
        ok("refused: " + kind, kind in seen and (kind != "refused" or t.s["text"] == "Only 900 MB free in /home."), seen, t.s["text"])
        t.w.turn = turn
        t.until(lambda s: kind == "refused" or s["kind"] == "partly")
    put("game", "")
    drop("calls")
    s = t.tap("setup").until("game")
    ok("a game runs: does not start", "install.sh" not in get("calls") and s["button"] == ["Check again", "look"], s["button"])
    drop("game")
    ok("goes on when it is closed", t.until("partly")["kind"] == "partly")
    t.end()


# --- stop ------------------------------------------------------------------------------------------------------------
def stops():
    device({"controller": ("installed",), "tdp": ("outdated",)})
    put("plan", "echo '== controller: about'; echo '   ok'; echo '== tdp: about'; echo '   compiling'; sleep 30; echo '   ok'\n")
    t = Tapper()
    t.tap("setup").login().until(lambda s: s["line"] == "compiling")
    begun = time.monotonic()
    s = t.tap("stop").until("stopped")
    ok("stops at once", time.monotonic() - begun < 5 and s["button"] == ["Continue", "again"], s["kind"])
    ok("install.sh cleans up after itself", "cleaned up" in get("calls"))
    ok("the rest is as before", [marks(s)[i] for i in ("controller", "tdp", "fan")] == ["ok", "old", "none"], marks(s))
    plan({i: "ok" for i in IDS})
    ok("continues", t.tap("again").until("done")["kind"] == "done")
    t.end()


# --- no password yet, remove, vibration --------------------------------------------------------------------------------
def first_password():
    device()
    drop("password")
    plan({i: "ok" for i in IDS})
    t = Tapper()
    s = t.tap("setup").until(lambda s: s["ask"])
    ok("no password yet: choose one", s["ask"]["new"])
    s = t.login(MARK, "something else").until(lambda s: s["ask"] and s["ask"]["error"])
    ok("two different ones", "not the same" in s["ask"]["error"] and s["ask"]["new"] and not get("password"), s["ask"])
    s = t.login("abc", "abc").until(lambda s: s["ask"] and "longer" in s["ask"]["error"])
    ok("SteamOS does not take it", s["ask"]["new"] and not get("password"), s["ask"])
    s = t.login(MARK, MARK).until("done")
    ok("sets it and starts", s["kind"] == "done" and get("password") == MARK + "\n", s["kind"])
    ok("the new password is nowhere else", clean())
    plan({i: "ok" for i in reversed(IDS)})
    s = t.tap("remove").until("removed")
    ok("removes everything", set(marks(s).values()) == {"none"} and "install.sh --uninstall\n" in get("calls") and s["button"][1] == "off", marks(s))
    t.end()


# --- the settings of the start page ----------------------------------------------------------------------------------
def settings():
    LED = "sys/class/leds/ayaneo:rgb:joystick_rings/"
    device(default="installed")
    t = Tapper()
    dial = lambda name: next((d for d in t.s["dials"] if d["id"] == name), None)
    now = lambda name: dial(name)["steps"][dial(name)["now"]]
    keys = lambda name: [s["key"] for s in dial(name)["steps"]]

    def turn(name, key):
        t.tap("set", what=name, to=key).until(lambda s: now(name)["key"] == key, 5)

    ok("all four, and each can be changed", [d["id"] for d in t.s["dials"]] == ["vibration", "fan", "color", "lights"] and all(d["free"] for d in t.s["dials"]) and t.s["ready"], t.s["dials"])
    ok("the ones in use", [now(name)["name"] for name in ("vibration", "fan", "color", "lights")] == ["Firm", "Balanced", "Orange", "Normal"] and now("vibration")["number"] == 9, t.s["dials"])
    ok("a wheel of colors: off, white, twelve", len(keys("color")) == 14 and keys("color")[:3] == ["off", "255 255 255", "255 0 0"] and "0 0 255" in keys("color"), keys("color"))
    import lights
    ok("the colors of the charge are on it", [window.led(n * 1.2) for n in (0, 25, 50, 100)] == [lights.color(n) for n in (0, 25, 50, 100)], window.led(120), lights.color(100))
    said = subprocess.run(["bash", "-c", ". modules/vibration.sh; for n in {0..100}; do strength_values $n; done"], cwd=os.path.dirname(SRC), stdout=subprocess.PIPE).stdout.decode().splitlines()
    ok("the same strengths as the installer", len(said) == 101 and said == [window.content("vibration", str(n)) for n in range(101)], said[:3])
    ok("with their points", dial("fan")["steps"][0]["curve"][:2] == [[40, 20], [45, 24]] and window.points("1:2 x") == window.points("") == [], dial("fan")["steps"][0])
    ok("the same curves as the fan service", window.PRESETS == __import__("fan").PRESETS and list(window.CURVES) == list(window.PRESETS), window.PRESETS)

    size = len(get("etc/ayaneo-haptics/level"))
    turn("vibration", "0")
    ok("off, written over the old text without making it shorter", get("etc/ayaneo-haptics/level") == "0 0 1 0 0".ljust(size - 1) + "\n", repr(get("etc/ayaneo-haptics/level")))
    time.sleep(0.3)
    ok("nothing to feel then", "busctl" not in get("calls"))
    t.tap("set", what="vibration", to="100").tap("set", what="vibration", to="50")
    turn("vibration", "12")
    ok("stronger", get("etc/ayaneo-haptics/level").split() == ["7", "12", "44", "0", "100"], get("etc/ayaneo-haptics/level"))
    time.sleep(1.2)
    felt = [line.split()[-1] for line in get("calls").splitlines()]
    ok("one short sample for the last of three quick steps, and the motor is off again", felt == ["1.0", "0.0", "0.6", "0.0"], felt)
    drop("calls")
    t.tap("feel")
    time.sleep(1)
    ok("the same once more", [line.split()[-1] for line in get("calls").splitlines()] == ["1.0", "0.0", "0.6", "0.0"], get("calls"))
    turn("fan", "quiet")
    curve = get("etc/ayaneo-fan/curve")
    ok("another curve, the notes in the file stay", curve.startswith("# Fan curve\n# A change counts at once.\n") and curve.splitlines()[2].split() == window.PRESETS["quiet"].split(), curve)
    turn("lights", "100")
    ok("brighter while charging", get("etc/ayaneo-lights/charging") == "100\n", get("etc/ayaneo-lights/charging"))
    t.tap("at", row="color")
    turn("color", "0 0 255")
    ok("a color: kept, with the brightness from before, and on the rings at once", get("etc/ayaneo-lights/color").split() == ["0", "0", "255", "100"] and (get(LED + "multi_intensity"), get(LED + "brightness")) == ("0 0 255", "100"), get("etc/ayaneo-lights/color"))
    ok("the light the rings really have", t.s["ring"] == [0.667, 1.0, 0.39], t.s["ring"])
    turn("color", "off")
    ok("or that they are dark", t.s["ring"] is None, t.s["ring"])
    ok("no color", get("etc/ayaneo-lights/color").split() == ["0"] * 4 and get(LED + "brightness") == "0")
    turn("color", "255 255 255")
    ok("and one again", get("etc/ayaneo-lights/color").split() == ["255", "255", "255", "80"])
    t.tap("at", row="fan")
    time.sleep(0.4)
    ok("without a charger it stays", get(LED + "multi_intensity") == "255 255 255")
    put("sys/class/power_supply/ACAD/online", "1\n")
    put("run/ayaneo-lights/last", "255 102 0\n76")
    t.tap("at", row="color")
    turn("color", "0 255 255")
    ok("shows it while charging too", get(LED + "multi_intensity") == "0 255 255")
    t.tap("at", row="")
    time.sleep(0.4)
    ok("then the rings go back to the charge, and the color is kept", (get(LED + "multi_intensity"), get(LED + "brightness")) == ("255 102 0", "76") and get("etc/ayaneo-lights/color").split() == ["0", "255", "255", "80"])

    put("etc/ayaneo-haptics/level", "15 25 70 0 100\n")
    put("etc/ayaneo-lights/color", "12 34 56 78   \n")
    put("etc/ayaneo-fan/curve", "40:30 60:60 90:100   \n")
    put("etc/ayaneo-lights/charging", "45   \n")
    t.w.publish()
    ok("values of your own", [now(name)["key"] for name in ("vibration", "fan", "color", "lights")] == ["25", "40:30 60:60 90:100", "12 34 56", "45"] and all(now(name)["name"] == "Your own" for name in ("vibration", "fan", "color", "lights")), t.s["dials"])
    turn("fan", "cool")
    turn("fan", "40:30 60:60 90:100")
    ok("and back to them", get("etc/ayaneo-fan/curve").split() == ["40:30", "60:60", "90:100"], get("etc/ayaneo-fan/curve"))
    before = [get(f) for f in ("etc/ayaneo-haptics/level", "etc/ayaneo-lights/charging", "etc/ayaneo-lights/color", "etc/ayaneo-fan/curve")]
    drop("calls")
    t.tap("set", what="vibration", to=101).tap("set", what="lights", to="5; reboot").tap("set", what="vibration").tap("set", what="leds", to=5).tap("set").tap("at").tap("nonsense")
    with open(t.folder + "/in", "w") as f:
        f.write("not json\n[1]\n\n")
    time.sleep(0.4)
    ok("does nothing with nonsense", before == [get(f) for f in ("etc/ayaneo-haptics/level", "etc/ayaneo-lights/charging", "etc/ayaneo-lights/color", "etc/ayaneo-fan/curve")] and get("calls") == "" and t.s["kind"] == "installed")
    t.end()

    # an older installation: the files belong to root, and the installer changes them
    device(default="installed")
    drop("etc/ayaneo-lights/color", "etc/ayaneo-lights/charging")
    os.chmod(R + "/etc/ayaneo-haptics/level", 0o444)
    t = Tapper()
    ok("older installation: no color, the others need the password", [(d["id"], d["free"]) for d in t.s["dials"]] == [("vibration", False), ("fan", True), ("lights", False)] and now("lights")["key"] == "30", t.s["dials"])
    put("plan", f"echo '== leds: about'; echo '   ok'; echo 60 >'{R}/etc/ayaneo-lights/charging'; echo '== Summary (install)'; echo 'leds        ok'; echo 'Log: x'; exit 0\n")
    s = t.tap("set", what="lights", to="60").login().until(lambda s: s["kind"] == "running")
    ok("stays on the start page meanwhile", s["ready"] and s["working"], s["kind"])
    s = t.until("installed")
    ok("through the installer", now("lights")["key"] == "60" and "install.sh --no-questions --charge-lights 60 leds\n" in get("calls"), now("lights"))
    put("plan", "echo '== vibration: about'; echo '   FAILED: no'; echo '== Summary (install)'; echo 'vibration   FAILED: the controller did not come back'; echo 'Log: x'; exit 1\n")
    s = t.tap("set", what="vibration", to="12").until("failed")
    ok("and if that does not work", s["reasons"] == [["Vibration", "The controller did not come back.", "bad"]] and "--vibration-strength 12 vibration\n" in get("calls") and not s["ready"], s["reasons"])
    os.chmod(R + "/etc/ayaneo-haptics/level", 0o644)
    t.end()
    device({"leds": ("not installed",), "fan": ("not installed",)}, "installed")
    t = Tapper()
    ok("no part, no setting", [d["id"] for d in t.s["dials"]] == ["vibration"], t.s["dials"])

    # battery, chip and fan
    for name, value in (("hwmon3/name", "amdgpu"), ("hwmon3/power1_average", 8213000), ("hwmon3/temp1_input", 47100), ("hwmon4/name", "ayaneo_ec"), ("hwmon4/fan1_input", 1499), ("hwmon4/pwm1", 87), ("hwmon4/pwm1_enable", 1)):
        put("sys/class/hwmon/" + name, f"{value}\n")
    BAT = "sys/class/power_supply/BAT0/"
    for name, value in (("capacity", 50), ("energy_now", 24000000), ("energy_full", 48000000), ("power_now", 12000000), ("charge_behaviour", "[auto] inhibit-charge")):
        put(BAT + name, f"{value}\n")
    time.sleep(1.2)
    ok("measures only while somebody looks", t.s["live"] is None)
    t.tap("at", row="vibration")
    live = t.until(lambda s: s["live"])["live"]
    ok("on battery", live == {"state": "battery", "level": 50, "goal": 100, "minutes": 120, "battery_watts": 12.0, "chip_watts": 8.2, "degrees": 47, "fan_rpm": 1499, "fan_percent": 34}, live)
    os.makedirs(R + "/etc/ayaneo-charge", exist_ok=True)
    put("sys/class/power_supply/ACAD/online", "1")
    for status, limit, more, want in (("Charging", "0", "", ("charging", 100, 120)), ("Charging", "80", "", ("charging", 80, 72)), ("Not charging", "50", "auto [inhibit-charge]", ("held", 100, None)),
                                      ("Full", "0", "", ("full", 100, None)), ("Not charging", "0", "", ("plugged", 100, None))):
        for name, text in (("etc/ayaneo-charge/limit", limit), (BAT + "charge_behaviour", more), (BAT + "status", status)):
            put(name, text)
        t.w.measure()
        ok(f"charger: {want[0]}, limit {limit}", (t.w.live["state"], t.w.live["goal"], t.w.live["minutes"]) == want, t.w.live)
    drop(BAT + "energy_now", "sys/class/hwmon/hwmon4/fan1_input")
    t.w.measure()
    ok("leaves out what the device does not say", t.w.live["minutes"] is None and t.w.live["fan_rpm"] is None and t.w.live["degrees"] == 47, t.w.live)
    t.end()


# --- find a problem --------------------------------------------------------------------------------------------------
def doctor():
    device(default="installed")
    t = Tapper()
    s = t.tap("doctor").until(lambda s: s["report"] and not s["report"]["busy"])
    ok("what the doctor says, the problem first", s["report"]["title"] == "1 problem found" and s["report"]["lines"] == [
        ["problem", "Fan", "Runs at 100 %: far too fast", "Choose Set up again"], ["note", "Battery", "Charge limit is 80 %", ""], ["ok", "Package", "Version 3.0", ""]], s["report"])
    ok("and offers to do what it advises", s["report"]["again"] is True)
    s = t.tap("save").until(lambda s: s["report"]["saved"])
    ok("saves the report", "ayaneo-report.txt" in s["report"]["saved"] and len(s["report"]["lines"]) == 3, s["report"]["saved"])
    t.end()
    put("animation", "0\n")
    t = Tapper()
    ok("no animations if the desktop has none", t.s["still"] is True)
    t.end()


# --- the whole program, with a robot in place of qml6 ------------------------------------------------------------------
ROBOT = """#!/usr/bin/env python3
import json, os, sys, time
d = sys.argv[-1]
def tap(**order):
    with open(d + "/in", "w") as f: f.write(json.dumps(order) + "\\n")
def until(true):
    for _ in range(500):
        s = json.load(open(d + "/state.json"))
        if true(s): return s
        time.sleep(0.02)
secret = open(os.environ["AYA_TEST_ROOT"] + "/password").read().strip()
with open(os.environ["AYA_TEST_ROOT"] + "/robot", "a") as f:
    print(oct(os.stat(d).st_mode)[-3:], oct(os.stat(d + "/in").st_mode)[-3:], os.environ["QML_XHR_ALLOW_FILE_READ"], sys.argv[1].rpartition("/")[2], file=f)
"""
WINDOW = [sys.executable, "-I", PKG + "/src/window.py"]


def robot(text):
    with open(BIN + "/qml6", "w") as f:
        f.write(ROBOT + text)
    os.chmod(BIN + "/qml6", 0o755)
    drop("robot")


def program():
    device()
    plan({i: "ok" for i in IDS}, before="sleep 0.5")
    robot("tap(do='hello'); until(lambda s: s['kind'] == 'fresh'); tap(do='setup'); until(lambda s: s['ask']); tap(do='password', text=secret); until(lambda s: s['kind'] == 'done')\n")
    p = subprocess.run(WINDOW, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60)
    ok("from start to end", p.returncode == 0 and "install.sh --no-questions" in get("calls") and p.stdout == b"", p.returncode, p.stdout.decode())
    ok("the folder is for you only", get("robot") == "700 600 1 window.qml\n", get("robot"))
    ok("and gone afterwards", os.listdir(T + "/xdg") == [], os.listdir(T + "/xdg"))
    ok("the password is nowhere", clean())
    device()
    put("plan", "echo '== controller: about'; sleep 1.5; echo '   ok'; echo '== Summary (install)'; echo 'controller  ok'; echo 'Log: x'\n")
    robot("tap(do='hello'); s = until(lambda s: s['kind'] != 'looking')\nif s['kind'] == 'fresh':\n    tap(do='setup'); until(lambda s: s['ask']); tap(do='password', text=secret); until(lambda s: s['working']); os.abort()\nuntil(lambda s: s['kind'] == 'done')\n")
    p = subprocess.run(WINDOW, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60)
    ok("the window crashes during the work: comes back, and the work goes on", p.returncode == 0 and get("robot").count("\n") == 2 and "cleaned up" not in get("calls"), p.returncode, get("robot"), p.stdout.decode())
    device()
    put("plan", "echo '== controller: about'; sleep 30\n")
    robot("tap(do='hello'); until(lambda s: s['kind'] == 'fresh'); tap(do='setup'); until(lambda s: s['ask']); tap(do='password', text=secret); until(lambda s: s['working'] and s['text'].startswith('Buttons')); open(os.environ['AYA_TEST_ROOT'] + '/busy', 'w'); time.sleep(60)\n")
    p = subprocess.Popen(WINDOW)
    while not os.path.exists(R + "/busy"):
        time.sleep(0.05)
    p.send_signal(signal.SIGTERM)
    ok("the session ends during the work: stops in order", p.wait(20) == 0 and "cleaned up" in get("calls") and os.listdir(T + "/xdg") == [], p.returncode, get("calls"))
    robot("sys.exit(1)\n")
    p = subprocess.run(WINDOW, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60)
    ok("the window does not open: says so", p.returncode == 1 and b"did not open" in p.stdout, p.returncode, p.stdout)
    os.unlink(BIN + "/qml6")
    p = subprocess.run(WINDOW, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60, env=dict(os.environ, PATH=BIN + ":/usr/bin:/bin") if not shutil.which("qml6") else dict(os.environ, PATH=BIN))
    ok("no qml6 at all: says so", p.returncode == 1 and b"qml6" in p.stdout, p.returncode, p.stdout)


globals()[sys.argv[1]]()
print(f"{good} ok, {bad} failed")
sys.exit(bad > 0)
