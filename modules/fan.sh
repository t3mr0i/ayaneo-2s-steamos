# shellcheck shell=bash
# Fan curve, run by a small service of its own through SteamOS' driver ayaneo_ec. Before sleep the firmware gets the fan back,
# because the driver keeps manual mode while the device sleeps.
fan_about() { echo "quieter fan curve, handed back to the firmware before sleep"; }
fan_check() {
  grep -qsx ayaneo_ec "$T"/sys/class/hwmon/hwmon*/name || die "the kernel driver ayaneo_ec for the fan is missing"
  [ "$MODE" != install ] || ! hhd_runs || die "Handheld Daemon still controls the fan. Install the module tdp as well, it takes over from it"
}
fan_unit() { sed "s/@USER/@$U/g" "$HERE/src/ayaneo-fan.service"; }
fan_state() {
  if [ ! -e "$T/etc/ayaneo-fan/fan.py" ]; then if [ -e "$T/etc/ayaneo-fan/sleep.sh" ]; then echo outdated; else echo "not installed"; fi
  elif cmp -s "$HERE/src/fan.py" "$T/etc/ayaneo-fan/fan.py" && fan_unit | cmp -s - "$T/etc/systemd/system/ayaneo-fan.service" &&
    cmp -s "$HERE/src/ayaneo-fan-sleep.service" "$T/etc/systemd/system/ayaneo-fan-sleep.service"; then echo installed
  else echo outdated; fi
}
fan_pwm() { local f; for f in "$T"/sys/class/hwmon/hwmon*/name; do [ "$(cat "$f")" = ayaneo_ec ] && cat "${f%/name}/pwm1_enable"; done; }
fan_ours() { systemctl is-active -q ayaneo-fan.service && [ "$(fan_pwm)" = 1 ]; }
fan_install() {
  put /etc/ayaneo-fan/fan.py <"$HERE/src/fan.py"
  if [ -n "$CURVE" ] || [ ! -e "$T/etc/ayaneo-fan/curve" ]; then
    put /etc/ayaneo-fan/curve <<X
# GPU temperature in degrees C : fan in percent. The fan keeps the speed of a point until the next one.
# At least 20 % everywhere, 30 % by 60 degrees, 55 % by 75 and 85 % by 90. Otherwise the quiet curve runs.
# A change counts at once.
$(sed -n "s/^    \"${CURVE:-quiet}\": \"\(.*\)\",$/\1/p" "$HERE/src/fan.py")
X
  fi
  yours /etc/ayaneo-fan/curve
  fan_unit | put /etc/systemd/system/ayaneo-fan.service
  put /etc/systemd/system/ayaneo-fan-sleep.service <"$HERE/src/ayaneo-fan-sleep.service"
  rm -f "$T/etc/ayaneo-fan/sleep.sh"
  { systemctl daemon-reload && systemctl enable ayaneo-fan.service ayaneo-fan-sleep.service && systemctl restart ayaneo-fan.service; } || die "could not start the fan service"
  wait_for 10 fan_ours || { (fan_remove); die "the new fan curve did not start, so the fan runs as before"; }
  info "active, the curve is in /etc/ayaneo-fan/curve"
}
fan_remove() {
  systemctl disable --now ayaneo-fan.service 2>/dev/null; systemctl disable ayaneo-fan-sleep.service 2>/dev/null
  rm -f "$T/etc/systemd/system/ayaneo-fan.service" "$T/etc/systemd/system/ayaneo-fan-sleep.service"
  rm -f "$T/etc/ayaneo-fan/fan.py" "$T/etc/ayaneo-fan/curve" "$T/etc/ayaneo-fan/sleep.sh"
  rmdir "$T/etc/ayaneo-fan" 2>/dev/null; systemctl daemon-reload
  if [ "$(fan_pwm)" = 1 ]; then die "the fan still runs at a fixed speed. Shut the device down completely now, after that the firmware controls it"; fi
  info "the firmware controls the fan again"
}
