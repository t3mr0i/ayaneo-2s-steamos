#!/bin/bash
# The way back without keyboard, terminal and password: a start that goes wrong is followed by one without this package.
# SteamOS restarts at once after a kernel crash, our drivers load again at every start, and both system images share them. Without
# this guard such a device would restart for ever. It also helps with a black screen or dead buttons: hold the power button, start again.
#   good start   two minutes have passed and the controller is there, or the device was shut down properly before
#   bad start    everything else. The next one leaves out all that could be the reason: the units and the picture settings ask for PAUSED
# If the start without the package is good, the one after it tries again, because maybe only the battery was empty. If that goes
# wrong too, the package stays out until SteamOS brings a new kernel or somebody runs install.sh.
T=${AYA_TEST_ROOT:-} K=$(uname -r) S=$T/home/.ayaneo-2s/state PAUSED=$T/run/ayaneo-2s.paused
F=$S/starts   # kernel, 1 after a bad start, 1 if the package was left out before
keep() { mkdir -p "$S"; echo "$K $1 $2" >"$F.new" && sync "$F.new" && mv "$F.new" "$F" && sync "$S"; }
controls() { ! grep -qsw controller "$T/home/.ayaneo-2s/modules" || grep -qs ':000028DE:' "$T"/sys/class/hidraw/hidraw*/device/uevent; }
good() {
  if [ ! -e "$PAUSED" ]; then rm -f "$T/home/.ayaneo-2s/state/starts" "$T/home/.ayaneo-2s/state/suspect"
  elif [ "$again" = 0 ]; then keep 0 1; fi
}
read -r k bad again < <(cat "$F" 2>/dev/null)
[ "$k" = "$K" ] && [[ $bad$again =~ ^[01][01]$ ]] || bad=0 again=0
[ ! -e "$S/loading" ] || { bad=1; mv "$S/loading" "$S/suspect"; }   # left behind by load-drivers.sh: this driver took the kernel down
if [ "$bad" = 1 ]; then
  keep 1 "$again"; : >"$PAUSED"; echo LD_PRELOAD= >"$T/run/ayaneo-2s.no-haptics"
  echo "the last start broke off$(sed 's/^/ while loading /' "$S/suspect" 2>/dev/null), so this one goes without the drivers and services of this package"
else keep 1 "$again"; fi
trap 'good; exit 0' TERM
systemd-notify --ready 2>/dev/null
sleep "${AYA_TEST_STEP:-120}" & wait $!
until controls; do sleep "${AYA_TEST_STEP:-10}" & wait $!; done
good
