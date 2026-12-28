#!/usr/bin/python3
"""Checks src/haptics.c against a fake driver. Needs gcc on x86_64 Linux, no controller.   python3 tests/test_haptics.py"""
import array
import ctypes
import fcntl
import os
import subprocess
import sys
import tempfile
import termios

HERE = os.path.dirname(os.path.abspath(__file__))
if "AYA_DIR" not in os.environ:
    with tempfile.TemporaryDirectory() as d:
        so = d + "/haptics.so"
        subprocess.check_call(["gcc", "-O2", "-Wall", "-Werror", "-fPIC", "-shared", "-nostdlib", "-fno-builtin", f'-DCONF="{d}/level"',
                               "-o", so, HERE + "/../src/haptics.c", HERE + "/mock_syscall.c"])
        sys.exit(subprocess.call([sys.executable, __file__], env={**os.environ, "AYA_DIR": d, "LD_PRELOAD": so}))


class Effect(ctypes.Structure):  # struct ff_effect with the rumble variant
    _fields_ = [("type", ctypes.c_uint16), ("id", ctypes.c_int16), ("direction", ctypes.c_uint16), ("button", ctypes.c_uint16),
                ("interval", ctypes.c_uint16), ("length", ctypes.c_uint16), ("delay", ctypes.c_uint16), ("pad", ctypes.c_uint16),
                ("strong", ctypes.c_uint16), ("weak", ctypes.c_uint16), ("rest", ctypes.c_char * 28)]


assert ctypes.sizeof(Effect) == 48
CONF = os.environ["AYA_DIR"] + "/level"
lib = ctypes.CDLL(None, use_errno=True)
lib.ioctl.argtypes = [ctypes.c_int, ctypes.c_ulong, ctypes.c_void_p]
count, error = ctypes.c_int.in_dll(lib, "g_count"), ctypes.c_int.in_dll(lib, "g_error")
kind, gain = (ctypes.c_int * 64).in_dll(lib, "g_kind"), (ctypes.c_int * 64).in_dll(lib, "g_gain")
effect = ((ctypes.c_uint16 * 24) * 64).in_dll(lib, "g_effect")
failed = 0


def level(text):
    with open(CONF, "w") as f:
        f.write(text)


def check(name, got, **want):
    global failed
    good = all(got[k] == v for k, v in want.items())
    failed += not good
    print("ok   " if good else "FAIL ", name, "" if good else f"{got} wanted {want}")


def send(strong, weak, length=60000, interval=0, id=5, fd=77):
    count.value = 0
    x = Effect(0x50, id, 0, 0, interval, length, 0, 0, int(strong * 65535), int(weak * 65535))
    r = lib.ioctl(fd, 0x40304580, ctypes.addressof(x))
    err = ctypes.get_errno()
    out = [effect[i] for i in range(count.value) if kind[i] == 1][-1]
    return dict(r=r, err=err, id=x.id, A=round(out[8] / 655.35), B=round(out[9] / 655.35), ms=out[5],
                gain=[round(gain[i] / 655.35) for i in range(count.value) if kind[i] == 2],
                caller_untouched=(x.strong, x.length) == (int(strong * 65535), length))


level("25 40 100 0 100\n")
check("new effect, silent", send(0, 0, 50, id=-1), id=5, A=0, B=0, gain=[100], ms=50, caller_untouched=True)
check("full rumble", send(1, 1), A=25, B=40, gain=[], ms=60000, caller_untouched=True)
check("strong only", send(1, 0), A=25, B=31)
check("weak only", send(0, 1), A=0, B=40)
check("light 10 %", send(.1, .1), A=19, B=20)
check("below 2 %", send(.01, .01), A=0, B=0)
check("tick", send(.16, 0, 50, 25), A=56, B=0, ms=20)
check("click", send(0, .5, 150, 25), A=0, B=100, ms=20)
check("other controller", send(1, 1, fd=78), A=100, B=100, gain=[], ms=60000)
level("3 5 30 0 100")
check("strength 5, full rumble", send(1, 1), A=3, B=5)
check("strength 5, light rumble", send(.1, .1), A=3, B=5)
check("strength 5, tick", send(.16, 0, 50, 25), A=16, B=0, ms=20)
check("strength 5, click", send(0, .5, 150, 25), A=0, B=30, ms=20)
level("0 0 1 0 0")
check("off", send(1, 1), A=0, B=0, gain=[0])
check("off, click", send(0, 1, 150, 25), A=0, gain=[])
level("30 30 100 60 100")
check("side mix", send(0, 1), A=25, B=30)
level("0 0 0 0 19")
check("gain only", send(1, 1), A=100, B=100, gain=[19])
for text in ("", "nonsense", "1 2 3", "25 40 900 0 100"):
    level(text)
    check(f"broken setting {text!r} passes through", send(1, 1), A=100, B=100, gain=[])
os.unlink(CONF)
check("missing setting passes through", send(1, 1), A=100, B=100, gain=[])
level("25 40 100 0 100")
error.value = 19
check("driver errors reach the caller", send(1, 1), r=-1, err=19)
error.value = 0
r, w = os.pipe()
os.write(w, b"abc")
n = array.array("i", [0])
fcntl.ioctl(r, termios.FIONREAD, n)
check("other ioctls work", dict(n=n[0]), n=3)
print("ALL OK" if not failed else f"{failed} FAILED")
sys.exit(failed > 0)
