#!/bin/bash
# Runs install.sh against a fake device in a temporary folder. Needs neither root nor an AYANEO.   bash tests/run.sh
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd) K=$(uname -r) N=0 BAD=0
W=$(mktemp -d "${TMPDIR:-/tmp}/aya-test.XXXXXX"); trap 'rm -rf "${W:?}/aya"; rmdir "$W"' EXIT
BIN=$W/aya/bin; mkdir -p "$BIN"
for c in steamos-readonly pgrep df depmod sleep python3 sha256sum curl sync chown pacman pacman-key pacman-conf dkms modinfo patch bwrap insmod modprobe udevadm systemctl busctl hhdctl flock nproc steamosctl journalctl; do ln -s "$HERE/mock" "$BIN/$c"; done
export AYA_TEST_STEP=0
CO=controllers.handheld.controller_mode.mode

fresh() { # a new 2S with nothing but SteamOS: InputPlumber runs, SteamOS' own fan driver, write protection on
  N=$((N + 1)); R=$W/aya/$N; S=$R/state; export AYA_TEST_ROOT=$R; LAST=$1 B=$R/home/.ayaneo-2s D=$R/home/.ayaneo-2s/drivers/$K
  mkdir -p "$S" "$R"/{home,etc,run,proc} "$R/usr/bin" "$R/usr/src" "$R/usr/share/inputplumber/devices" "$R/sys/class/dmi/id" "$R"/sys/class/hwmon/hwmon{5,6} "$R/usr/lib/modules/$K/kernel/drivers/platform/x86" "$R/sys/class/power_supply/BAT0"
  echo "AYANEO 2S" >"$R/sys/class/dmi/id/product_name"; echo 'ID=steamos' >"$R/etc/os-release"; printf '[options]\nCheckSpace\n' >"$R/etc/pacman.conf"
  echo linux-neptune-72 >"$R/usr/lib/modules/$K/pkgbase"; : >"$R/usr/lib/modules/$K/kernel/drivers/platform/x86/ayaneo-ec.ko.zst"
  printf 'product_name: AYANEO 2S\nphys_path: usb-0000:c4:00.3-4/input0\n' >"$R/usr/share/inputplumber/devices/50-ayaneo_2s.yaml"
  printf '#!/bin/bash\necho inputplumber 0.78.0\n' >"$R/usr/bin/inputplumber"; chmod +x "$R/usr/bin/inputplumber"
  echo ayaneo_ec >"$R/sys/class/hwmon/hwmon5/name"; echo 2 >"$R/sys/class/hwmon/hwmon5/pwm1_enable"; echo amdgpu >"$R/sys/class/hwmon/hwmon6/name"; echo 6000000 >"$R/sys/class/hwmon/hwmon6/power1_average"
  I=$R/sys/bus/i2c/devices/i2c-BMI0160:00/iio:device0; mkdir -p "$I"; for f in accel_x accel_y accel_z anglvel_x anglvel_y anglvel_z; do echo 0 >"$I/in_${f}_raw"; done
  mkdir -p "$R/sys/class/sound/hwC1D0" "$R/proc/asound/card1"; echo 0x1f660103 >"$R/sys/class/sound/hwC1D0/subsystem_id"; : >"$R/sys/class/sound/hwC1D0/reconfig"
  printf 'Node 0x15 [Pin Complex]\n  Control: name="Line Out Playback Switch"\nNode 0x1a [Pin Complex]\n  Control: name="Headphone Playback Switch"\n' >"$R/proc/asound/card1/codec#0"
  mkdir -p "$R/sys/class/drm/card0-eDP-1"; printf '\0\377\377\377\377\377\377\0\065\211 WUXGA' >"$R/sys/class/drm/card0-eDP-1/edid"
  mkdir -p "$R/sys/kernel/debug/dri/0" "$R/run/ayaneo-standby"; printf 'amdgpu 1 0 - Live 0x0\nayaneo_ec 1 0 - Live 0x0\n' >"$R/proc/modules"; echo 0 >"$R/sys/kernel/debug/dri/0/amdgpu_dm_disable_hpd"
  echo enabled >"$S/ro"; echo 9000 >"$S/free"; echo 7.2-1 >"$S/repo-version"; echo 0C700E8E7EC1F5A7FB529FA >"$S/ec-version"
  echo linux-neptune-72 >"$S/pkgs"; : >"$S/dkms"; : >"$S/masked"; echo inputplumber.service | tee "$S/enabled" >"$S/active"
  mkdir -p "$R/sys/class/hidraw/hidraw8/device" "$R/proc/42"; : >"$R/proc/42/maps"; printf 'HID_ID=0003:000028DE:00001205\nHID_NAME=Valve Software Steam Deck Controller\n' >"$R/sys/class/hidraw/hidraw8/device/uevent"
}
with_hhd() { # the usual community setup: Handheld Daemon runs everything, InputPlumber is masked
  rm "$R/sys/class/hidraw/hidraw8/device/uevent"; mkdir -p "$R/sys/class/hidraw/hidraw7/device"; printf 'HID_ID=0003:000028DE:00001205\nHID_NAME=Steam Controller (HHD)\n' >"$R/sys/class/hidraw/hidraw7/device/uevent"
  ln -s "$HERE/mock" "$R/usr/bin/hhdctl"; echo "hhd@$(id -un).service" | tee "$S/enabled" >"$S/active"; printf 'inputplumber.service\ninputplumber.socket\n' >"$S/masked"
  printf '%s\n' $CO=hori_steam shortcuts.controller.xbox_b=hhd_expanded shortcuts.controller.xbox_y=tdp_cycle shortcuts.controller.allow_select=True hhd.settings.powerbuttond=True >"$S/hhd"
}
version1() { # what the first version of this project left behind
  local l=$R/home/.local/state/ayaneo-2s o=$R/usr/lib/modules/$K/updates/ayaneo-2s
  mkdir -p "$l" "$o" "$R/usr/src/ayaneo-platform-0.3.5.eb849d5" "$R/home/.local/share/ayaneo-tdp" "$R/home/.config/systemd/user" "$R/etc/dbus-1/system.d" "$R/etc/steamos-manager/remotes.d" "$R/etc/ayaneo-fan"
  : >"$o/ayaneo-ec.ko"; echo ayaneo-platform/0.3.5.eb849d5 >"$S/dkms"; printf 'acpi_call-dkms\npahole\n' | tee "$l/packages" >>"$S/pkgs"; : >"$R/home/.local/share/ayaneo-tdp/bridge.py"; : >"$R/home/.config/systemd/user/ayaneo-tdp-bridge.service"
  echo user-ayaneo-tdp-bridge.service >>"$S/enabled"; echo v1 >"$R/etc/dbus-1/system.d/ayaneo-tdp.conf"; echo v1 >"$R/etc/steamos-manager/remotes.d/ayaneo-tdp.toml"; : >"$R/etc/ayaneo-fan/sleep.sh"
}
run() { PATH="$BIN:$PATH" /bin/bash "$HERE/../install.sh" "$@" >"$S/out" 2>&1 </dev/null; RC=$?; }
boot() { PATH="$BIN:$PATH" /bin/bash "$B/app/src/load-drivers.sh" >"$S/out" 2>&1; RC=$?; }
jack() { PATH="$BIN:$PATH" /bin/bash "$HERE/../src/headphones.sh" >"$S/out" 2>&1; RC=$?; }
repair() { PATH="$BIN:$PATH" /bin/bash "$B/app/install.sh" --repair >"$S/out" 2>&1 </dev/null; RC=$?; }
doctor() { HOME=$R/home PATH="$BIN:$PATH" "$HERE/../ayaneo-doctor" "$@" >"$S/out" 2>&1; RC=$?; }
running() { # values a healthy device shows while it runs
  local h=$R/sys/class/hwmon b=$R/sys/class/power_supply/BAT0 p=$R/sys/power; mkdir -p "$h/hwmon7" "$p/suspend_stats"
  echo k10temp >"$h/hwmon7/name"; echo 48000 >"$h/hwmon7/temp1_input"; echo 1600 >"$h/hwmon5/fan1_input"; echo 2.15_S20 >"$R/sys/class/dmi/id/bios_version"; echo "[s2idle]" >"$p/mem_sleep"
  echo 3600000000 >"$p/suspend_stats/last_hw_sleep"; echo 3 >"$p/suspend_stats/success"; echo 0 >"$p/suspend_stats/fail"
  echo 80 >"$b/capacity"; echo Discharging >"$b/status"; echo 50000000 >"$b/energy_full"; echo 51000000 >"$b/energy_full_design"
}
updated() { # a SteamOS update: other kernel, so no driver fits any more and none is loaded
  local n; for n in acpi_call ayaneo-ec ayaneo-platform; do rm -f "$R/home/.ayaneo-2s/drivers/$K/$n.ko"; done
  rm -f "$R/proc/acpi/call" "$R/sys/class/power_supply/BAT0/charge_behaviour" "$R/sys/class/leds/ayaneo:rgb:joystick_rings/suspend_mode"
  echo "amdgpu 1 0 - Live 0x0" >"$R/proc/modules"; echo none >"$R/sys/class/hwmon/hwmon5/name"; : >"$S/calls"
}
hhd() { sed -n "s/^$1=//p" "$S/hhd" | tail -1; }
ok() { if "${@:2}"; then printf 'ok    %s: %s\n' "$LAST" "$1"; else printf 'FAIL  %s: %s\n' "$LAST" "$1"; sed 's/^/        /' "$S/out" | tail -25; BAD=$((BAD + 1)); fi; }
eq() { [ "$1" = "$2" ]; }
no() { ! "$@"; }
says() { grep -q -- "$1" "$S/out"; }
active() { grep -qx "$1" "$S/active"; }
ran() { grep -q -- "$1" "$S/calls" 2>/dev/null; }
files() { find "$R/etc" "$R/home/.local/share" "$R/home/.config" "$B" -type f ! -name os-release ! -name pacman.conf 2>/dev/null; }
ours() { files | wc -l | tr -d ' '; }
untouched() { [ "$(ours)" = 0 ] && [ ! -e "$S/violations" ] && ! ran '^insmod'; }
driver() { [ -e "$D/$1.ko" ]; }
count() { find "$D" -name '*.ko' | wc -l | tr -d ' '; }
listed() { # a SteamOS update deletes every file in /etc that is not on the list
  local f; for f in $(cd "$R" && find etc -type f ! -name os-release ! -name pacman.conf ! -name ayaneo-2s.conf); do grep -qx "/$f" "$R/etc/atomic-update.conf.d/ayaneo-2s.conf" || { echo "not on the keep list: $f" >>"$S/out"; return 1; }; done; }

fresh "wrong model"; echo "ROG Ally" >"$R/sys/class/dmi/id/product_name"; run; ok "refuses" eq $RC 1; ok "changes nothing" untouched
fresh "wrong system"; echo 'ID=arch' >"$R/etc/os-release"; run; ok "refuses" eq $RC 1; ok "changes nothing" untouched
fresh "game running"; : >"$S/game"; run; ok "refuses" eq $RC 1; ok "changes nothing" untouched
fresh "already running"; : >"$S/locked"; run; ok "refuses" eq $RC 1; ok "changes nothing" untouched; ok "says why" says "already running"
fresh "check"; run --check; ok "succeeds" eq $RC 0; ok "changes nothing" untouched; ok "lists all modules" eq "$(grep -cE 'not installed|outdated' "$S/out")" 10

fresh "new device"; run; ok "succeeds" eq $RC 0; ok "asks for a full restart" says "Shut the device down"
ok "never touched the system partition" test ! -e "$S/violations"; ok "write protection never went off" no ran "steamos-readonly disable"
ok "three drivers built" eq "$(count)" 3; ok "build folder is gone" test ! -e "$B/build"
ok "drivers load at every start" grep -qx ayaneo-drivers.service "$S/enabled"; ok "SteamOS' own battery driver stays away" grep -q '^blacklist ayaneo_ec' "$R/etc/modprobe.d/ayaneo-ec.conf"
ok "power service runs" active ayaneo-tdp.service; ok "power limit back at 30 W after the check" eq "$(cat "$S/tdp")" 30; ok "tells what the chip took" says "the chip took 9 W under full load"
ok "fan service runs" active ayaneo-fan.service; ok "fan curve is there to edit" grep -q '^40:20' "$R/etc/ayaneo-fan/curve"
ok "units name the user" eq "$(cat "$R"/etc/systemd/system/ayaneo-{tdp,fan}.service | grep -cE "^(Conflicts|Before)=hhd@$(id -un).service")" 4
ok "lights go dark" grep -q '\[off\]' "$R/sys/class/leds/ayaneo:rgb:joystick_rings/suspend_mode"
ok "vibration strength 7" eq "$(cat "$R/etc/ayaneo-haptics/level")" "4 7 34 0 100"
ok "built-in pad stays hidden after sleep" grep -qs 'TEST=="/sys/fs/cgroup/system.slice/inputplumber.service".*MODE:="0000"' "$R/etc/udev/rules.d/72-ayaneo-hide-pad.rules"
ok "refresh rates for Steam" grep -q ayaneo_2s_wuxga "$R/home/.config/gamescope/scripts/ayaneo-2s.lua"
ok "every file survives a SteamOS update" listed; ok "copy for the repair" cmp -s "$HERE/../install.sh" "$B/app/install.sh"; ok "remembers the modules" eq "$(xargs <"$B/modules")" "controller tdp vibration fan charge leds standby sensor display headphones"
run --check; ok "battery driver waits for the restart" says "charge *needs restart"; echo "amdgpu 1 0 - Live 0x0" >"$R/proc/modules"; boot
jack; ok "headphone jack gets its own volume" eq $RC 0; run --check; ok "after it everything is installed" eq "$(grep -c ' installed ' "$S/out")" 10; ok "check complains about nothing" no says "outdated\|not installed\|needs restart\|missing"
LAST="doctor on a healthy device"; running; doctor; ok "finds no problem" says "No problem found"; ok "says so to scripts" eq $RC 0; ok "knows the fan" says "1600 rpm at 48 °C, controlled by this package"; ok "tells that the sensor is dead" says "gave no values with either driver"
LAST="doctor finds"; echo 2 >"$R/sys/class/hwmon/hwmon5/pwm1_enable"; doctor; ok "a fan without the curve" says "^PROBLEM Fan: .*the firmware controls it"; ok "says so to scripts" eq $RC 1; echo 1 >"$R/sys/class/hwmon/hwmon5/pwm1_enable"
sed -i.x '/^ayaneo-tdp.service$/d' "$S/active"; doctor; ok "a dead power service" says "power limit does not run"; echo ayaneo-tdp.service >>"$S/active"
mv "$R/sys/class/hidraw/hidraw8/device/uevent" "$S/uevent"; doctor; ok "a missing controller" says "Steam sees no Steam Deck controller"; mv "$S/uevent" "$R/sys/class/hidraw/hidraw8/device/uevent"
printf 'amdgpu: GPU reset begin!\nnvme: I/O error\n' >"$S/journal"; doctor; ok "a hung graphics chip" says "graphics chip hung (1 messages)"
LAST="report for an issue"; printf 'host aa:bb:cc:dd:ee:ff at 192.168.1.20 in /home/someone/x, id 12345678-1234-1234-1234-123456789abc\n' >"$S/journal"; doctor --report; F=$R/home/ayaneo-report.txt; ok "writes a file" test -s "$F"
ok "without addresses, names and ids" no grep -qE 'aa:bb|192\.168|someone|12345678-' "$F"; ok "with the state of the modules" grep -q "Module tdp: installed" "$F"; rm "$F" "$S/journal"
echo 80 >"$R/etc/ayaneo-charge/limit"; echo "40:25 60:40 70:60 90:100" >"$R/etc/ayaneo-fan/curve"; F1=$(ours); : >"$S/calls"
LAST="second run"; run --vibration-strength 40; ok "succeeds" eq $RC 0; ok "same files" eq "$(ours)" "$F1"; ok "strength changed" eq "$(cat "$R/etc/ayaneo-haptics/level")" "25 40 100 0 100"
ok "builds and downloads nothing again" no ran '^curl\|^bwrap'; ok "chosen charge limit is kept" eq "$(cat "$R/etc/ayaneo-charge/limit")" 80; ok "own fan curve is kept" eq "$(cat "$R/etc/ayaneo-fan/curve")" "40:25 60:40 70:60 90:100"
LAST="third run"; run vibration; ok "keeps the chosen strength" eq "$(cat "$R/etc/ayaneo-haptics/level")" "25 40 100 0 100"; ok "still knows all modules" eq "$(wc -w <"$B/modules" | tr -d ' ')" 10
run --vibration-strength 0 vibration; ok "0 means off" eq "$(cat "$R/etc/ayaneo-haptics/level")" "0 0 1 0 0"; run vibration; ok "off stays off" eq "$(cat "$R/etc/ayaneo-haptics/level")" "0 0 1 0 0"
echo 'ATTRS{phys}=="usb-0000:c4:00.3-4/input0", MODE:="0000"' >"$R/etc/udev/rules.d/72-ayaneo-hide-pad.rules"; run --check; ok "notices the first version of the rule" says "controller *outdated"
run controller; ok "asks for no restart" no says "Shut the device down"; ok "replaces it" grep -q 'DEVPATH=="\*/0000:c4:00.3/usb' "$R/etc/udev/rules.d/72-ayaneo-hide-pad.rules"
LAST="next start"; echo "amdgpu 1 0 - Live 0x0" >"$R/proc/modules"; : >"$S/calls"; boot; ok "succeeds" eq $RC 0; ok "loads all three drivers" eq "$(grep -c '^insmod' "$S/calls")" 3; ok "what they need comes first" ran "^modprobe led-class-multicolor"
boot; ok "a second time loads nothing twice" eq "$(grep -c '^insmod' "$S/calls")" 3

LAST="start after a SteamOS update"; updated; boot; ok "reports the missing drivers" eq $RC 1; doctor; ok "doctor explains the wait" says "built again as soon as there is an internet connection"
ok "SteamOS' own fan driver takes over at once" grep -qx ayaneo_ec "$R/sys/class/hwmon/hwmon5/name"
: >"$S/offline"; repair; ok "without internet: tries again later" eq $RC 75; ok "says so" says "no connection"
rm "$S/offline"; echo 1 >"$S/metered"; repair; ok "phone hotspot: waits" eq $RC 75; ok "loads nothing there" no ran "^pacman --config"
rm "$S/metered"; repair; ok "repairs itself" eq $RC 0; ok "all drivers are back" eq "$(count)" 3; ok "lights go dark again" grep -q '\[off\]' "$R/sys/class/leds/ayaneo:rgb:joystick_rings/suspend_mode"
ok "still nothing on the system partition" test ! -e "$S/violations"; ok "leaves the vibration alone" no ran " gcc -O2"; ok "log is not in the user's folder" test -s "$B/state/install.log"
ok "no power test in the background" no ran "set-property"
updated; echo acpi_call >"$S/make-fails"; repair; ok "build fails: reports it" eq $RC 1; ok "the other drivers work" driver ayaneo-platform; : >"$S/calls"; repair; ok "does not load 220 MB again and again" no ran "^pacman --config"
rm "$S/make-fails"; run; ok "by hand it tries again" eq $RC 0; ok "and works" driver acpi_call; ok "forgets the failure" test ! -e "$B/state/failed"
updated; for n in old before; do mkdir -p "$B/drivers/$n"; : >"$B/drivers/$n/acpi_call.ko"; done; touch -t 202601010000 "$B/drivers/old"; repair; ok "keeps the drivers of the kernel before" test -e "$B/drivers/before/acpi_call.ko"; ok "clears older ones" test ! -e "$B/drivers/old"
rm "$B/drivers/before/acpi_call.ko"; rmdir "$B/drivers/before"
updated; : >"$S/breaks-off"; repair; ok "download breaks off: tries again later" eq $RC 75; ok "keeps what it has" test -e "$B/build/cache/gcc.pkg"; ok "does not count as a failure" test ! -e "$B/state/failed"; rm "$S/breaks-off"; repair; ok "then goes on" eq $RC 0; ok "and cleans up" test ! -e "$B/build"
: >"$D/acpi_call.ko"; run tdp; ok "half a driver after a power cut is built again" test -s "$D/acpi_call.ko"
echo "amdgpu 1 0 - Live 0x0" >"$R/proc/modules"; echo ayaneo-ec >"$S/load-fails"; boot; ok "a battery driver that does not load: SteamOS' own runs the fan" ran "^modprobe ayaneo_ec"; ok "and the repair is asked" eq $RC 1; rm "$S/load-fails"
echo "amdgpu 1 0 - Live 0x0" >"$R/proc/modules"; cp "$B/wanted" "$S/wanted"; grep -v ayaneo-ec "$S/wanted" >"$B/wanted"; : >"$S/calls"; boot; ok "SteamOS went back to an older image: the fan driver is loaded" ran "^modprobe ayaneo_ec"; ok "the repair is asked too" eq $RC 1; cp "$S/wanted" "$B/wanted"; boot

LAST="remove one module"; run --uninstall leds; ok "succeeds" eq $RC 0; ok "its driver is gone" no driver ayaneo-platform; ok "the others stay" driver acpi_call; ok "remembers the rest" no grep -qw leds "$B/modules"
LAST="uninstall"; run --uninstall; ok "succeeds" eq $RC 0; ok "no file left" eq "$(ours)" 0; ok "nothing left in /home" test ! -e "$B"; ok "InputPlumber still runs the controller" active inputplumber.service
ok "firmware runs the fan" eq "$(cat "$R/sys/class/hwmon/hwmon5/pwm1_enable")" 2; ok "write protection never went off" no ran "steamos-readonly disable"; ok "our services are off" no grep -q ayaneo "$S/enabled"

fresh "device with Handheld Daemon"; with_hhd; run; ok "succeeds" eq $RC 0; ok "controller moved to InputPlumber" eq "$(hhd $CO)" disabled; ok "Handheld Daemon is off" no active "hhd@$(id -un).service"
ok "says that it is not deleted" says "switched off, not deleted"; ok "power service runs" active ayaneo-tdp.service; ok "fan service runs" active ayaneo-fan.service
cp "$R/home/.local/state/ayaneo-2s/controller-before" "$S/before"; run; ok "second run succeeds" eq $RC 0; ok "remembered state is untouched" cmp -s "$S/before" "$R/home/.local/state/ayaneo-2s/controller-before"
LAST="uninstall, back to Handheld Daemon"; run --uninstall; ok "succeeds" eq $RC 0; ok "it runs again" active "hhd@$(id -un).service"; ok "with the controller" eq "$(hhd $CO)" hori_steam; ok "button setting restored" eq "$(hhd hhd.settings.powerbuttond)" true
ok "InputPlumber masked as before" grep -qx inputplumber.service "$S/masked"; ok "no file left" eq "$(ours)" 0
fresh "remove only the controller, then the rest"; with_hhd; run; run --uninstall controller; ok "InputPlumber keeps it for now" active inputplumber.service; run --uninstall; ok "in the end Handheld Daemon has it" eq "$(hhd $CO)" hori_steam; ok "and runs" active "hhd@$(id -un).service"
fresh "remove only tdp"; with_hhd; run; run --uninstall tdp; ok "succeeds" eq $RC 0; ok "Handheld Daemon runs again" active "hhd@$(id -un).service"; ok "the fan curve goes with it" no active ayaneo-fan.service; ok "says why" says "controls the fan as well"; ok "remembers the rest" eq "$(xargs <"$B/modules")" "controller vibration charge leds standby sensor display headphones"
fresh "remove only tdp, never had Handheld Daemon"; run; run --uninstall tdp; ok "the fan curve stays" active ayaneo-fan.service
fresh "interrupted in the middle"; with_hhd; printf 'kill -TERM "$PPID" 2>/dev/null; kill -TERM "$(cat "$S/pid")"\n' >"$S/on-fan"
PATH="$BIN:$PATH" /bin/bash -c 'echo $$ >"$1/pid"; exec /bin/bash "$2"' x "$S" "$HERE/../install.sh" >"$S/out" 2>&1 </dev/null; RC=$?; ok "stops" eq $RC 130; ok "says how to go on" says "Run the same command again"
ok "the copy for the repair is there" test -x "$B/app/install.sh"; ok "knows what was begun" eq "$(xargs <"$B/modules")" "controller tdp vibration fan"; ok "the files survive a SteamOS update" listed; rm "$S/on-fan"; repair; ok "the repair finishes it" eq $RC 0; ok "fan service runs" active ayaneo-fan.service
run; ok "a second run too" eq $RC 0; ok "all modules" eq "$(wc -w <"$B/modules" | tr -d ' ')" 10
fresh "interrupted during the check of the limit"; echo 30 >"$S/tdp"; echo ayaneo-tdp.service >>"$S/active"; : >"$S/calls"
PATH="$BIN:$PATH" AYA_TEST_STEP=9 /bin/bash -c 'MODE=install; . "$1/lib/common.sh"; . "$1/lib/drivers.sh"; . "$1/modules/tdp.sh"; sleep() { /bin/sleep "$1"; }; tdp_proof' x "$HERE/.." >"$S/out" 2>&1 & X=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do /bin/sleep 0.3; [ "$(cat "$S/tdp")" = 8 ] && break; done; ok "the check is running" eq "$(cat "$S/tdp")" 8; /bin/sleep 0.5; ok "under load" pgrep -f 'SECONDS -lt 15'; kill -TERM $X; pkill -P $X sleep; wait $X; RC=$?
ok "ends at once" eq $RC 130; ok "limit is back" eq "$(cat "$S/tdp")" 30; ok "no load left" no pgrep -f 'SECONDS -lt 15'
fresh "Handheld Daemon is gone at uninstall"; with_hhd; run; rm "$R/usr/bin/hhdctl"; : >"$S/hhd-gone"; run --uninstall; ok "InputPlumber keeps the controller" active inputplumber.service
fresh "only the fan, Handheld Daemon runs"; with_hhd; run fan; ok "refuses" eq $RC 1; ok "explains it" says "Install the module tdp as well"; ok "changes nothing" eq "$(files | grep -c ayaneo-fan)" 0
fresh "only tdp, Handheld Daemon has the controller"; with_hhd; run tdp; ok "refuses" eq $RC 1; ok "it keeps running" active "hhd@$(id -un).service"

fresh "update from version 1"; with_hhd; version1; run --check; ok "says that it is outdated" eq "$(grep -cE '^(tdp|fan) *outdated' "$S/out")" 2
run; ok "succeeds" eq $RC 0; ok "old bridge is gone" test ! -e "$R/home/.local/share/ayaneo-tdp"; ok "new connection to Steam" grep -q org.ayaneo2s.Power "$R/etc/steamos-manager/remotes.d/ayaneo-tdp.toml"
ok "old fan helper is gone" test ! -e "$R/etc/ayaneo-fan/sleep.sh"; ok "leaves the system partition alone" no ran "steamos-readonly disable"
run --uninstall; ok "uninstall clears version 1 too" test ! -e "$R/usr/lib/modules/$K/updates/ayaneo-2s"; ok "packages as before" eq "$(xargs <"$S/pkgs")" linux-neptune-72; ok "write protection is on again" eq "$(cat "$S/ro")" enabled; ok "no kernel module left" test ! -s "$S/dkms"
fresh "chip ignores the limit"; with_hhd; version1; : >"$S/tdp-ignored"; run; ok "reports it" eq $RC 1; ok "names the watts" says "took 33 W at a limit of 8 W"; ok "our service is off" no active ayaneo-tdp.service
ok "Handheld Daemon runs again" active "hhd@$(id -un).service"; ok "old connection to Steam is back" grep -qx v1 "$R/etc/steamos-manager/remotes.d/ayaneo-tdp.toml"; ok "fan stays with it too" says "fan *skipped"; ok "other modules still installed" says "vibration *ok"
fresh "power service does not start"; : >"$S/tdp-broken"; run tdp; ok "reports it" eq $RC 1; ok "leaves nothing behind" eq "$(files | grep -c ayaneo-tdp)" 0
fresh "fan service does not start"; : >"$S/fan-broken"; run fan; ok "reports it" eq $RC 1; ok "leaves nothing behind" eq "$(files | grep -c ayaneo-fan)" 0; ok "firmware runs the fan" eq "$(cat "$R/sys/class/hwmon/hwmon5/pwm1_enable")" 2

fresh "write protection was off"; echo disabled >"$S/ro"; run tdp; ok "stays off" eq "$(cat "$S/ro")" disabled
fresh "newer SteamOS already out"; echo 7.3-1 >"$S/repo-version"; run tdp; ok "succeeds" eq $RC 0; ok "gets the headers of the running kernel" ran "^pacman --config .* -U https://example.invalid/jupiter-3.9/linux-neptune-72-headers-7.2-1-x86_64.pkg.tar.zst"
fresh "no headers for this kernel"; echo 7.3-1 >"$S/repo-version"; : >"$S/no-headers"; run; ok "reports it" eq $RC 1; ok "says why" says "offers no headers for the running kernel"; ok "controller still works" says "controller *ok"; ok "SteamOS' own fan driver stays" test ! -e "$R/etc/modprobe.d/ayaneo-ec.conf"
fresh "offline"; : >"$S/offline"; run; ok "reports it" eq $RC 1; ok "says why" says "no connection to Valve"; ok "what needs no download is installed" says "fan *ok"
fresh "disk full"; echo 100 >"$S/free"; run tdp; ok "refuses" eq $RC 1; ok "installs nothing" no driver acpi_call; ok "says why" says "only 100 MB free"
fresh "driver build fails"; echo ayaneo-platform >"$S/make-fails"; run; ok "reports it" eq $RC 1; ok "names the module" says "leds *FAILED"; ok "other modules still installed" says "vibration *ok"; ok "points to the doctor" says "ayaneo-doctor"
fresh "driver does not load"; echo ayaneo-platform >"$S/load-fails"; run leds; ok "reports it" eq $RC 1; ok "will build it again" no driver ayaneo-platform; ok "leaves nothing behind" test ! -e "$B"
fresh "corrected battery driver does not load"; echo ayaneo-ec >"$S/load-fails"; echo "amdgpu 1 0 - Live 0x0" >"$R/proc/modules"; run charge; ok "reports it" eq $RC 1; ok "leaves nothing behind" eq "$(ours)" 0; ok "SteamOS' own fan driver is loaded" grep -q '^ayaneo_ec ' "$R/proc/modules"
fresh "SteamOS ships another battery driver"; echo ABC >"$S/ec-version"; run charge; ok "refuses" eq $RC 1; ok "changes nothing" untouched; ok "says why" says "ships another version"
fresh "kernel already knows the 2S"; : >"$R/sys/class/power_supply/BAT0/charge_behaviour"; echo ABC >"$S/ec-version"; run charge; ok "succeeds" eq $RC 0; ok "builds nothing" no ran '^bwrap'; ok "Steam has the setting" says "offers the charge limit"; run --check charge; ok "is installed" says "charge *installed"
fresh "Handheld Daemon keeps the controller"; with_hhd; : >"$S/hhd-stuck"; run controller; ok "reports it" eq $RC 1; ok "old mode restored" eq "$(hhd $CO)" hori_steam; ok "InputPlumber stays masked" grep -qx inputplumber.service "$S/masked"
fresh "InputPlumber finds no controller"; with_hhd; : >"$S/no-pad"; run controller; ok "reports it" eq $RC 1; ok "old mode restored" eq "$(hhd $CO)" hori_steam
fresh "controller lost after the vibration change"; : >"$S/no-return"; run vibration; ok "reports it" eq $RC 1; ok "removed again" test ! -e "$R/etc/ayaneo-haptics"
fresh "dead motion sensor"; run sensor; ok "succeeds" eq $RC 0; ok "keeps both drivers away" eq "$(grep -c ^blacklist "$R/etc/modprobe.d/ayaneo-silent-sensor.conf")" 2; ok "tried the other one first" ran "^modprobe bmi270_i2c"; ok "says that it is dead" says "cannot work on this device"
fresh "motion sensor with the wrong driver"; : >"$S/bmi260"; run sensor; ok "succeeds" eq $RC 0; ok "says that it works" says "motion sensor works"; ok "keeps only the wrong driver away" eq "$(grep ^blacklist "$R/etc/modprobe.d/ayaneo-silent-sensor.conf")" "blacklist bmi160_i2c"
fresh "working motion sensor"; echo -16384 >"$I/in_accel_z_raw"; run sensor; ok "succeeds" eq $RC 0; ok "leaves it alone" test ! -e "$R/etc/modprobe.d/ayaneo-silent-sensor.conf"; ok "says so" says "nothing to do"; run --check; ok "shows it as not needed" says "sensor *not needed"
fresh "headphone jack"; run headphones; ok "succeeds" eq $RC 0; ok "waits for the restart" says "next restart"; run --check headphones; ok "says so" says "needs restart"
jack; ok "works at the next start" eq $RC 0; ok "hides the wrong pin" eq "$(cat "$R/sys/class/sound/hwC1D0/user_pin_configs")" "0x1a 0x411111f0"; run --check headphones; ok "is installed" says "headphones *installed"; jack; ok "a second time does nothing" says "nothing to do"
fresh "headphone jack, no effect"; : >"$S/pin-ignored"; jack; ok "reports it" eq $RC 1; ok "puts the pin back" eq "$(cat "$R/sys/class/sound/hwC1D0/user_pin_configs")" "0x1a 0x0421111f"
fresh "headphone jack, sound chip busy"; rm "$R/sys/class/sound/hwC1D0/reconfig"; mkdir "$R/sys/class/sound/hwC1D0/reconfig"; jack; ok "gives up" eq $RC 1; ok "puts the pin back" eq "$(cat "$R/sys/class/sound/hwC1D0/user_pin_configs")" "0x1a 0x0421111f"
fresh "other sound chip"; echo 0x10ec0269 >"$R/sys/class/sound/hwC1D0/subsystem_id"; run headphones; ok "refuses" eq $RC 1; ok "changes nothing" untouched
fresh "other panel"; printf 'xxxxxxxx\001\002 WUXGA' >"$R/sys/class/drm/card0-eDP-1/edid"; run display; ok "refuses" eq $RC 1; ok "changes nothing" untouched
fresh "uninstall without install"; with_hhd; run --uninstall; ok "succeeds" eq $RC 0; ok "Handheld Daemon keeps the controller" eq "$(hhd $CO)" hori_steam; ok "and runs" active "hhd@$(id -un).service"
fresh "repair without install"; mkdir -p "$B"; cp -R "$HERE/.." "$B/app"; repair; ok "succeeds" eq $RC 0; ok "installs nothing" no active ayaneo-tdp.service
fresh "bad strength"; run --vibration-strength 101 vibration; ok "refuses" eq $RC 2; ok "changes nothing" test ! -e "$S/calls"
fresh "bad argument"; run nonsense; ok "refuses" eq $RC 2; ok "changes nothing" test ! -e "$S/calls"
fresh "old name of the slider module"; run --check slider; ok "means tdp" eq "$(awk '{print $1}' "$S/out" | xargs)" tdp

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
