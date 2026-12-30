# shellcheck shell=bash
# Buttons. SteamOS itself uses InputPlumber for handheld controllers, and Steam then sees a Steam Deck controller, with Deck layouts
# and extra buttons. Setups with Handheld Daemon usually switch InputPlumber off. This gives the controller back to it.
CO=controllers.handheld.controller_mode.mode
CO_KEYS="$CO shortcuts.controller.xbox_b shortcuts.controller.xbox_y shortcuts.controller.allow_select hhd.settings.powerbuttond"
controller_about() { echo "controller through InputPlumber, so Steam sees a Steam Deck"; }
controller_check() {
  [ -x "$T/usr/bin/inputplumber" ] || die "InputPlumber is not installed"
  grep -qs 'product_name: AYANEO 2S' "$T/usr/share/inputplumber/devices/50-ayaneo_2s.yaml" || die "this InputPlumber version does not know the 2S"
}
HIDE=/etc/udev/rules.d/72-ayaneo-hide-pad.rules MOTION=/etc/udev/rules.d/81-ayaneo-motion-sensor.rules AGAIN=/etc/systemd/system/inputplumber.service.d/ayaneo-restart.conf
IP_SHARE=/usr/share/inputplumber IP_ETC=/etc/inputplumber
hhd_has_pad() { hhd_runs && [ "$(hget $CO)" != disabled ]; }
controller_active() { systemctl is-active -q inputplumber.service && ! hhd_has_pad; }
controller_state() {
  if ! controller_active; then echo "not installed"
  elif controller_rule | cmp -s - "$T$HIDE" && controller_motion | cmp -s - "$T$MOTION" && controller_again | cmp -s - "$T$AGAIN" && controller_table_same; then echo installed; else echo outdated; fi
}
# The SuiPlay0X1 is nearly the same device and can run the firmware of the 2S. Its four extra buttons then send F21 to F24, and its
# motion sensor is a BMI323. InputPlumber's profile for the 2S lets neither through. This makes a copy that takes both devices, from
# the profile of the installed version, so that nothing else in it gets old. InputPlumber takes the first profile that fits, by file name.
# Which key is which: Handheld Daemon's table for "Ayaneo 2S BIOS installed on Suiplay".
controller_profile() {
  awk '
    /^capability_map_id: aya4$/ { print "capability_map_id: ayaneo-2s-steamos"; next }
    /name: "[{]i2c-BMI0160:00,bmi260[}]"/ { sub(/bmi260/, "bmi260,bmi323-imu") }
    { print }
    /^ *- Keyboard:KeyF18$/ { for (n = 21; n <= 24; n++) { l = $0; sub(/F18/, "F" n, l); print l } }
  ' "$T$IP_SHARE/devices/50-ayaneo_2s.yaml"
}
controller_map() {
  awk '
    function button(what, key, target) {
      print "  - name: " what ", SuiPlay0X1\n    source_events:\n      - keyboard: Key" key "\n    target_event:\n      gamepad:\n        button: " target
    }
    /^id: aya4$/ { print "id: ayaneo-2s-steamos"; next }
    /^mapping:$/ { print; button("LC", "F21", "LeftTop"); button("RC", "F22", "RightTop"); button("Equals", "F23", "QuickAccess"); button("Sui", "F24", "Guide"); next }
    { print }
  ' "$T$IP_SHARE/capability_maps/ayaneo_type4.yaml"
}
controller_table_fits() { # does this InputPlumber version still have the places where the additions go?
  [ "$(controller_profile 2>/dev/null | grep -cE 'KeyF2[1-4]$|bmi260,bmi323-imu|^capability_map_id: ayaneo-2s-steamos$')" = 6 ] &&
    [ "$(controller_map 2>/dev/null | grep -cE 'KeyF2[1-4]$|^id: ayaneo-2s-steamos$')" = 5 ]
}
controller_table_there() { [ -e "$T$IP_ETC/devices.d/49-ayaneo-2s-steamos.yaml" ] || [ -e "$T$IP_ETC/capability_maps.d/ayaneo-2s-steamos.yaml" ]; }
controller_table_same() {
  if controller_table_fits; then
    controller_profile | cmp -s - "$T$IP_ETC/devices.d/49-ayaneo-2s-steamos.yaml" && controller_map | cmp -s - "$T$IP_ETC/capability_maps.d/ayaneo-2s-steamos.yaml"
  else ! controller_table_there; fi
}
controller_table_clear() {
  rm -f "$T/etc/inputplumber/devices.d/49-ayaneo-2s-steamos.yaml" "$T/etc/inputplumber/capability_maps.d/ayaneo-2s-steamos.yaml"
  rmdir "$T/etc/inputplumber/devices.d" "$T/etc/inputplumber/capability_maps.d" "$T/etc/inputplumber" 2>/dev/null; return 0
}
controller_table() {
  controller_table_same && return 0
  if controller_table_fits; then
    controller_map | put $IP_ETC/capability_maps.d/ayaneo-2s-steamos.yaml; controller_profile | put $IP_ETC/devices.d/49-ayaneo-2s-steamos.yaml
  else controller_table_clear; info "this InputPlumber version has a new profile, so it stays as it is"; fi
  info "the controller restarts with its new table of buttons and is gone for a few seconds"
  ip_restart && return 0
  controller_table_clear; ip_restart; die "the controller did not come back with the new table, so the old one is back"
}
# After every sleep the built-in pad comes back under a new number. InputPlumber hides it again, but Steam is faster and
# lists an extra "Xbox 360 Controller". This hides the pad from the first moment, as long as InputPlumber runs.
# The rule may only use the path: after waking the pad appears twice in a row, and when udev gets to the first one, its name
# and numbers are gone already. A rule that asks for them misses, and udev opens the node of the second one to Steam.
controller_rule() {
  cat <<'R'
# AYANEO 2S: Steam should only see InputPlumber's controller, not the built-in Xbox pad behind it
SUBSYSTEM=="input", KERNEL=="event*|js*", DEVPATH=="*/0000:c4:00.3/usb*/*-4/*-4:1.0/input/input*/*", TEST=="/sys/fs/cgroup/system.slice/inputplumber.service", MODE:="0000", GROUP:="root", TAG-="uaccess"
R
}
# A service that turns the desktop along with the device tries out every motion sensor at the start, for half a second. If InputPlumber
# asks in that moment, the sensor is busy, and InputPlumber gives up on it until the next restart. The desktop of a 2S does not turn anyway.
controller_motion() {
  cat <<'R'
# AYANEO 2S: the motion sensor is for InputPlumber alone. iio-sensor-proxy would block it for a moment at the start
ACTION!="remove", SUBSYSTEM=="iio", KERNELS=="i2c-BMI0160:00", ENV{IIO_SENSOR_PROXY_TYPE}="", ENV{SYSTEMD_WANTS}=""
R
}
controller_hide_pad() { controller_rule | put $HIDE; controller_motion | put $MOTION; udevadm control --reload; controller_again | put $AGAIN; systemctl daemon-reload; }
# SteamOS does not start InputPlumber again after a crash. On a device without a keyboard that leaves you with no buttons at all
controller_again() { printf '# AYANEO 2S: if the controller service crashes, it starts again (ayaneo-2s-steamos)\n[Service]\nRestart=on-failure\nRestartSec=1\n'; }
# Virtual Valve controllers: HHD's carry "(HHD)" in their name, InputPlumber's do not.
pads() {
  local f t
  for f in "$T"/sys/class/hidraw/hidraw*/device/uevent; do
    t=$(cat "$f" 2>/dev/null) || continue
    case $t in *:000028DE:*) ;; *) continue ;; esac
    case $t in *'(HHD)'*) [ "$1" = hhd ] && echo "$f" ;; *) [ "$1" = ip ] && echo "$f" ;; esac
  done
  return 0
}
has_pad() { [ -n "$(pads "$1")" ]; }
no_pad() { [ -z "$(pads "$1")" ]; }
controller_give_up() { controller_remove; die "$1, previous state restored"; }
controller_install() {
  local k f
  controller_active && has_pad ip && { controller_hide_pad; controller_table; info "active, the built-in Xbox pad stays hidden after sleep"; return 0; }
  if [ ! -e "$ST/controller-before" ]; then
    : >"$ST/controller-before"
    if hhd_runs; then for k in $CO_KEYS; do echo "$k=$(hget "$k" | tr '[:upper:]' '[:lower:]')"; done >"$ST/controller-before"; fi
    echo "inputplumber=$(systemctl is-enabled inputplumber.service 2>/dev/null)" >>"$ST/controller-before"
  fi
  if hhd_runs; then
    hset shortcuts.controller.xbox_b=disabled shortcuts.controller.xbox_y=disabled shortcuts.controller.allow_select=false hhd.settings.powerbuttond=false
    hset $CO=disabled; [ "$(hget $CO)" = disabled ] || controller_give_up "Handheld Daemon did not accept the setting"
    # From here on a restart must bring up InputPlumber, even if somebody switches the device off while this waits
    systemctl unmask inputplumber.service inputplumber.socket; systemctl daemon-reload; systemctl enable inputplumber.service
    info "Handheld Daemon keeps its controller open for a while, this can take 45 seconds"
    wait_for 45 no_pad hhd || controller_give_up "Handheld Daemon did not release the controller"
  fi
  systemctl unmask inputplumber.service inputplumber.socket; systemctl daemon-reload
  systemctl enable --now inputplumber.service || controller_give_up "InputPlumber does not start"
  wait_for 25 has_pad ip || controller_give_up "InputPlumber created no controller"
  controller_hide_pad; controller_table
  f=$(pads ip | head -1); info "Steam now sees: $(sed -n 's/^HID_NAME=//p' "$f")"
}
controller_remove() {
  local k v had=''
  ! controller_table_there || had=1; controller_table_clear
  rm -f "$T/etc/udev/rules.d/72-ayaneo-hide-pad.rules" "$T/etc/udev/rules.d/81-ayaneo-motion-sensor.rules"; udevadm control --reload
  rm -f "$T/etc/systemd/system/inputplumber.service.d/ayaneo-restart.conf"; rmdir "$T/etc/systemd/system/inputplumber.service.d" 2>/dev/null; systemctl daemon-reload
  udevadm trigger --action=change --subsystem-match=input --property-match=ID_VENDOR_ID=045e
  [ -z "$had" ] || ! systemctl is-active -q inputplumber.service || ip_restart || info "restart the device, then the controller is back"
  [ -e "$ST/controller-before" ] || { info "InputPlumber was in charge before, it stays"; return 0; }
  # Handheld Daemon is still switched off by the module tdp. The old settings wait until that is gone too
  if [ -s "$ST/hhd-before" ] && ! hhd_runs; then info "InputPlumber keeps the controller until the module tdp is removed too"; return 0; fi
  # Only if Handheld Daemon is back to take over. Otherwise nobody would run the controller
  if hhd_runs && [ "$(sed -n 's/^inputplumber=//p' "$ST/controller-before")" = masked ]; then
    systemctl disable --now inputplumber.service; systemctl mask inputplumber.service inputplumber.socket
  fi
  if hhd_runs; then for k in $CO_KEYS; do v=$(sed -n "s/^$k=//p" "$ST/controller-before"); [ -n "$v" ] && hset "$k=$v"; done; fi
  mv "$ST/controller-before" "$ST/controller-before.used"; info "previous controller settings restored"
}
