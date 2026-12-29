# shellcheck shell=bash
# Motion sensor. The firmware calls it BMI0160, and two of SteamOS' drivers claim that name. InputPlumber expects a BMI260. If the
# driver for the BMI160 gets there first, all values stay 0 and motion control does nothing. This tries the other driver.
# If that one gets nothing either, the sensor is dead. InputPlumber would still ask it thousands of times a second, so both go.
SENSOR=/sys/bus/i2c/devices/i2c-BMI0160:00 SENSOR_CONF=/etc/modprobe.d/ayaneo-silent-sensor.conf
sensor_about() { echo "motion sensor with the right driver, or none if it is dead"; }
sensor_check() { return 0; }
sensor_values() { local d f; d=$(compgen -G "$T$SENSOR/iio:device*" | head -1); [ -n "$d" ] && for f in accel_x accel_y accel_z anglvel_x anglvel_y anglvel_z; do cat "$d/in_${f}_raw" || return 1; done 2>/dev/null | xargs; }
# At rest an accelerometer always measures gravity. All six values at 0, five times in a row, means it delivers nothing.
sensor_silent() { local n; for n in 1 2 3 4 5; do [ "$(sensor_values)" = "0 0 0 0 0 0" ] || return 1; sleep "${AYA_TEST_STEP:-0.2}"; done; }
sensor_works() { local v; v=$(sensor_values); [[ $v =~ ^-?[0-9]+( -?[0-9]+){5}$ ]] && ! sensor_silent; }
sensor_dead() { grep -qs '^blacklist bmi270_i2c' "$T$SENSOR_CONF"; }
sensor_state() { if [ -e "$T$SENSOR_CONF" ]; then echo installed; elif sensor_silent; then echo "not installed"; else echo "not needed"; fi; }
sensor_install() {
  if sensor_dead; then info "stays off, it gave no values with either driver. After a repair: --uninstall sensor, restart, install again"; return 0; fi
  [ -e "$T$SENSOR_CONF" ] || sensor_silent || { info "the motion sensor delivers values or has no driver, nothing to do"; return 0; }
  modprobe -r bmi160_i2c bmi270_i2c; modprobe bmi270_i2c
  if wait_for 5 sensor_works; then
    printf '# AYANEO 2S: the motion sensor is a BMI260, this driver does not understand it\nblacklist bmi160_i2c\n' | put $SENSOR_CONF
    info "the motion sensor works, with the driver for the BMI260"
  else
    printf '# AYANEO 2S: the motion sensor answers only zeros. Without a driver nothing keeps asking it.\nblacklist bmi160_i2c\nblacklist bmi270_i2c\n' | put $SENSOR_CONF
    modprobe -r bmi270_i2c || info "the driver goes with the next restart"
    info "the sensor answers neither driver, so motion control cannot work on this device. It is switched off to save power"
  fi
}
sensor_remove() {
  [ -e "$T$SENSOR_CONF" ] || return 0
  rm -f "$T/etc/modprobe.d/ayaneo-silent-sensor.conf"
  modprobe bmi160_i2c || info "the driver returns with the next restart"; return 0
}
