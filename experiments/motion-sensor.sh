#!/bin/bash
# EXPERIMENT, did not work on the device this was written on. Undoes itself if the sensor stays silent.
# The firmware calls the motion sensor BMI0160. Two kernel drivers claim that name: bmi160_i2c and bmi270_i2c (for the
# BMI260 that is probably built in). This keeps the first one away and lets the second one try alone.
#   bash experiments/motion-sensor.sh --check    look only
#   sudo bash experiments/motion-sensor.sh       try it
#   sudo bash experiments/motion-sensor.sh --undo
set -uo pipefail
MODE=${1:-run} ID=i2c-BMI0160:00 CONF=/etc/modprobe.d/ayaneo-motion-sensor.conf
DRV=/sys/bus/i2c/drivers DEV=/sys/bus/i2c/devices/$ID
die() { echo "STOPPED: $*"; exit 1; }
driver() { local l; l=$(readlink "$DEV/driver" 2>/dev/null) && basename "$l" || echo none; }
values() { local d a; for d in "$DEV"/iio:device*; do [ -e "$d/name" ] || return 1; for a in accel_x accel_y accel_z anglvel_x anglvel_y anglvel_z; do cat "$d/in_${a}_raw" 2>/dev/null || echo missing; done | xargs; return 0; done; }
# At rest an accelerometer always measures gravity. All three axes at 0 means it delivers nothing.
alive() { local x y z _; read -r x y z _ <<<"$(values)"; [[ $x$y$z =~ ^[-0-9]+$ ]] && [ "$x$y$z" != 000 ]; }
switch_to() {
  local old; old=$(driver); [ "$old" = "$1" ] && return 0
  [ "$old" = none ] || echo "$ID" >"$DRV/$old/unbind" || return 1
  modprobe "$1" || return 1; sleep 1
  [ "$(driver)" = "$1" ] || echo "$ID" >"$DRV/$1/bind" || return 1
  sleep 1; [ "$(driver)" = "$1" ]
}
undo() { rm -f /etc/modprobe.d/ayaneo-motion-sensor.conf; switch_to bmi160_i2c && echo "back to bmi160_i2c" || echo "the old driver returns after a restart"; }

[ "$(cat /sys/class/dmi/id/product_name)" = "AYANEO 2S" ] || die "not an AYANEO 2S"
[ -e "$DEV" ] || die "sensor $ID not found"
echo "driver $(driver), values $(values || echo none)"
if alive; then echo "The sensor already works, nothing to do."; exit 0; fi
[ "$MODE" = --check ] && exit 0
[ "$EUID" = 0 ] || die "please run with sudo"
[ "$MODE" = --undo ] && { undo; exit 0; }
printf '# AYANEO 2S: the firmware calls the BMI260 BMI0160\nblacklist bmi160_i2c\n' >"$CONF"
switch_to bmi270_i2c || { undo; die "the sensor does not answer the other driver either"; }
echo "driver $(driver), values $(values)"
alive || { undo; die "the sensor still delivers only zeros"; }
echo "It works. Undo with --undo."
