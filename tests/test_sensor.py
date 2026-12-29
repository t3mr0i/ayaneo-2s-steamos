#!/usr/bin/python3
"""Checks src/drivers/ayaneo-bmi323.c against a fake chip, outside the kernel. Needs gcc.   python3 tests/test_sensor.py"""
import ctypes
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
failed = 0


def check(name, got, want):
    global failed
    failed += got != want
    print("ok   " if got == want else "FAIL ", name, "" if got == want else f"{got} wanted {want}")


with tempfile.TemporaryDirectory() as d:
    os.mkdir(d + "/linux")
    for name in ("acpi", "delay", "i2c", "ktime", "module", "regmap"):  # all of it comes from mock_kernel.h
        open(f"{d}/linux/{name}.h", "w").close()
    subprocess.check_call(["gcc", "-O1", "-Wall", "-Werror", "-Wno-unused-const-variable", "-fsanitize=undefined", "-fno-sanitize-recover", "-fPIC", "-shared", "-I", d, "-include", HERE + "/mock_kernel.h",
                           "-o", d + "/sensor.so", HERE + "/../src/drivers/ayaneo-bmi323.c"])
    chip = ctypes.CDLL(d + "/sensor.so")

var = lambda name: ctypes.c_int.in_dll(chip, name)
regs = (ctypes.c_uint16 * 128).in_dll(chip, "g_regs")


def start(chip_id, broken=0):
    for name in ("g_asked", "g_written", "g_core"):
        var(name).value = 0
    var("g_broken").value = broken
    regs[0] = chip_id
    return chip.mock_start()


def read(reg, size=2):
    out = (ctypes.c_uint8 * size)()
    r = chip.mock_read(reg, out, size)
    return r if r else int.from_bytes(bytes(out[:2]), "little")


check("a BMI260 is refused", start(0x0027), -19)
check("without writing to it", (var("g_written").value, var("g_core").value), (0, 0))
check("no answer is refused", start(0x0043, broken=99), -5)
check("a BMI323 is accepted, even if the first transfer fails", start(0x1043, broken=1), 0)
check("Linux' own driver takes over", var("g_core").value, 1)
regs[1:9] = [0, 0x20, 11, 22, 33, 44, 55, 66]
var("g_us").value, var("g_asked").value = 100000, 0
check("all six values", [(read(1), read(reg))[1] for reg in range(3, 9)], [11, 22, 33, 44, 55, 66])
check("in one transfer", var("g_asked").value, 1)
regs[3] = 99
var("g_us").value += 3900
check("the answer holds for 4 ms", (read(3), var("g_asked").value), (11, 1))
var("g_us").value += 200
check("then it asks again", (read(3), var("g_asked").value), (99, 2))
regs[3] = 77
chip.mock_write(0x20, 0x1234)
check("a new setting reaches the chip", regs[0x20], 0x1234)
check("and ends the old answer", read(3), 77)
check("other registers are never held back", (read(0x20), read(2), var("g_asked").value), (0x1234, 0x20, 5))
check("the whole buffer fits", read(3, 2048), 77)
check("more does not", read(3, 2050), -22)
var("g_us").value += 10000
var("g_broken").value = 2
check("two disturbed transfers stay unnoticed", read(3), 77)
var("g_us").value += 10000
var("g_broken").value, var("g_failed").value = 99, 0
check("a chip that is gone does not", (read(3), var("g_failed").value), (-5, 3))
var("g_broken").value, var("g_failed").value = 1, 0
check("the buffer is never read twice", (read(3, 2048), var("g_failed").value), (-5, 1))
print("ALL OK" if not failed else f"{failed} FAILED")
sys.exit(failed > 0)
