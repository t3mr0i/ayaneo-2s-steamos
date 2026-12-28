# shellcheck shell=bash
# Vibration. InputPlumber passes Steam's fine haptic ticks on as 50 to 150 ms rumble at full strength. src/haptics.c sits
# in front of the driver call inside that one service and turns them into short clicks and softer rumble.
IP_BUS=org.shadowblip.InputPlumber IP_OBJ=/org/shadowblip/InputPlumber/CompositeDevice0 IP_FF=org.shadowblip.Output.ForceFeedback
vibration_about() { echo "finer vibration for the HD motor"; }
vibration_check() {
  [ "$MODE" = check ] || systemctl is-active -q inputplumber.service || die "needs the module controller (InputPlumber is not running)"
  grep -qs 'phys_path: usb-0000:c4:00.3-4/input0' "$T/usr/share/inputplumber/devices/50-ayaneo_2s.yaml" || die "the built-in controller sits on an unexpected port"
}
vibration_state() { [ -e "$T/etc/ayaneo-haptics/haptics.so" ] && echo installed || echo "not installed"; }
ip_ready() {
  busctl get-property $IP_BUS $IP_OBJ $IP_FF Enabled 2>/dev/null | grep -q true &&
    busctl get-property $IP_BUS $IP_OBJ org.shadowblip.Input.CompositeDevice TargetDevices 2>/dev/null | grep -q gamepad
}
ip_restart() { systemctl daemon-reload; systemctl restart inputplumber.service; wait_for 25 ip_ready; }
rumble() { busctl call $IP_BUS $IP_OBJ $IP_FF Rumble d "$1" >/dev/null 2>&1; }
pulse() { rumble "$1"; sleep "$2"; rumble 0.0; sleep "$3"; }
sample() { pulse 0.3 0.6 0.4; pulse 1.0 0.6 0.4; for _ in 1 2 3; do pulse 0.6 0.05 0.15; done; }
# One strength from 0 to 100 becomes the five percentages "A B K M G" of src/haptics.c. Channel B leads and gets the number
# itself, A stays lower, clicks are so short that they need more. 0 switches the driver's gain off.
strength_values() {
  local k=$((20 + 2 * $1)); [ $k -gt 100 ] && k=100
  if [ "$1" = 0 ]; then echo "0 0 1 0 0"; else echo "$(($1 * 5 / 8)) $1 $k 0 100"; fi
}
vibration_strength() { strength_values "$1" | put /etc/ayaneo-haptics/level; }
valid_strength() { [[ $1 =~ ^[0-9]{1,3}$ ]] && [ "$((10#$1))" -le 100 ]; }
vibration_undo() {
  rm -f "$T/etc/systemd/system/inputplumber.service.d/ayaneo-haptics.conf"
  rm -f "$T/etc/ayaneo-haptics/haptics.so" "$T/etc/ayaneo-haptics/haptics.so.new" "$T/etc/ayaneo-haptics/level"
  rmdir "$T/etc/ayaneo-haptics" "$T/etc/systemd/system/inputplumber.service.d" 2>/dev/null
  ip_restart
}
vibration_install() {
  local n=${STRENGTH:-} d=$T/etc/ayaneo-haptics a pid
  [ -n "$n" ] || n=$(awk 'NF == 5 { print $2 }' "$d/level" 2>/dev/null)   # keep what was chosen before
  valid_strength "$n" || n=7
  command -v gcc >/dev/null || pac_add gcc
  mkdir -p "$d"; chmod 755 "$d"
  gcc -O2 -Wall -fPIC -shared -nostdlib -fno-builtin -o "$d/haptics.so.new" "$HERE/src/haptics.c" || die "compiling failed, nothing changed"
  if ! LD_PRELOAD=$d/haptics.so.new "$T/usr/bin/inputplumber" --version 2>&1 | grep -q '^inputplumber'; then
    rm -f "$T/etc/ayaneo-haptics/haptics.so.new"; die "InputPlumber does not start with the new part, nothing changed"
  fi
  chmod 644 "$d/haptics.so.new"; mv "$d/haptics.so.new" "$d/haptics.so"
  vibration_strength "$n"
  put /etc/systemd/system/inputplumber.service.d/ayaneo-haptics.conf <<'X'
# Finer vibration on the AYANEO 2S (ayaneo-2s-steamos)
[Service]
Environment=LD_PRELOAD=/etc/ayaneo-haptics/haptics.so
X
  info "the controller restarts and is gone for a few seconds"
  ip_restart || { vibration_undo; die "the controller did not come back, everything removed again"; }
  pid=$(systemctl show -p MainPID --value inputplumber.service)
  grep -qs haptics.so "$T/proc/$pid/maps" || { vibration_undo; die "InputPlumber did not load the new part, everything removed again"; }
  if [ -t 0 ] && [ -z "$STRENGTH" ]; then
    info "Hold the device in both hands. You feel: light, strong, three short clicks."
    sample
    while read -r -p "   Strength 0 (off) to 100, Enter keeps $n: " a; do
      [ -n "$a" ] || break
      if valid_strength "$a"; then n=$((10#$a)); vibration_strength "$n"; sample; fi
    done
    rumble 0.0
  fi
  info "active, strength $n"
}
vibration_remove() {
  [ -e "$T/etc/ayaneo-haptics/haptics.so" ] || { info "not installed"; return 0; }
  vibration_undo || die "InputPlumber did not come back, please restart the device"
}
