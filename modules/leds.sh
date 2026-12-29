# shellcheck shell=bash
# Joystick lights. Without a driver the firmware lets them breathe all night while the device sleeps. And when a charger comes or goes,
# the firmware paints them in its own color. TiPSilva found that on a 2S (https://github.com/TiPSilva/ayaneo-leds) and sets the color
# again two seconds later. src/lights.py does that too, and lets the rings show the battery while it charges.
LED=/sys/class/leds/ayaneo:rgb:joystick_rings LED_RULES=/etc/udev/rules.d/90-ayaneo-led-standby.rules LED_UNIT=/etc/systemd/system/ayaneo-lights.service
leds_rules() {
  cat <<'R'
# AYANEO 2S: joystick lights off while the device sleeps
ACTION=="add|change", KERNEL=="ayaneo:rgb:joystick_rings", SUBSYSTEM=="leds", ATTR{suspend_mode}="off"
# they show the battery while a charger is connected, see /etc/ayaneo-lights/lights.py
ACTION=="change", SUBSYSTEM=="power_supply", KERNEL=="ACAD", RUN+="/usr/bin/systemctl --no-block restart ayaneo-lights.service"
ACTION=="add", KERNEL=="ayaneo:rgb:joystick_rings", SUBSYSTEM=="leds", RUN+="/usr/bin/systemctl --no-block restart ayaneo-lights.service"
R
}
leds_about() { echo "joystick lights show the charge, and are dark while the device sleeps"; }
leds_check() { :; }
leds_state() {
  if [ ! -e "$T$LED_RULES" ]; then echo "not installed"
  elif [ ! -e "$T$LED/suspend_mode" ]; then echo "driver missing"
  elif grep -qsx ayaneo-platform "$T$BASE/wanted" && leds_rules | cmp -s - "$T$LED_RULES" && same ayaneo-lights.service $LED_UNIT && same lights.py /etc/ayaneo-lights/lights.py; then echo installed; else echo outdated; fi
}
leds_install() {
  driver ayaneo-platform; driver_load ayaneo-platform || exit 1
  wait_for 5 test -e "$T$LED/suspend_mode" || die "the LED driver shows no joystick lights"
  put /etc/ayaneo-lights/lights.py <"$HERE/src/lights.py"
  if [ -n "$LIGHTS" ] || [ ! -e "$T/etc/ayaneo-lights/charging" ]; then echo "${LIGHTS:-30}" | put /etc/ayaneo-lights/charging; fi
  [ -e "$T/etc/ayaneo-lights/color" ] || echo "0 0 0 0" | put /etc/ayaneo-lights/color
  yours /etc/ayaneo-lights/charging; yours /etc/ayaneo-lights/color
  put $LED_UNIT <"$HERE/src/ayaneo-lights.service"; systemctl daemon-reload
  leds_rules | put $LED_RULES
  udevadm control --reload; udevadm trigger --action=change "$LED"; udevadm settle -t 5
  grep -q '\[off\]' "$T$LED/suspend_mode" || die "the driver did not take over the sleep setting"
  systemctl restart ayaneo-lights.service || die "the light service does not start"
  info "lights while sleeping: off, while charging: red, yellow or green like the battery"
}
leds_remove() {
  systemctl stop ayaneo-lights.service 2>/dev/null
  rm -f "$T/etc/udev/rules.d/90-ayaneo-led-standby.rules" "$T/etc/systemd/system/ayaneo-lights.service"; udevadm control --reload; systemctl daemon-reload
  rm -f "$T/etc/ayaneo-lights/lights.py" "$T/etc/ayaneo-lights/charging" "$T/etc/ayaneo-lights/color"; rmdir "$T/etc/ayaneo-lights" 2>/dev/null
  driver_forget ayaneo-platform
  info "the driver stays loaded until you restart. Do not unload it by hand, that can crash the kernel."
}
