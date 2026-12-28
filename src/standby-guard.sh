#!/bin/bash
# Keeps false events from the USB-C display connection from piling up in the graphics driver.
# Called by two services: "watch" runs all the time, "before" and "after" run around every sleep.
# amdgpu queues one job for every event on a display connector and works through all of them before it sleeps. On the 2S
# hundreds pile up within seconds with nothing plugged in. The driver's own switch amdgpu_dm_disable_hpd makes it ignore new
# events, but jobs that are already waiting still take their time. So the switch stays on as long as no screen is connected.
# When a charger, dock or USB device is plugged in, the driver looks for a screen for 20 seconds.
R=${AYA_TEST_ROOT:-} HOLD=${AYA_TEST_ROOT:-}/run/ayaneo-standby/hold STEP=${AYA_TEST_STEP:-5}
TRACE=$R/sys/kernel/tracing/instances/ayaneo-display
find_switch() { SWITCH=$(compgen -G "$R/sys/kernel/debug/dri/*/amdgpu_dm_disable_hpd" | head -1); [ -n "$SWITCH" ]; }
ignore() { : >"$HOLD"; echo 1 >"$SWITCH"; }
listen() { rm -f "$R/run/ayaneo-standby/hold"; echo 0 >"$SWITCH"; }
value() { V=''; { read -r V <"$1"; } 2>/dev/null; }
screen() { local f; for f in "$R"/sys/class/drm/card*-DP-*/status "$R"/sys/class/drm/card*-HDMI*/status; do value "$f"; [ "$V" = connected ] && return 0; done; return 1; }
plugged() { # sets NOW to the charger and every USB device that is not built in
  local f; NOW=' '
  for f in "$R"/sys/class/power_supply/*/online; do value "$f"; [ "$V" = 1 ] && NOW+="$f "; done
  for f in "$R"/sys/bus/usb/devices/*/removable; do value "$f"; [ "$V" = removable ] && NOW+="$f "; done
}
new_device() { local x; for x in $NOW; do case $LAST in *" $x "*) ;; *) return 0 ;; esac; done; return 1; }
look() { # the event of the new screen may be over already, so ask every port once
  local f
  listen; sleep "$STEP"
  screen || for f in "${SWITCH%/*}"/DP-*/trigger_hotplug; do [ -e "$f" ] && echo 1 >"$f"; done
  sleep $((STEP * 2))
}
# Counts the events themselves, to show that they come although nothing piles up
trace_on() { { mkdir -p "$TRACE" && echo 16 >"$TRACE/buffer_size_kb" && echo 'client_id == 4 && src_id == 9' >"$TRACE/events/amdgpu/amdgpu_iv/filter" && echo 1 >"$TRACE/events/amdgpu/amdgpu_iv/enable"; } 2>/dev/null; }
report() {
  local l
  [ -e "$TRACE/trace" ] || return 0
  l=$(awk '/amdgpu_iv: / { sub(/.*src_data: */, ""); n[index("0123456789ab", substr($1, 8, 1)) - 1]++; all++ }
    END { if (all < 20) exit; printf "%d display events in a minute:", all
      for (i = 0; i < 12; i++) if (n[i]) printf " port %d %s %d,", i % 6 + 1, (i < 6 ? "plug" : "signal"), n[i] }' "$TRACE/trace")
  [ -z "$l" ] || echo "$l $(ps -eo state,comm | grep -c '^D kworker/.*highpri') jobs waiting"
  : >"$TRACE/trace"
}

case ${1:-} in
  before) find_switch && echo 1 >"$SWITCH" ;;
  after) find_switch && [ ! -e "$HOLD" ] && echo 0 >"$SWITCH" ;;
  release) find_switch && listen; rmdir "$TRACE" 2>/dev/null ;;
  watch)
    for ((i = 0; i < 12; i++)); do find_switch && break; sleep "$STEP"; done
    [ -n "$SWITCH" ] || { echo "the graphics driver has no switch amdgpu_dm_disable_hpd"; exit 1; }
    trace_on; plugged; LAST=$NOW; ON=''
    for ((i = 1; ; i++)); do
      plugged
      if screen; then [ "$ON" = 1 ] || { listen; ON=1; echo "a screen is connected, the driver listens to display events"; }
      elif new_device; then echo "something was plugged in, looking for a screen"; look; ON=''; plugged
      elif [ "$ON" != 0 ]; then ignore; ON=0; echo "no screen connected, the driver ignores display events"; fi
      LAST=$NOW
      sleep "$STEP" || exit 0
      [ $((i % 12)) != 0 ] || report
    done
    ;;
  *) echo "watch, before, after or release"; exit 2 ;;
esac
exit 0
