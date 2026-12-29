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
    for name in ("g_asked", "g_written", "g_core", "g_warned"):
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


def later(us, broken=0):
    var("g_us").value += us
    var("g_broken").value, var("g_failed").value = broken, 0


six = lambda: [read(reg) for reg in range(3, 9)]
regs[1:9] = [0, 0x20, 11, 22, 33, 44, 55, 66]
later(10000, broken=2)
check("two disturbed transfers stay unnoticed", six(), [11, 22, 33, 44, 55, 66])
check("the whole buffer is never read twice", (later(0, broken=1), read(3, 2048), var("g_failed").value)[1:], (-5, 1))
later(10000, broken=2)
chip.mock_write(0x21, 0x4321)
check("a setting gets through two disturbed transfers", (regs[0x21], var("g_failed").value), (0x4321, 2))
check("the one register that counts up by itself is never written twice", (later(0, broken=1), chip.mock_write(0x42, 1) < 0, var("g_failed").value)[1:], (True, 1))

# InputPlumber never asks a sensor again that has answered with an error once
later(10000, broken=3)
check("a longer disturbance: held still instead of an error", (read(1), six()), (0, [11, 22, 33, 0, 0, 0]))
check("said once in the kernel's log", var("g_warned").value, 1)
regs[3], regs[6] = 12, 45
later(10000)
check("and it goes on by itself", six(), [12, 22, 33, 45, 55, 66])
later(10000, broken=1 << 30)
start_us, answers = var("g_us").value, []
while var("g_us").value - start_us < 10 * 60e6 and not (answers and answers[-1] < 0):
    answers.append((read(1), read(6), read(3))[2])
    var("g_us").value += 2500
check("a chip that is gone for good is reported after about a minute", (set(answers[:-1]), answers[-1], 50 < (var("g_us").value - start_us) / 1e6 < 70), ({12}, -5, True))
check("without filling the log until then", var("g_failed").value < 250, True)
later(10000)
check("and is welcome back even then", six(), [12, 22, 33, 45, 55, 66])

# The core turns every flag in the error register into an error, for InputPlumber the last one it wants to see
for flag, what in (0x0004, "feature engine overloaded"), (0x0010, "feature engine restarted"), (0x0100, "parity"), (0x0800, "wrong address"):
    regs[1] = flag
    later(10000)
    check(f"a flag that is gone after one look stays unnoticed: {what}", (read(1), read(3)), (0, 12))
for flag, what in (0x0001, "out of order"), (0x0020, "acceleration set wrong"), (0x0040, "rotation set wrong"):
    regs[1] = flag | 0x0900
    later(10000)
    check(f"one that lasts does not: {what}", read(1), flag)
print("ALL OK" if not failed else f"{failed} FAILED")
sys.exit(failed > 0)
