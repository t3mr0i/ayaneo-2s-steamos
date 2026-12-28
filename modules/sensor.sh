# shellcheck shell=bash
# Motion sensor. On this 2S it answers only zeros, but InputPlumber still asks it thousands of times a second. This keeps its
# drivers away. A sensor that works is left alone.
SENSOR=/sys/bus/i2c/devices/i2c-BMI0160:00 SENSOR_CONF=/etc/modprobe.d/ayaneo-silent-sensor.conf
sensor_about() { echo "no polling of a motion sensor that only answers zeros"; }
sensor_check() { return 0; }
# At rest an accelerometer always measures gravity. All six values at 0, five times in a row, means it delivers nothing.
sensor_silent() {
  local d n f v
  d=$(compgen -G "$T$SENSOR/iio:device*" | head -1); [ -n "$d" ] || return 1
  for n in 1 2 3 4 5; do
    for f in accel_x accel_y accel_z anglvel_x anglvel_y anglvel_z; do v=$(cat "$d/in_${f}_raw" 2>/dev/null); [ "$v" = 0 ] || return 1; done
    sleep "${AYA_TEST_STEP:-0.2}"
  done
}
sensor_state() { if [ -e "$T$SENSOR_CONF" ]; then echo installed; elif sensor_silent; then echo "not installed"; else echo "not needed"; fi; }
sensor_install() {
  [ -e "$T$SENSOR_CONF" ] || sensor_silent || { info "the motion sensor delivers values or has no driver, nothing to do"; return 0; }
  put $SENSOR_CONF <<'X'
# AYANEO 2S: the motion sensor answers only zeros. Without a driver nothing keeps asking it.
blacklist bmi160_i2c
blacklist bmi270_i2c
X
  if modprobe -r bmi160_i2c bmi270_i2c; then info "the sensor is off"; else info "the sensor is off after the next restart"; fi
}
sensor_remove() {
  [ -e "$T$SENSOR_CONF" ] || return 0
  rm -f "$T/etc/modprobe.d/ayaneo-silent-sensor.conf"
  modprobe bmi160_i2c || info "the driver returns with the next restart"; return 0
}
