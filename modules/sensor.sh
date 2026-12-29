# shellcheck shell=bash
# Motion sensor. The firmware of the 2S calls it BMI0160, whatever it is. Three of them are known in this place:
#   BMI260  in the 2S. Two of SteamOS' drivers claim the name. If the one for the BMI160 gets there first, all values stay 0
#   BMI323  in the SuiPlay0X1. SteamOS has a driver, but not under this name. src/drivers/ayaneo-bmi323.c connects the two
#   none that answers. InputPlumber would still ask it thousands of times a second, so it gets no driver at all
SENSOR=/sys/bus/i2c/devices/i2c-BMI0160:00 SENSOR_CONF=/etc/modprobe.d/ayaneo-silent-sensor.conf
sensor_about() { echo "motion control with the right driver for the sensor"; }
sensor_check() { return 0; }
sensor_values() { local d f; d=$(compgen -G "$T$SENSOR/iio:device*" | head -1); [ -n "$d" ] && for f in accel_x accel_y accel_z anglvel_x anglvel_y anglvel_z; do cat "$d/in_${f}_raw" || return 1; done 2>/dev/null | xargs; }
# At rest an accelerometer always measures gravity. All six values at 0, five times in a row, means it delivers nothing.
sensor_silent() { local n; for n in 1 2 3 4 5; do [ "$(sensor_values)" = "0 0 0 0 0 0" ] || return 1; sleep "${AYA_TEST_STEP:-0.2}"; done; }
sensor_works() { local v; v=$(sensor_values); [[ $v =~ ^-?[0-9]+( -?[0-9]+){5}$ ]] && ! sensor_silent; }
sensor_kind() { # what an earlier run found out. "old": version 2.0.0 did not know the BMI323 and gave up on it
  [ -e "$T$SENSOR_CONF" ] || { echo new; return; }
  case $(head -1 "$T$SENSOR_CONF") in *"is a BMI260"*) echo bmi260 ;; *"is a BMI323"*) echo bmi323 ;; *"none of the known"*) echo none ;; *) echo old ;; esac
}
sensor_state() {
  case $(sensor_kind) in
    bmi260 | none) echo installed ;;
    bmi323) if ! driver_built "$T$DRV/ayaneo-bmi323.ko"; then echo "driver missing"; elif grep -qsx ayaneo-bmi323 "$T$BASE/wanted" && driver_fits "$T$DRV/ayaneo-bmi323.ko"; then echo installed; else echo outdated; fi ;;
    old) echo outdated ;;
    new) if sensor_silent; then echo "not installed"; else echo "not needed"; fi ;;
  esac
}
sensor_note() { # TEXT DRIVER...: which drivers stay away, and why
  local d; { echo "# AYANEO 2S: $1"; shift; for d in "$@"; do echo "blacklist $d"; done; } | put $SENSOR_CONF
}
sensor_reaches_steam() { busctl get-property "$IP_BUS" "$IP_OBJ" org.shadowblip.Input.CompositeDevice Capabilities 2>/dev/null | grep -q Gyro; }
sensor_to_steam() {
  if ! systemctl is-active -q inputplumber.service; then info "for motion control in games, install the module controller as well"; return 0; fi
  # A restart takes the controller away for seconds. A repair runs in the background, and somebody could be playing
  wait_for 5 sensor_reaches_steam || [ "$MODE" = repair ] || ip_restart
  if wait_for 5 sensor_reaches_steam; then info "Steam gets its values"; else info "Steam does not get its values yet. Restart the device, then run ./ayaneo-doctor"; fi
  vibration_loaded || info "install the module vibration as well, it also brings motion to the scale of a Steam Deck"
}
sensor_install() {
  local kind old=; kind=$(sensor_kind)
  case $kind in
    bmi260) info "works, with the driver for the BMI260"; return 0 ;;
    none) info "stays off, it answered none of the known drivers. To look again: --uninstall sensor, restart, install"; return 0 ;;
    new) sensor_silent || { info "the motion sensor delivers values or has no driver, nothing to do"; return 0; }
      modprobe -r bmi160_i2c bmi270_i2c; modprobe bmi270_i2c
      if wait_for 5 sensor_works; then
        sensor_note "the motion sensor is a BMI260, this driver does not understand it" bmi160_i2c
        info "the motion sensor works, with the driver for the BMI260"; sensor_to_steam; return 0
      fi ;;
  esac
  modprobe -r bmi160_i2c bmi270_i2c
  ! driver_loaded ayaneo-bmi323 || driver_fits "$T$DRV/ayaneo-bmi323.ko" || old=1   # stays loaded, taking a driver out can crash the kernel
  driver ayaneo-bmi323; driver_load ayaneo-bmi323 || exit 1
  if wait_for 5 sensor_works; then
    sensor_note "the motion sensor is a BMI323. ayaneo-drivers.service loads the driver for it" bmi160_i2c bmi270_i2c
    info "the motion sensor works, with the driver for the BMI323"; sensor_to_steam
    [ -z "$old" ] || info "its new driver starts with the next restart"
  elif [ "$kind" = bmi323 ]; then   # it has answered before, so nothing is taken back. The driver asks for it only once, when it is loaded
    [ "$MODE" != repair ] || { info "the motion sensor does not answer right now, the next start asks it again"; return 0; }
    die "the motion sensor does not answer right now. Switch the device off and on again"
  else
    driver_forget ayaneo-bmi323
    sensor_note "the motion sensor answers none of the known drivers. Without one nothing keeps asking it" bmi160_i2c bmi270_i2c
    info "the sensor answers none of the known drivers, so there is no motion control. It is switched off to save power"
  fi
}
sensor_remove() {
  [ -e "$T$SENSOR_CONF" ] || return 0
  rm -f "$T/etc/modprobe.d/ayaneo-silent-sensor.conf"
  ! grep -qsx ayaneo-bmi323 "$T$BASE/wanted" || driver_forget ayaneo-bmi323
  modprobe bmi160_i2c || info "the driver returns with the next restart"; return 0
}
