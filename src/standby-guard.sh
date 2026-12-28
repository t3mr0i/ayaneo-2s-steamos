#!/bin/bash
# Keeps false alarms from the USB-C display connection from piling up in the graphics driver.
# Called by two services: "watch" runs all the time, "before" and "after" run around every sleep.
# amdgpu queues one job for every event on a display connector and works through all of them before it sleeps. On the 2S
# hundreds can pile up with nothing plugged in. The driver's own switch amdgpu_dm_disable_hpd makes these jobs return at once.
R=${AYA_TEST_ROOT:-} HOLD=${AYA_TEST_ROOT:-}/run/ayaneo-standby/hold
STEP=${AYA_TEST_STEP:-5} PAUSE=${AYA_TEST_PAUSE:-600} LIMIT=20
find_switch() { SWITCH=$(compgen -G "$R/sys/kernel/debug/dri/*/amdgpu_dm_disable_hpd" | head -1); [ -n "$SWITCH" ]; }
stuck() { ps -eo state,pid,comm | awk '$1 == "D" && $3 ~ /^kworker\/.*highpri/ { print $2 }'; }
count() { stuck | wc -l | tr -d ' '; }
display() { grep -qsx connected "$R"/sys/class/drm/card*-DP-*/status "$R"/sys/class/drm/card*-HDMI*/status; }
where() { sed 's/^\[[^]]*\] *//; s/+0x.*//' "$R/proc/$1/stack" 2>/dev/null | head -12 | paste -sd'<' -; }

case ${1:-} in
  before) find_switch && echo 1 >"$SWITCH" ;;
  after) find_switch && [ ! -e "$HOLD" ] && echo 0 >"$SWITCH" ;;
  release) rm -f "$R/run/ayaneo-standby/hold"; find_switch && echo 0 >"$SWITCH" ;;
  watch)
    for ((i = 0; i < 12; i++)); do find_switch && break; sleep "$STEP"; done
    [ -n "$SWITCH" ] || { echo "the graphics driver has no switch amdgpu_dm_disable_hpd"; exit 1; }
    while sleep "$STEP"; do
      read -r load _ <"$R/proc/loadavg"
      [ "${load%.*}" -ge $LIMIT ] || continue   # every waiting job counts as load, so this cheap look is enough most of the time
      jobs=$(stuck); n=$(echo "$jobs" | grep -c .)
      [ "$n" -ge $LIMIT ] || continue
      # With a screen plugged in the events are real
      display && continue
      echo "$n jobs of the display detection are waiting, switching it off. One waits in: $(where "$(echo "$jobs" | tail -1)")"
      : >"$HOLD"; echo 1 >"$SWITCH"
      sleep "$STEP"; echo "$(count) left after $STEP s"
      sleep "$PAUSE"
      rm -f "$R/run/ayaneo-standby/hold"; echo 0 >"$SWITCH"; echo "display detection is on again"
    done
    ;;
  *) echo "watch, before, after or release"; exit 2 ;;
esac
exit 0
