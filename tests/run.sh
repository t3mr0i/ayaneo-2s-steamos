#!/bin/bash
# Runs install.sh against a fake device in a temporary folder. Needs neither root nor an AYANEO.   bash tests/run.sh
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd) K=$(uname -r) N=0 BAD=0
W=$(mktemp -d "${TMPDIR:-/tmp}/aya-test.XXXXXX"); trap 'rm -rf "${W:?}/aya"; rmdir "$W"' EXIT
BIN=$W/aya/bin; mkdir -p "$BIN"
for c in steamos-readonly pgrep df depmod sleep python3 sha256sum curl gcc chown pacman dkms modinfo patch make install modprobe udevadm systemctl busctl hhdctl; do ln -s "$HERE/mock" "$BIN/$c"; done
export AYA_TEST_STEP=0

fresh() { # a 2S after a typical HHD setup: InputPlumber masked, no headers, write protection on
  N=$((N + 1)); R=$W/aya/$N; S=$R/state; export AYA_TEST_ROOT=$R; LAST=$1
  mkdir -p "$S" "$R/home" "$R/etc" "$R/usr/bin" "$R/usr/src" "$R/usr/share/inputplumber/devices" "$R/sys/class/dmi/id" "$R/sys/class/hwmon/hwmon5" "$R/sys/class/hidraw/hidraw7/device" "$R/usr/lib/modules/$K" "$R/run"
  echo "AYANEO 2S" >"$R/sys/class/dmi/id/product_name"; echo 'ID=steamos' >"$R/etc/os-release"; printf '[options]\nCheckSpace\n' >"$R/etc/pacman.conf"
  echo linux-neptune-72 >"$R/usr/lib/modules/$K/pkgbase"
  mkdir -p "$R/usr/lib/modules/$K/kernel/drivers/platform/x86" "$R/sys/class/power_supply/BAT0"; : >"$R/usr/lib/modules/$K/kernel/drivers/platform/x86/ayaneo-ec.ko.zst"
  printf 'product_name: AYANEO 2S\nphys_path: usb-0000:c4:00.3-4/input0\n' >"$R/usr/share/inputplumber/devices/50-ayaneo_2s.yaml"
  printf '#!/bin/bash\necho inputplumber 0.78.0\n' >"$R/usr/bin/inputplumber"; chmod +x "$R/usr/bin/inputplumber"
  ln -s "$HERE/mock" "$R/usr/bin/hhdctl"; : >"$R/usr/bin/hhd.steamos"
  printf 'HID_ID=0003:000028DE:00001205\nHID_NAME=Steam Controller (HHD)\n' >"$R/sys/class/hidraw/hidraw7/device/uevent"
  echo ayaneo_ec >"$R/sys/class/hwmon/hwmon5/name"; echo 1 >"$R/sys/class/hwmon/hwmon5/pwm1_enable"; echo 77 >"$R/sys/class/hwmon/hwmon5/pwm1"
  I=$R/sys/bus/i2c/devices/i2c-BMI0160:00/iio:device0; mkdir -p "$I"; for f in accel_x accel_y accel_z anglvel_x anglvel_y anglvel_z; do echo 0 >"$I/in_${f}_raw"; done
  mkdir -p "$R/proc" "$R/sys/kernel/debug/dri/0" "$R/run/ayaneo-standby"; echo "amdgpu 1 0 - Live 0x0" >"$R/proc/modules"; echo 0 >"$R/sys/kernel/debug/dri/0/amdgpu_dm_disable_hpd"
  echo enabled >"$S/ro"; echo 333 >"$S/free"; echo 7.2-1 >"$S/repo-version"; echo good >"$S/download"; echo 0C700E8E7EC1F5A7FB529FA >"$S/ec-version"
  printf 'linux-neptune-72\ndkms\n' >"$S/pkgs"; echo "hhd@$(id -un).service" >"$S/active"
  printf 'inputplumber.service\ninputplumber.socket\n' >"$S/masked"; : >"$S/dkms"; : >"$S/enabled"
  printf '%s\n' controllers.handheld.controller_mode.mode=hori_steam shortcuts.controller.xbox_b=hhd_expanded shortcuts.controller.xbox_y=tdp_cycle \
    shortcuts.controller.allow_select=True hhd.settings.powerbuttond=True tdp.qam.fan.mode=disabled >"$S/hhd"
}
run() { PATH="$BIN:$PATH" /bin/bash "$HERE/../install.sh" "$@" >"$S/out" 2>&1 </dev/null; RC=$?; }
hhd() { sed -n "s/^$1=//p" "$S/hhd" | tail -1; }
ok() { if "${@:2}"; then printf 'ok    %s: %s\n' "$LAST" "$1"; else printf 'FAIL  %s: %s\n' "$LAST" "$1"; sed 's/^/        /' "$S/out" | tail -25; BAD=$((BAD + 1)); fi; }
eq() { [ "$1" = "$2" ]; }
says() { grep -q -- "$1" "$S/out"; }
untouched() { [ -z "$(find "$R/etc" -type f ! -name os-release ! -name pacman.conf)" ] && ! grep -qsE '^(dkms (install|remove)|modprobe|pacman (--config|-R))' "$S/calls"; }
ours() { find "$R/etc" "$R/home/.local/share" "$R/home/.config" -type f ! -name os-release ! -name pacman.conf 2>/dev/null | wc -l | tr -d ' '; }

fresh "wrong model"; echo "ROG Ally" >"$R/sys/class/dmi/id/product_name"; run; ok "refuses" eq $RC 1; ok "changes nothing" untouched
fresh "wrong system"; echo 'ID=arch' >"$R/etc/os-release"; run; ok "refuses" eq $RC 1; ok "changes nothing" untouched
fresh "game running"; : >"$S/game"; run; ok "refuses" eq $RC 1; ok "changes nothing" untouched
fresh "check"; run --check; ok "succeeds" eq $RC 0; ok "changes nothing" untouched; ok "lists all modules" eq "$(grep -c 'not installed' "$S/out")" 9

fresh "full install"; run; ok "succeeds" eq $RC 0; ok "asks for a full restart" says "Shut the device down"; ok "write protection is on again" eq "$(cat "$S/ro")" enabled
ok "never wrote to the read-only partition" test ! -e "$S/violations"
ok "lights go dark" grep -q '\[off\]' "$R/sys/class/leds/ayaneo:rgb:joystick_rings/suspend_mode"
ok "own dkms.conf, not the downloaded one" grep -q '^PACKAGE_VERSION="0.3.5.eb849d5"' "$R/usr/src/ayaneo-platform-0.3.5.eb849d5/dkms.conf"
ok "controller moved to InputPlumber" eq "$(hhd controllers.handheld.controller_mode.mode)" disabled
ok "vibration strength 7" eq "$(cat "$R/etc/ayaneo-haptics/level")" "4 7 34 0 100"
ok "built-in pad stays hidden after sleep" grep -qs 'TEST=="/sys/fs/cgroup/system.slice/inputplumber.service".*MODE:="0000"' "$R/etc/udev/rules.d/72-ayaneo-hide-pad.rules"
ok "fan curve on" eq "$(hhd tdp.qam.fan.mode)" manual_edge
ok "update keep list is complete" eq "$(grep -c ^/etc "$R/etc/atomic-update.conf.d/ayaneo-2s.conf")" 18
EC=$R/usr/lib/modules/$K/updates/ayaneo-2s/ayaneo-ec.ko
ok "corrected battery driver built" grep -qs AYANEO2S "$EC"; ok "SteamOS' own driver file stays" test -e "$R/usr/lib/modules/$K/kernel/drivers/platform/x86/ayaneo-ec.ko.zst"
ok "build folder is gone" test ! -e "$R/run/ayaneo-ec-build"; ok "asks for a restart" says "starts with the next restart"
echo 80 >"$R/etc/ayaneo-charge/limit"
cp "$R/home/.local/state/ayaneo-2s/controller-before" "$S/before"; F1=$(ours)
LAST="second run"; run --vibration-strength 40; ok "succeeds" eq $RC 0; ok "same files" eq "$(ours)" "$F1"; ok "strength changed" eq "$(cat "$R/etc/ayaneo-haptics/level")" "25 40 100 0 100"
ok "remembered state is untouched" cmp -s "$S/before" "$R/home/.local/state/ayaneo-2s/controller-before"
LAST="third run"; run vibration; ok "keeps the chosen strength" eq "$(cat "$R/etc/ayaneo-haptics/level")" "25 40 100 0 100"
run --vibration-strength 0 vibration; ok "0 means off" eq "$(cat "$R/etc/ayaneo-haptics/level")" "0 0 1 0 0"; run vibration; ok "off stays off" eq "$(cat "$R/etc/ayaneo-haptics/level")" "0 0 1 0 0"
LAST="update of an older installation"; rm "$R/etc/udev/rules.d/72-ayaneo-hide-pad.rules"; run --check; ok "says that it is outdated" says "controller *outdated"
run controller; ok "succeeds" eq $RC 0; ok "adds the rule" test -e "$R/etc/udev/rules.d/72-ayaneo-hide-pad.rules"; ok "controller did not restart" says "already active"
echo 'ATTRS{phys}=="usb-0000:c4:00.3-4/input0", MODE:="0000"' >"$R/etc/udev/rules.d/72-ayaneo-hide-pad.rules"; run --check; ok "notices the first version of the rule" says "controller *outdated"
run controller; ok "asks for no restart" eq "$(grep -c 'Shut the device down' "$S/out")" 0; ok "replaces it" grep -q 'DEVPATH=="\*/0000:c4:00.3/usb' "$R/etc/udev/rules.d/72-ayaneo-hide-pad.rules"
LAST="check after a SteamOS update"; mv "$EC" "$S/ec"; run --check; ok "says that the driver is missing" says "charge *driver missing"
mv "$S/ec" "$EC"; ok "chosen charge limit is kept" eq "$(cat "$R/etc/ayaneo-charge/limit")" 80
echo tdp.amd_energy.gpu_freq.mode=manual >>"$S/hhd"
LAST="uninstall"; run --uninstall; ok "GPU clock is free again" eq "$(hhd tdp.amd_energy.gpu_freq.mode)" auto; ok "battery driver removed" test ! -e "$EC"; ok "succeeds" eq $RC 0; ok "no file left" eq "$(ours)" 0; ok "write protection is on again" eq "$(cat "$S/ro")" enabled
ok "controller back at HHD" eq "$(hhd controllers.handheld.controller_mode.mode)" hori_steam; ok "button setting restored" eq "$(hhd hhd.settings.powerbuttond)" true
ok "InputPlumber masked as before" grep -qx inputplumber.service "$S/masked"; ok "fan back at the firmware" eq "$(hhd tdp.qam.fan.mode)" disabled
ok "packages as before" eq "$(sort "$S/pkgs" | xargs)" "dkms linux-neptune-72"; ok "no kernel module left" test ! -s "$S/dkms"

fresh "write protection was off"; echo disabled >"$S/ro"; run tdp; ok "stays off" eq "$(cat "$S/ro")" disabled
fresh "pacman wants an upgrade"; echo dkms >"$S/upgrade"; run tdp; ok "refuses" eq $RC 1; ok "installs nothing" untouched; ok "says why" says "would replace the installed package dkms"
fresh "pacman wants a kernel"; echo linux-neptune-73 >"$S/upgrade"; run tdp; ok "refuses" eq $RC 1; ok "installs nothing" untouched
fresh "headers do not match"; echo 7.3-1 >"$S/repo-version"; run tdp; ok "refuses" eq $RC 1; ok "installs nothing" untouched
fresh "disk full"; echo 100 >"$S/free"; run tdp; ok "refuses" eq $RC 1; ok "installs nothing" untouched
fresh "driver build fails"; echo ayaneo-platform >"$S/dkms-fail"; run; ok "reports it" eq $RC 1; ok "names the module" says "leds *FAILED"; ok "write protection is on again" eq "$(cat "$S/ro")" enabled; ok "other modules still installed" says "vibration *ok"
fresh "manipulated driver download"; echo evil >"$S/download"; run leds; ok "refuses" eq $RC 1; ok "nothing in /usr/src" test ! -e "$R/usr/src/ayaneo-platform-0.3.5.eb849d5"
fresh "manipulated battery driver download"; echo evil >"$S/download"; run charge; ok "refuses" eq $RC 1; ok "installs no driver" test ! -e "$R/usr/lib/modules/$K/updates"; ok "no service" untouched
fresh "SteamOS ships another battery driver"; echo ABC >"$S/ec-version"; run charge; ok "refuses" eq $RC 1; ok "changes nothing" untouched; ok "says why" says "ships another version"
fresh "battery driver build fails"; : >"$S/make-fails"; run charge; ok "reports it" eq $RC 1; ok "installs no driver" test ! -e "$R/usr/lib/modules/$K/updates"; ok "write protection is on again" eq "$(cat "$S/ro")" enabled
fresh "kernel already knows the 2S"; : >"$R/sys/class/power_supply/BAT0/charge_behaviour"; echo ABC >"$S/ec-version"; run charge; ok "succeeds" eq $RC 0; ok "builds nothing" test ! -e "$R/usr/lib/modules/$K/updates"; ok "Steam has the setting" says "offers the charge limit"
fresh "HHD keeps the controller"; : >"$S/hhd-stuck"; run controller; ok "reports it" eq $RC 1; ok "old mode restored" eq "$(hhd controllers.handheld.controller_mode.mode)" hori_steam; ok "InputPlumber stays masked" grep -qx inputplumber.service "$S/masked"
fresh "InputPlumber finds no controller"; : >"$S/no-pad"; run controller; ok "reports it" eq $RC 1; ok "old mode restored" eq "$(hhd controllers.handheld.controller_mode.mode)" hori_steam
fresh "controller lost after the vibration change"; run controller; : >"$S/no-return"; run vibration; ok "reports it" eq $RC 1; ok "removed again" test ! -e "$R/etc/ayaneo-haptics"
fresh "no HHD"; : >"$S/active"; run; ok "reports it" eq $RC 1; ok "explains it" says "Handheld Daemon (HHD) is not installed"; ok "lights still work" says "leds *ok"
fresh "silent motion sensor"; run sensor; ok "succeeds" eq $RC 0; ok "keeps both drivers away" eq "$(grep -c ^blacklist "$R/etc/modprobe.d/ayaneo-silent-sensor.conf")" 2; ok "unloads them" grep -q "^modprobe -r bmi160_i2c bmi270_i2c" "$S/calls"
fresh "working motion sensor"; echo 16384 >"$R/sys/bus/i2c/devices/i2c-BMI0160:00/iio:device0/in_accel_z_raw"; run sensor; ok "succeeds" eq $RC 0; ok "leaves it alone" untouched; ok "says so" says "nothing to do"; run --check; ok "shows it as not needed" says "sensor *not needed"
fresh "uninstall without install"; run --uninstall; ok "succeeds" eq $RC 0; ok "HHD keeps the controller" eq "$(hhd controllers.handheld.controller_mode.mode)" hori_steam
fresh "bad strength"; run --vibration-strength 101 vibration; ok "refuses" eq $RC 2; ok "changes nothing" test ! -e "$S/calls"
fresh "bad argument"; run nonsense; ok "refuses" eq $RC 2; ok "changes nothing" test ! -e "$S/calls"

fresh "fan helper"; P=$R/sys/class/hwmon/hwmon5; /bin/bash "$HERE/../src/fan-sleep.sh" before; ok "firmware during sleep" eq "$(cat "$P/pwm1_enable")" 2
echo 160 >"$P/pwm1"; /bin/bash "$HERE/../src/fan-sleep.sh" after; ok "curve and speed return" eq "$(cat "$P/pwm1_enable") $(cat "$P/pwm1")" "1 77"
echo 2 >"$P/pwm1_enable"; /bin/bash "$HERE/../src/fan-sleep.sh" before; /bin/bash "$HERE/../src/fan-sleep.sh" after; ok "leaves automatic mode alone" eq "$(cat "$P/pwm1_enable")" 2

fresh "standby helper"; P=$R/sys/kernel/debug/dri/0/amdgpu_dm_disable_hpd; G=$HERE/../src/standby-guard.sh; FAKE=$W/aya/fake; mkdir -p "$FAKE" "$R/sys/class/drm/card0-DP-2" "$R/proc/7"
/bin/bash "$G" before; ok "display detection off for sleep" eq "$(cat "$P")" 1; /bin/bash "$G" after; ok "on again after sleep" eq "$(cat "$P")" 0
: >"$R/run/ayaneo-standby/hold"; /bin/bash "$G" before; /bin/bash "$G" after; ok "stays off while the guard holds it" eq "$(cat "$P")" 1
/bin/bash "$G" release; ok "stopping the guard switches it on" eq "$(cat "$P")" 0
# The fake sleep notes the switch each time, and "a" if the ports were asked. It runs the next line of "steps" and ends the loop when none is left.
cat >"$FAKE/sleep" <<'X'
#!/bin/bash
S=$AYA_TEST_ROOT/state D=$AYA_TEST_ROOT/sys/kernel/debug/dri/0; q=''; [ -s "$D/DP-2/trigger_hotplug" ] && q=a; : >"$D/DP-2/trigger_hotplug"
echo "$(cat "$D/amdgpu_dm_disable_hpd")$q" >>"$S/sleeps"
[ -s "$S/steps" ] || exit 1
l=$(head -1 "$S/steps"); sed -i.x 1d "$S/steps"; cd "$AYA_TEST_ROOT" && eval "$l"; exit 0
X
printf '#!/bin/bash\necho "S kworker/1:0H-events_highpri"\n' >"$FAKE/ps"; printf '#!/bin/bash\necho "${AYA_TEST_STATE:-running}"\n' >"$FAKE/systemctl"; chmod +x "$FAKE"/*
watch() { rm -f "$S/sleeps"; echo 0 >"$P"; : >"$R/$E/trace"; printf '%s\n' "$@" >"$S/steps"; PATH="$FAKE:$PATH" /bin/bash "$G" watch >"$S/out" 2>&1; }
switch() { eq "$(xargs <"$S/sleeps")" "$1"; }
DP=sys/class/drm/card0-DP-2/status USB=sys/bus/usb/devices AC=sys/class/power_supply/ACAD/online E=sys/kernel/tracing/instances/ayaneo-display D=sys/kernel/debug/dri/0
mkdir -p "$R/$USB/1-4" "$R/$USB/1-2" "$R/$USB/usb1" "$R/sys/class/power_supply/ACAD" "$R/sys/class/power_supply/pad" "$R/$D/DP-2" "$R/$E/events/amdgpu/amdgpu_iv"
echo disconnected >"$R/$DP"; echo fixed >"$R/$USB/1-4/removable"; echo unknown >"$R/$USB/usb1/removable"; echo 0 >"$R/$AC"; echo Mains >"$R/${AC%online}type"; : >"$R/$D/DP-2/trigger_hotplug"
# events NUMBER PORT adds display events to the kernel's record, 1 is a plug at port 2, 7 a short signal there
events() { local i; for ((i = 0; i < $1; i++)); do echo " <idle>-0 [013] d.h1. 12.3: amdgpu_iv: ih:0 client_id:4 src_id:9 ring:0 vmid:0 timestamp: 5 pasid:0 src_data: 0000000$2 00000000 00000000 00000000"; done; }
events 30 7 >"$S/flood"; events 3 1 >"$S/few"; FEW="cat state/few >>$E/trace" FLOOD="cat state/flood >>$E/trace"
watch : :; ok "nothing plugged in: events are ignored" switch "1 1 1"
watch "rm $USB/1-4/removable" "echo fixed >$USB/1-4/removable" :; ok "the built-in pad coming back changes nothing" switch "1 1 1 1"
watch "echo 1 >$AC" : "echo connected >$DP" : "echo disconnected >$DP" : : : :; echo 0 >"$R/$AC"
ok "charger with a screen: asks, listens, asks again when it is gone" switch "1 1a 1 0 0 1a 1 1a 1 1"
watch "echo unknown >$USB/1-2/removable" : : : :; rm "$R/$USB/1-2/removable"; ok "USB device without a screen: asks twice" switch "1 1a 1 1a 1 1"
echo Battery >"$R/sys/class/power_supply/pad/type"; watch "echo 1 >sys/class/power_supply/pad/online" :; ok "battery of a wireless controller: no question" switch "1 1 1"
echo connected >"$R/$DP"; watch :; ok "screen at start: listens" switch "0 0"; echo disconnected >"$R/$DP"
watch "$FEW" "$FEW" "$FEW" : : : : : : : : : :; ok "a few events: asks twice, then again after a minute" switch "1 1a 1 1a 1 1 1 1 1 1 1 1 1 1a"
watch "$FLOOD" "$FLOOD" :; ok "a flood of events: no question" switch "1 1 1 1"
watch "$FLOOD" : : : : : : : : : : :; ok "names the port in the log" says "^30 display events in a minute: port 2 signal 30, 0 jobs waiting"; ok "counts from zero again" test ! -s "$R/$E/trace"
watch "$FEW" "$FEW" "$FEW" "$FEW" "$FEW" "$FEW" "$FEW" "$FLOOD" : : : :; ok "names plug and signal" says "^51 display events in a minute: port 2 plug 21, port 2 signal 30, 0 jobs"
watch "printf '\nMST topology for connector 5\n' >$D/amdgpu_mst_topology" : ": >$D/amdgpu_mst_topology" :; ok "dock for several screens: listens without a screen" switch "1 0 0 1a 1"
watch "echo 0 >$D/amdgpu_dm_disable_hpd" :; ok "corrects the switch if something else changed it" switch "1 1 1"
ok "records only display events" eq "$(cat "$R/$E/events/amdgpu/amdgpu_iv/filter")" "client_id == 4 && src_id == 9"
echo 1 >"$P"; AYA_TEST_STATE=stopping PATH="$FAKE:$PATH" /bin/bash "$G" release; ok "shutdown: stays off" eq "$(cat "$P")" 1
PATH="$FAKE:$PATH" /bin/bash "$G" release; ok "stopped by hand: on again" eq "$(cat "$P")" 0

[ $BAD = 0 ] && echo "ALL OK" || echo "$BAD FAILED"
exit $((BAD > 0))
