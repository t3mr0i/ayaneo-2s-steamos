# shellcheck shell=bash
# Fan curve. HHD brings the curve engine, this sets a quieter one than the firmware's and hands the fan back before sleep:
# the kernel driver leaves manual mode on when the device suspends, so the fan would stay at its last speed.
FAN=tdp.qam.fan
# GPU temperature in degrees C : fan in percent. HHD moves smoothly between these points and never goes below the first one.
FAN_CURVE="40:20 45:24 50:30 55:36 60:44 65:54 70:66 80:85 90:100"
fan_about() { echo "quieter fan curve, handed back to the firmware before sleep"; }
fan_check() {
  need_hhd
  grep -qsx ayaneo_ec "$T"/sys/class/hwmon/hwmon*/name || die "the kernel driver ayaneo_ec for the fan is missing"
  [ -n "$(hget $FAN.mode)" ] || die "HHD offers no fan curve here"
}
fan_state() { [ "$(hget $FAN.mode)" = manual_edge ] && [ "$(hget $FAN.manual_edge.st50)" = 30 ] && echo installed || echo "not installed"; }
fan_is_manual() { [ "$(hget $FAN.mode)" = manual_edge ]; }
fan_install() {
  local p a=''
  for p in $FAN_CURVE; do a="$a $FAN.manual_edge.st${p%:*}=${p#*:}"; done
  # shellcheck disable=SC2086
  hset $a $FAN.mode=manual_edge
  wait_for 5 fan_is_manual || die "HHD did not accept the fan curve"
  put /etc/ayaneo-fan/sleep.sh 755 <"$HERE/src/fan-sleep.sh"
  put /etc/systemd/system/ayaneo-fan-sleep.service <"$HERE/src/ayaneo-fan-sleep.service"
  { systemctl daemon-reload && systemctl enable ayaneo-fan-sleep.service; } || die "could not enable the sleep helper"
  info "curve active (GPU temperature:fan percent): $FAN_CURVE"
}
fan_remove() {
  systemctl disable ayaneo-fan-sleep.service 2>/dev/null
  rm -f "$T/etc/systemd/system/ayaneo-fan-sleep.service" "$T/etc/ayaneo-fan/sleep.sh"
  rmdir "$T/etc/ayaneo-fan" 2>/dev/null; systemctl daemon-reload
  [ -z "$HHDCTL" ] || hset $FAN.mode=disabled
  info "the firmware controls the fan again"
}
