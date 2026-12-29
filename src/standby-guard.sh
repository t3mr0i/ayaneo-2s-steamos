#!/bin/bash
# Keeps false events from the USB-C display connection from piling up in the graphics driver.
# Called by two services: "watch" runs all the time, "before" and "after" run around every sleep.
# amdgpu queues one job for every event on a display connector and works through all of them before it sleeps. On the 2S
# hundreds pile up within seconds with nothing plugged in. The driver's own switch amdgpu_dm_disable_hpd makes it ignore new
# events, but jobs that are already waiting still take their time. So the switch stays on as long as no screen is connected.
# An ignored event is lost, so the guard asks the ports for a screen itself (trigger_hotplug works with the switch on): when a
# charger, dock or USB device is plugged in, when a screen has gone, and when a few display events come in. A flood is ignored.
R=${AYA_TEST_ROOT:-} HOLD=${AYA_TEST_ROOT:-}/run/ayaneo-standby/hold STEP=${AYA_TEST_STEP:-5}
TRACE=$R/sys/kernel/tracing/instances/ayaneo-display
FLOOD=15 # more events than this in one round of 5 seconds do not come from a screen
find_switch() { SWITCH=$(compgen -G "$R/sys/kernel/debug/dri/*/amdgpu_dm_disable_hpd" | head -1); [ -n "$SWITCH" ]; }
ignore() { : >"$HOLD"; echo 1 >"$SWITCH"; }
listen() { rm -f "$R/run/ayaneo-standby/hold"; echo 0 >"$SWITCH"; }
value() { V=''; { read -r V <"$1"; } 2>/dev/null; }
screen() {
  local f
  for f in "$R"/sys/class/drm/card*-DP-*/status "$R"/sys/class/drm/card*-HDMI*/status; do value "$f"; [ "$V" = connected ] && return 0; done
  # A dock for several screens reports each new screen by an event, so listen as soon as such a dock is there. Its list starts with an empty line
  V=$(cat "${SWITCH%/*}/amdgpu_mst_topology" 2>/dev/null); [ -n "$V" ]
}
plugged() { # sets NOW to the charger and every USB device that is not built in
  local f; NOW=' '
  for f in "$R"/sys/class/power_supply/*/online; do value "${f%online}type"; [ "$V" = Battery ] && continue; value "$f"; [ "$V" = 1 ] && NOW+="$f "; done
  for f in "$R"/sys/bus/usb/devices/[0-9]*/removable; do value "$f"; case $V in fixed | '') ;; *) NOW+="$f " ;; esac; done
}
new_device() { local x; for x in $NOW; do case $LAST in *" $x "*) ;; *) return 0 ;; esac; done; return 1; }
ask() { local f; for f in "${SWITCH%/*}"/DP-*/trigger_hotplug; do [ -e "$f" ] && echo 1 >"$f"; done 2>/dev/null; }
# The kernel notes every display event, also while the driver ignores them
trace_on() { { mkdir -p "$TRACE" && echo 64 >"$TRACE/buffer_size_kb" && echo 'client_id == 4 && src_id == 9' >"$TRACE/events/amdgpu/amdgpu_iv/filter" && echo 1 >"$TRACE/events/amdgpu/amdgpu_iv/enable"; } 2>/dev/null; }
count() { # sets NEW to the events since the last round and adds them up in N: 0 to 5 plug, 6 to 11 short signal of port 1 to 6
  local x; NEW=0
  [ -e "$TRACE/trace" ] || return 0
  for x in $(sed -n 's/.*amdgpu_iv: .*src_data: *0*\([0-9a-f]\).*/\1/p' "$TRACE/trace"); do NEW=$((NEW + 1)); N[16#$x]=$((${N[16#$x]:-0} + 1)); done
  [ $NEW = 0 ] || : >"$TRACE/trace"
}
report() {
  local i all=0 l=''
  for i in "${!N[@]}"; do
    all=$((all + N[i])); [ "$i" -lt 6 ] && l+=" port $((i + 1)) plug ${N[i]}," || l+=" port $((i - 5)) signal ${N[i]},"
  done
  N=()
  [ $all -lt 20 ] || echo "$all display events in a minute:$l $(ps -eo state,comm | grep -c '^D kworker/.*highpri') jobs waiting"
}

case ${1:-} in
  before) find_switch && echo 1 >"$SWITCH" ;;
  after) find_switch && [ ! -e "$HOLD" ] && echo 0 >"$SWITCH" ;;
  release) # a shutdown waits for the jobs too, so leave the switch on then
    [ "$(systemctl is-system-running 2>/dev/null)" = stopping ] || { find_switch && listen; }
    rmdir "$TRACE" 2>/dev/null
    ;;
  watch)
    for ((i = 0; i < 12; i++)); do find_switch && break; sleep "$STEP"; done
    [ -n "$SWITCH" ] || { echo "the graphics driver has no switch amdgpu_dm_disable_hpd"; exit 1; }
    # TRIES: 3 and 1 ask the ports, so at once and ten seconds later, when a dock is awake. NEXT and GAP: round from which events may lead to a question again, and the pause after it
    trace_on; plugged; LAST=$NOW; ON='' TRIES=0 PENDING='' NEXT=0 GAP=12 N=()
    for ((i = 1; ; i++)); do
      count; plugged
      if screen; then
        listen; TRIES=0 PENDING=''
        [ "$ON" = 1 ] || echo "a screen is connected, the driver listens to display events"
        ON=1
      else
        ignore
        if new_device; then echo "something was plugged in, looking for a screen"; TRIES=3 GAP=12
        elif [ "$ON" = 1 ]; then echo "the screen is gone, looking for it again"; TRIES=3 GAP=12
        elif [ $NEW -gt 0 ] && [ $NEW -le $FLOOD ]; then PENDING=1
        elif [ "$i" -gt $((NEXT + GAP)) ]; then GAP=12; fi
        if [ -n "$PENDING" ] && [ $TRIES = 0 ] && [ "$i" -ge $NEXT ]; then
          echo "a few display events came in, looking for a screen"
          TRIES=3 PENDING='' NEXT=$((i + GAP)) GAP=$((GAP < 120 ? GAP * 2 : GAP))
        fi
        [ "$ON" = 0 ] || echo "no screen connected, the driver ignores display events"
        ON=0
        if [ $TRIES -gt 0 ]; then
          [ $TRIES = 2 ] || ask
          TRIES=$((TRIES - 1))
          if screen; then LAST=$NOW; continue; fi
        fi
      fi
      LAST=$NOW
      sleep "$STEP" || exit 0
      [ $((i % 12)) != 0 ] || report
    done
    ;;
  *) echo "watch, before, after or release"; exit 2 ;;
esac
exit 0
