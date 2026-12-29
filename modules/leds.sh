# shellcheck shell=bash
# Joystick lights. Without a driver the firmware lets them breathe all night while the device sleeps.
LED=/sys/class/leds/ayaneo:rgb:joystick_rings
leds_about() { echo "driver for the joystick lights, dark while the device sleeps"; }
leds_check() { :; }
leds_state() {
  if [ ! -e "$T/etc/udev/rules.d/90-ayaneo-led-standby.rules" ]; then echo "not installed"
  elif [ ! -e "$T$LED/suspend_mode" ]; then echo "driver missing"
  elif grep -qsx ayaneo-platform "$T$BASE/wanted"; then echo installed; else echo outdated; fi
}
leds_install() {
  driver ayaneo-platform; driver_load ayaneo-platform || exit 1
  wait_for 5 test -e "$T$LED/suspend_mode" || die "the LED driver shows no joystick lights"
  put /etc/udev/rules.d/90-ayaneo-led-standby.rules <<'R'
# AYANEO 2S: joystick lights off while the device sleeps
ACTION=="add|change", KERNEL=="ayaneo:rgb:joystick_rings", SUBSYSTEM=="leds", ATTR{suspend_mode}="off"
R
  udevadm control --reload; udevadm trigger --action=change "$LED"; udevadm settle -t 5
  grep -q '\[off\]' "$T$LED/suspend_mode" || die "the driver did not take over the sleep setting"
  info "lights while sleeping: off"
}
leds_remove() {
  rm -f "$T/etc/udev/rules.d/90-ayaneo-led-standby.rules"; udevadm control --reload
  driver_forget ayaneo-platform
  info "the driver stays loaded until you restart. Do not unload it by hand, that can crash the kernel."
}
