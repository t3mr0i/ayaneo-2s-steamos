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
# Five percentages "A B K M G", explained in src/haptics.c
level_values() { case $1 in 1) echo "25 40 100 0 100" ;; 2) echo "35 55 100 0 100" ;; 3) echo "55 80 100 0 100" ;; esac; }
vibration_level() { level_values "$1" | put /etc/ayaneo-haptics/level; }
vibration_undo() {
  rm -f "$T/etc/systemd/system/inputplumber.service.d/ayaneo-haptics.conf"
  rm -f "$T/etc/ayaneo-haptics/haptics.so" "$T/etc/ayaneo-haptics/haptics.so.new" "$T/etc/ayaneo-haptics/level"
  rmdir "$T/etc/ayaneo-haptics" "$T/etc/systemd/system/inputplumber.service.d" 2>/dev/null
  ip_restart
}
vibration_install() {
  local n=${LEVEL:-} d=$T/etc/ayaneo-haptics old i a pid
  old=$(cat "$d/level" 2>/dev/null)
  for i in 1 2 3; do [ -z "$n" ] && [ -n "$old" ] && [ "$(level_values $i)" = "$old" ] && n=$i; done
  n=${n:-1}
  command -v gcc >/dev/null || pac_add gcc
  mkdir -p "$d"; chmod 755 "$d"
  gcc -O2 -Wall -fPIC -shared -nostdlib -fno-builtin -o "$d/haptics.so.new" "$HERE/src/haptics.c" || die "compiling failed, nothing changed"
  if ! LD_PRELOAD=$d/haptics.so.new "$T/usr/bin/inputplumber" --version 2>&1 | grep -q '^inputplumber'; then
    rm -f "$T/etc/ayaneo-haptics/haptics.so.new"; die "InputPlumber does not start with the new part, nothing changed"
  fi
  chmod 644 "$d/haptics.so.new"; mv "$d/haptics.so.new" "$d/haptics.so"
  vibration_level "$n"
  put /etc/systemd/system/inputplumber.service.d/ayaneo-haptics.conf <<'X'
# Finer vibration on the AYANEO 2S (ayaneo-2s-steamos)
[Service]
Environment=LD_PRELOAD=/etc/ayaneo-haptics/haptics.so
X
  info "the controller restarts and is gone for a few seconds"
  ip_restart || { vibration_undo; die "the controller did not come back, everything removed again"; }
  pid=$(systemctl show -p MainPID --value inputplumber.service)
  grep -qs haptics.so "$T/proc/$pid/maps" || { vibration_undo; die "InputPlumber did not load the new part, everything removed again"; }
  if [ -t 0 ] && [ -z "$LEVEL" ]; then
    info "Hold the device in both hands. You feel: light, strong, three short clicks."
    sample
    while read -r -p "   1 fine, 2 medium, 3 strong, Enter keeps level $n: " a; do
      case $a in '') break ;; [123]) n=$a; vibration_level "$n"; sample ;; esac
    done
    rumble 0.0
  fi
  info "active, level $n"
}
vibration_remove() {
  [ -e "$T/etc/ayaneo-haptics/haptics.so" ] || { info "not installed"; return 0; }
  vibration_undo || die "InputPlumber did not come back, please restart the device"
}
