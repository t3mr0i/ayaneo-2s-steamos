#!/bin/bash
# Writes battery, power limit, lights, GPU clock and fan every 5 s. Run it before a sleep test and compare the lines before
# and after the gap to get the drain. Reads only.   bash tools/standby-log.sh [SECONDS] | tee sleep.log
G=$(dirname "$(ls -d /sys/class/drm/card*/device/pp_dpm_sclk | head -1)"); H=$(ls -d "$G"/hwmon/hwmon* | head -1)
B=/sys/class/power_supply/BAT0 L=/sys/class/leds/ayaneo:rgb:joystick_rings
F=$(dirname "$(grep -lx ayaneo_ec /sys/class/hwmon/hwmon*/name | head -1)")
end=$((SECONDS + ${1:-3600}))
while [ $SECONDS -lt $end ]; do
  echo "$(date '+%F %T') battery=$(($(cat $B/energy_now) / 1000))mWh $(cat $B/status) tdp=$(steamosctl get-tdp-limit 2>/dev/null | grep -oE '[0-9]+')W" \
    "lights=$(cat $L/brightness 2>/dev/null) sleep=$(grep -o '\[.*\]' $L/suspend_mode 2>/dev/null) gpu=$(($(cat "$H/freq1_input") / 1000000))MHz" \
    "chip=$(($(cat "$H/power1_average" 2>/dev/null || cat "$H/power1_input") / 1000000))W fan=$(cat "$F/fan1_input" 2>/dev/null)rpm"
  sleep 5
done
