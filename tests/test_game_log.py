#!/usr/bin/python3
"""Checks tools/game-log.py with made-up readings.   python3 tests/test_game_log.py"""
import contextlib, importlib.util, io, os, struct, tempfile

here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("log", os.path.join(here, "../tools/game-log.py"))
log = importlib.util.module_from_spec(spec)
spec.loader.exec_module(log)
tmp = tempfile.TemporaryDirectory()
path = lambda n: os.path.join(tmp.name, n)


def write(name, data):
    with open(path(name), "wb") as f:
        f.write(data)
    return path(name)


# gpu_metrics v2.1 as in Linux 7.2.15: 8 core clocks from byte 88, throttle status at byte 108, 120 bytes in all
raw = bytearray(120)
struct.pack_into("<HBB", raw, 0, 120, 2, 1)
struct.pack_into("<8H", raw, 88, *range(1000, 1800, 100))
struct.pack_into("<I", raw, 108, 0x20)
assert log.metrics(write("m", raw)) == (1700, 0x20)
raw[2] = 3
assert log.metrics(write("m", raw)) == (0, 0), "an unknown version must not be misread"
assert log.metrics(path("missing")) == (0, 0)
assert log.level(write("clk", b"0: 1000Mhz \n1: 2800Mhz *\n")) == 2800
assert log.level(path("missing")) == 0 and log.number(path("missing")) == 0


def shown(*rows):
    log.FILE = path("log.csv")
    with open(log.FILE, "w") as f:
        f.write(",".join(log.FIELDS) + "\n" + "".join(",".join(map(str, r)) + "\n" for r in rows))
    with contextlib.redirect_stdout(io.StringIO()) as out:
        log.report()
    return out.getvalue()


#        time                   game gpu  mhz   mem   cpu   temp chip bat fan   thr cpu mem io swap free load repaired
calm = ["2026-12-29 18:00:01", 1, 95, 2400, 2800, 4000, 70, 30, 45, 2500, 0, 5, 0, 2, 0, 6000, 3.0, 7]
slow = ["2026-12-29 18:01:07", 1, 97, 800, 2800, 1200, 98, 12, 25, 4800, 20, 5, 40, 2, 120, 300, 260.0, 9]
assert "memory transfers" not in shown(calm, calm) and "none" in shown(calm) and "2026-12-29 18:00" in shown(calm)
text = shown(calm, slow)
for part in ("98 degrees", "260 jobs", "memory 40 %", "120 MB", "only at 800 MHz", "18:01:07", "2 memory transfers"):
    assert part in text, part + " missing in:\n" + text
assert "SSD 2" not in text
assert "No game" in shown()
print("ok    game log")
