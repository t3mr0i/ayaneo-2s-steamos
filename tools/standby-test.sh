#!/bin/bash
# Puts the device to sleep several times and lets the clock wake it, to find out how often waking up fails. Start a game
# first and stay with the device: after a hang only holding the power button for ten seconds helps.
#   sudo bash tools/standby-test.sh [ROUNDS] [SECONDS ASLEEP]     (default 8 and 20)
#   bash tools/standby-test.sh result                             (what happened, also after a hang)
# Every step goes to disk at once. If the last line says "falling asleep", the device hung in that round.
set -uo pipefail
R=${AYA_TEST_ROOT:-} U=${SUDO_USER:-$(id -un)}
LOG=$(getent passwd "$U" | cut -d: -f6)/.local/state/ayaneo-2s/standby-test.log
[ -z "$R" ] || LOG=$R/standby-test.log
if [ "${1:-}" = result ]; then
  [ -s "$LOG" ] || { echo "no test so far"; exit 1; }
  sed -n '/ start: /h;/ start: /!H;${x;p;}' "$LOG"
  tail -1 "$LOG" | grep -q "falling asleep" && ! systemctl is-active -q ayaneo-standby-test && echo "=> The device did not wake up in the last round."
  exit 0
fi
N=${1:-8} SLEEP=${2:-20}
[[ $N =~ ^[1-9][0-9]?$ && $SLEEP =~ ^[1-9][0-9]{1,2}$ ]] || { echo "ROUNDS 1 to 99, SECONDS 10 to 999"; exit 2; }
[ "$(cat "$R/sys/class/dmi/id/product_name")" = "AYANEO 2S" ] || { echo "not an AYANEO 2S"; exit 1; }
[ "$EUID" = 0 ] || [ -n "$R" ] || { echo "please run with sudo"; exit 1; }
if [ "${3:-}" != inside ]; then # sleep freezes everything the user started, so the test runs as a system service
  mkdir -p "$(dirname "$LOG")"; touch "$LOG"; chown "$U:" "$LOG" "$(dirname "$LOG")"
  systemd-run -q --collect --unit ayaneo-standby-test --setenv=SUDO_USER="$U" /bin/bash "$(realpath "$0")" "$N" "$SLEEP" inside || exit 1
  echo "$N rounds of $SLEEP seconds, first sleep in 10 seconds, about $((N * (SLEEP + 20) / 60 + 1)) minutes. Hands off the power button."
  echo "Stop: sudo systemctl stop ayaneo-standby-test"; exit 0
fi
STATS=$R/sys/power/suspend_stats ALARM=$R/sys/class/rtc/rtc0/wakealarm BAT=$R/sys/class/power_supply/BAT0
note() { echo "$(date '+%F %T') $*" >>"$LOG"; sync "$LOG"; }
button() { grep -lsx PNP0C0C:00 "$R"/sys/class/wakeup/*/name | sed 's/name$/wakeup_count/' | xargs -r cat; }   # wake-ups by the power button
count() { echo $(($(cat "$STATS/success") + $(cat "$STATS/fail"))); }
trap 'echo 0 >"$ALARM"' EXIT
gpu=$(cat "$R"/sys/class/drm/card*/device/power_dpm_force_performance_level 2>/dev/null | head -1)
game=$(pgrep -af "reaper SteamLaunch" | sed -n 's/.*AppId=\([0-9]*\).*/\1/p' | head -1)
note "start: $N rounds of $SLEEP s, game ${game:-none}, GPU ${gpu:-unknown}, battery $(cat "$BAT/capacity") %, $(cat "$BAT/status")"
sleep 10
for ((i = 1; i <= N; i++)); do
  [ "$(cat "$BAT/capacity")" -ge 20 ] || { note "stopped, the battery is below 20 %"; exit 1; }
  before=$(count) fails=$(cat "$STATS/fail") pressed=$(button)
  note "round $i: falling asleep"; t=$(date +%s)
  echo 0 >"$ALARM"; echo "+$SLEEP" >"$ALARM" || { note "stopped, the clock takes no alarm"; exit 1; }
  systemctl suspend || { note "stopped, SteamOS refused to sleep"; exit 1; }
  for ((w = 0; w < 60; w++)); do [ "$(count)" != "$before" ] && break; sleep 1; done   # stands still while asleep
  t=$(($(date +%s) - t))
  [ "$(count)" != "$before" ] || { note "round $i: did not fall asleep"; exit 1; }
  [ "$(cat "$STATS/fail")" = "$fails" ] || { note "round $i: Linux broke off the sleep at $(cat "$STATS/last_failed_step"), $(cat "$STATS/last_failed_dev")"; exit 1; }
  note "round $i: awake after $t s, $(($(cat "$STATS/last_hw_sleep") / 1000000)) s of it in deep sleep$([ "$(button)" = "$pressed" ] || echo ", woken by the power button")"
  [ $t -le $((SLEEP + 30)) ] || { note "stopped, the clock did not wake the device"; exit 1; }
  [ $i = "$N" ] || sleep 20
done
note "done, $N of $N rounds woke up"
