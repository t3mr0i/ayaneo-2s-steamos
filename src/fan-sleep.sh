#!/bin/bash
# Called by ayaneo-fan-sleep.service: "before" hands the fan to the firmware, "after" gives it back to HHD's curve.
# The kernel driver ayaneo_ec does this itself for hibernation, but not for normal suspend. HHD only writes a speed when
# it changes, so the last one has to be put back as well.
SYS=${AYA_TEST_ROOT:-}/sys/class/hwmon KEEP=${AYA_TEST_ROOT:-}/run/ayaneo-fan-speed
for d in "$SYS"/hwmon*; do [ "$(cat "$d/name" 2>/dev/null)" = ayaneo_ec ] && break; d=''; done
[ -n "${d:-}" ] || exit 0
case ${1:-} in
  before) if [ "$(cat "$d/pwm1_enable")" = 1 ]; then cat "$d/pwm1" >"$KEEP"; echo 2 >"$d/pwm1_enable"; fi ;;
  after) if [ -s "$KEEP" ]; then echo 1 >"$d/pwm1_enable"; cat "$KEEP" >"$d/pwm1"; : >"$KEEP"; fi ;;
esac
