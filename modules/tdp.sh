# shellcheck shell=bash
# Power limit and its slider in Steam. The chip takes its limits through the firmware function ALIB. SteamOS brings no driver
# for that, so this uses acpi_call. SteamOS Manager has an official extension point for the slider (remotes.d).
TDP_BUS="org.ayaneo2s.Power /org/ayaneo2s/Power com.steampowered.SteamOSManager1.TdpLimit1"
TDP_OLD="$T/etc/dbus-1/system.d/ayaneo-tdp.conf $T/etc/steamos-manager/remotes.d/ayaneo-tdp.toml"
tdp_about() { echo "power limit, 4 to 30 W, with the TDP slider in Steam"; }
tdp_check() {
  python3 -c 'import dbus_next' 2>/dev/null || die "the Python package dbus_next is missing"
  [ "$MODE" != install ] || ! hhd_runs || [ "$(hget controllers.handheld.controller_mode.mode)" = disabled ] ||
    die "Handheld Daemon still runs your controller. Install the module controller as well, or first"
}
tdp_old() { [ -e "$H/.local/share/ayaneo-tdp/bridge.py" ]; }   # version 1: Steam -> bridge -> HHD
tdp_state() {
  if [ ! -e "$T/etc/ayaneo-tdp/tdp.py" ]; then if tdp_old; then echo outdated; else echo "not installed"; fi
  elif [ ! -e "$T/proc/acpi/call" ]; then echo "driver missing"
  elif cmp -s "$HERE/src/tdp.py" "$T/etc/ayaneo-tdp/tdp.py" && tdp_unit | cmp -s - "$T/etc/systemd/system/ayaneo-tdp.service"; then echo installed
  else echo outdated; fi
}
tdp_unit() { sed "s/@USER/@$U/g" "$HERE/src/ayaneo-tdp.service"; }
# shellcheck disable=SC2086
tdp_set() { busctl set-property $TDP_BUS TdpLimit u "$1"; }
# shellcheck disable=SC2086
tdp_now() { busctl get-property $TDP_BUS TdpLimit 2>/dev/null | grep -oE '[0-9]+$'; }
tdp_runs() { [ -n "$(tdp_now)" ]; }
slider_max() { as_user busctl --user get-property com.steampowered.SteamOSManager1 /com/steampowered/SteamOSManager1 com.steampowered.SteamOSManager1.TdpLimit1 TdpLimitMax 2>/dev/null | grep -oE '[0-9]+$'; }
slider_ready() { [ -n "$(slider_max)" ]; }
# Watts the chip takes with every processor thread busy at a limit of 8 W. About 10 if the limit works, 16 to 30 if not.
# However it ends, also with Ctrl+C or a closed window, the load stops and the limit from before is back.
tdp_calm() {
  # shellcheck disable=SC2086
  { kill $JOBS; wait $JOBS; } 2>/dev/null
  tdp_set "$BEFORE"; trap - EXIT INT TERM HUP
}
tdp_proof() {
  local f d='' i w n=0 sum=0
  for f in "$T"/sys/class/hwmon/hwmon*/name; do [ "$(cat "$f")" = amdgpu ] && d=${f%/name}; done
  [ -r "$d/power1_average" ] || return 1
  BEFORE=$(tdp_now) JOBS=''
  trap tdp_calm EXIT; trap 'exit 130' INT TERM HUP
  tdp_set 8 || { tdp_calm; return 1; }
  # Each load process also ends by itself after 15 seconds, whatever happens to this script
  for ((i = $(nproc); i > 0; i--)); do bash -c 'while [ $SECONDS -lt 15 ]; do :; done' 9>&- & JOBS="$JOBS $!"; done
  sleep "${AYA_TEST_STEP:-4}"
  for i in 1 2 3 4 5 6; do
    w=$(cat "$d/power1_average" 2>/dev/null) && [ -n "$w" ] && sum=$((sum + w / 1000)) n=$((n + 1))
    sleep "${AYA_TEST_STEP:-0.5}"
  done
  tdp_calm
  [ $n -gt 0 ] || return 1
  PROOF=$((sum / n / 1000)); [ "$PROOF" -ge 3 ] && [ "$PROOF" -le 13 ]
}
tdp_undo() { tdp_files_remove; old_bridge back; hhd_back; as_user systemctl --user restart steamos-manager.service; die "$1, everything as before"; }
old_bridge() { # away, back, or forget
  local f n
  case $1 in
    away) tdp_old || return 0
      as_user systemctl --user disable --now ayaneo-tdp-bridge.service; mkdir -p "$ST/old"
      for f in $TDP_OLD; do [ -e "$f" ] && mv "$f" "$ST/old/"; done ;;
    back) tdp_old || return 0
      for f in $TDP_OLD; do n=$ST/old/${f##*/}; [ -e "$n" ] && mv "$n" "$f"; done
      dbus_reload; as_user systemctl --user enable ayaneo-tdp-bridge.service ;;
    forget)
      rm -f "$H/.local/share/ayaneo-tdp/bridge.py" "$H/.config/systemd/user/ayaneo-tdp-bridge.service" "$ST/old/ayaneo-tdp.conf" "$ST/old/ayaneo-tdp.toml"
      rmdir "$H/.local/share/ayaneo-tdp" "$ST/old" 2>/dev/null; as_user systemctl --user daemon-reload ;;
  esac
}
tdp_install() {
  driver acpi_call; driver_load acpi_call || exit 1
  old_bridge away
  put /etc/ayaneo-tdp/tdp.py <"$HERE/src/tdp.py"
  tdp_unit | put /etc/systemd/system/ayaneo-tdp.service
  put /etc/dbus-1/system.d/ayaneo-tdp.conf <<X
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <policy user="root">
    <allow own="org.ayaneo2s.Power"/>
    <allow send_destination="org.ayaneo2s.Power"/>
  </policy>
  <policy user="$U">
    <allow send_destination="org.ayaneo2s.Power"/>
  </policy>
</busconfig>
X
  put /etc/steamos-manager/remotes.d/ayaneo-tdp.toml <<'X'
[TdpLimit1]
bus_name = "org.ayaneo2s.Power"
object_path = "/org/ayaneo2s/Power"
X
  dbus_reload; systemctl daemon-reload
  (hhd_off) || tdp_undo "Handheld Daemon keeps running"
  { systemctl enable ayaneo-tdp.service && systemctl restart ayaneo-tdp.service && wait_for 10 tdp_runs; } || tdp_undo "the power service does not start"
  if [ "$MODE" = install ]; then
    info "checking that the chip obeys, this takes six seconds"
    tdp_proof || tdp_undo "the chip took ${PROOF:-?} W at a limit of 8 W"
    info "at a limit of 8 W the chip took $PROOF W under full load, so the limit works"
  fi
  old_bridge forget
  as_user systemctl --user restart steamos-manager.service || die "could not restart SteamOS Manager"
  if wait_for 20 slider_ready; then info "Steam offers the slider, up to $(slider_max) W. Limit now: $(tdp_now) W"
  else info "installed, but SteamOS Manager does not show the slider yet. Restart the device, then check again."; fi
}
tdp_files_remove() {
  systemctl disable --now ayaneo-tdp.service 2>/dev/null
  rm -f "$T/etc/systemd/system/ayaneo-tdp.service" "$T/etc/ayaneo-tdp/tdp.py" "$T/etc/dbus-1/system.d/ayaneo-tdp.conf" "$T/etc/steamos-manager/remotes.d/ayaneo-tdp.toml"
  rmdir "$T/etc/ayaneo-tdp" 2>/dev/null; systemctl daemon-reload; dbus_reload
}
tdp_remove() {
  old_bridge away; old_bridge forget
  tdp_files_remove; driver_forget acpi_call; hhd_back
  as_user systemctl --user restart steamos-manager.service; return 0
}
