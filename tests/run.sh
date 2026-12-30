#!/bin/bash
# Runs install.sh against a fake device in a temporary folder. Needs neither root nor an AYANEO.   bash tests/run.sh
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd) K=$(uname -r) N=0 BAD=0
W=$(mktemp -d "${TMPDIR:-/tmp}/aya-test.XXXXXX"); trap 'rm -rf "${W:?}/aya"; rmdir "$W"' EXIT
BIN=$W/aya/bin; mkdir -p "$BIN"
for c in steamos-readonly pgrep df depmod sleep python3 sha256sum curl sync chown pacman pacman-key pacman-conf dkms modinfo patch bwrap insmod modprobe udevadm systemctl busctl hhdctl flock nproc steamosctl journalctl systemd-notify kdialog qml6 sudo; do ln -s "$HERE/mock" "$BIN/$c"; done
export AYA_TEST_STEP=0
CO=controllers.handheld.controller_mode.mode

fresh() { # a new 2S with nothing but SteamOS: InputPlumber runs, SteamOS' own fan driver, write protection on
  N=$((N + 1)); R=$W/aya/$N; S=$R/state; export AYA_TEST_ROOT=$R; LAST=$1 B=$R/home/.ayaneo-2s D=$R/home/.ayaneo-2s/drivers/$K
  mkdir -p "$S" "$R"/{home,etc,run,proc} "$R/usr/bin" "$R/usr/src" "$R/usr/share/inputplumber/devices" "$R/sys/class/dmi/id" "$R"/sys/class/hwmon/hwmon{5,6} "$R/usr/lib/modules/$K/kernel/drivers/platform/x86" "$R/sys/class/power_supply/BAT0"
  echo "AYANEO 2S" >"$R/sys/class/dmi/id/product_name"; echo 'ID=steamos' >"$R/etc/os-release"; printf '[options]\nCheckSpace\n' >"$R/etc/pacman.conf"
  echo linux-neptune-72 >"$R/usr/lib/modules/$K/pkgbase"; : >"$R/usr/lib/modules/$K/kernel/drivers/platform/x86/ayaneo-ec.ko.zst"
  mkdir -p "$R/usr/share/inputplumber/capability_maps"; cat >"$R/usr/share/inputplumber/devices/50-ayaneo_2s.yaml" <<'X'
      product_name: AYANEO 2S
      phys_path: usb-0000:c4:00.3-4/input0
        - Keyboard:KeyF18
        - Keyboard:KeyLeftMeta
      name: "{i2c-BMI0160:00,bmi260}"
capability_map_id: aya4
X
  printf 'id: aya4\nmapping:\n  - name: Custom\nfiltered_events: []\n' >"$R/usr/share/inputplumber/capability_maps/ayaneo_type4.yaml"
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
guard() { rm -f "$R/run/ayaneo-2s.paused" "$R/run/ayaneo-2s.no-haptics"; PATH="$BIN:$PATH" /bin/bash "$B/app/src/start-guard.sh" >"$S/out" 2>&1; RC=$?; }   # a restart empties /run
goes_down() { : >"$S/crash"; guard; rm "$S/crash"; }
paused() { [ -e "$R/run/ayaneo-2s.paused" ]; }
starts() { cut -d' ' -f2- "$B/state/starts" 2>/dev/null; }
repair() { PATH="$BIN:$PATH" /bin/bash "$B/app/install.sh" --repair >"$S/out" 2>&1 </dev/null; RC=$?; }
# the real window.py with a robot in place of qml6, which taps on these things one after the other and keeps the last page
tapped() { printf '%s\n' "$@" >"$S/taps"; : >"$S/calls"; HOME=$R/home XDG_RUNTIME_DIR=$R/run PATH="$BIN:$PATH" /bin/bash "$HERE/../src/start.sh" >"$S/out" 2>&1 </dev/null; RC=$?; }
page() { grep -q -- "$1" "$S/page"; }
doctor() { HOME=$R/home PATH="$BIN:$PATH" "$HERE/../ayaneo-doctor" "$@" >"$S/out" 2>&1; RC=$?; }
running() { # values a healthy device shows while it runs
  local h=$R/sys/class/hwmon b=$R/sys/class/power_supply/BAT0 p=$R/sys/power; mkdir -p "$h/hwmon7" "$p/suspend_stats"
  echo k10temp >"$h/hwmon7/name"; echo 48000 >"$h/hwmon7/temp1_input"; echo 1600 >"$h/hwmon5/fan1_input"; echo 2.15_S20 >"$R/sys/class/dmi/id/bios_version"; echo "[s2idle]" >"$p/mem_sleep"
  echo 3600000000 >"$p/suspend_stats/last_hw_sleep"; echo 3 >"$p/suspend_stats/success"; echo 0 >"$p/suspend_stats/fail"
  echo 80 >"$b/capacity"; echo Discharging >"$b/status"; echo 50000000 >"$b/energy_full"; echo 51000000 >"$b/energy_full_design"
}
updated() { # a SteamOS update: other kernel, so no driver fits any more and none is loaded
  local n; for n in acpi_call ayaneo-ec ayaneo-platform ayaneo-bmi323; do rm -f "$R/home/.ayaneo-2s/drivers/$K/$n.ko"; done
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
fresh "SuiPlay0X1 with its own BIOS"; echo SuiPlay0X1 >"$R/sys/class/dmi/id/product_name"; run; ok "refuses" eq $RC 1; ok "says what is missing" says "still has its own BIOS"; ok "changes nothing" untouched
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
ok "lights show the charge after plugging" grep -q 'KERNEL=="ACAD".*ayaneo-lights.service' "$R/etc/udev/rules.d/90-ayaneo-led-standby.rules"; ok "lights go dark" grep -q '\[off\]' "$R/sys/class/leds/ayaneo:rgb:joystick_rings/suspend_mode"
ok "vibration strength 7" eq "$(cat "$R/etc/ayaneo-haptics/level")" "4 7 34 0 100"
ok "built-in pad stays hidden after sleep" grep -qs 'TEST=="/sys/fs/cgroup/system.slice/inputplumber.service".*MODE:="0000"' "$R/etc/udev/rules.d/72-ayaneo-hide-pad.rules"
ok "nobody else takes the motion sensor" grep -q 'KERNELS=="i2c-BMI0160:00", ENV{IIO_SENSOR_PROXY_TYPE}=""' "$R/etc/udev/rules.d/81-ayaneo-motion-sensor.rules"
ok "refresh rates for Steam" grep -q ayaneo_2s_wuxga "$R/home/.config/gamescope/scripts/ayaneo-2s.lua"
ok "every file survives a SteamOS update" listed; ok "copy for the repair" cmp -s "$HERE/../install.sh" "$B/app/install.sh"; ok "remembers the modules" eq "$(xargs <"$B/modules")" "controller tdp vibration fan charge leds standby sensor display headphones"
run --check; ok "battery driver waits for the restart" says "charge *needs restart"; echo "amdgpu 1 0 - Live 0x0" >"$R/proc/modules"; boot
jack; ok "headphone jack gets its own volume" eq $RC 0; run --check; ok "after it everything is installed" eq "$(grep -c ' installed ' "$S/out")" 10; ok "check complains about nothing" no says "outdated\|not installed\|needs restart\|missing"
LAST="doctor on a healthy device"; running; doctor; ok "finds no problem" says "No problem found"; ok "says so to scripts" eq $RC 0; ok "knows the fan" says "1600 rpm at 48 °C, controlled by this package"; ok "tells that the sensor does not answer" says "answers none of the known drivers"
LAST="doctor finds"; echo 2 >"$R/sys/class/hwmon/hwmon5/pwm1_enable"; doctor; ok "a fan without the curve" says "^PROBLEM Fan: .*the firmware controls it"; ok "says so to scripts" eq $RC 1; echo 1 >"$R/sys/class/hwmon/hwmon5/pwm1_enable"
sed -i.x '/^ayaneo-tdp.service$/d' "$S/active"; doctor; ok "a dead power service" says "power limit does not run"; echo ayaneo-tdp.service >>"$S/active"
mv "$R/sys/class/hidraw/hidraw8/device/uevent" "$S/uevent"; doctor; ok "a missing controller" says "Steam sees no Steam Deck controller"; mv "$S/uevent" "$R/sys/class/hidraw/hidraw8/device/uevent"
printf 'amdgpu: GPU reset begin!\nnvme: I/O error\n' >"$S/journal"; doctor; ok "a hung graphics chip" says "graphics chip hung (1 messages)"
L=$R/etc/systemd/system/plugin_loader.service; printf 'ExecStart=/home/homebrew/services/PluginLoader\n' >"$L"; doctor; ok "a service that Decky left behind" says "^note *Decky: was deleted"
mkdir -p "$R/home/homebrew/services"; doctor; ok "but not a Decky that is there" no says "Decky: was deleted"; rm -r "$R/home/homebrew" "$L"
LAST="report for an issue"; printf 'host aa:bb:cc:dd:ee:ff at 192.168.1.20 in /home/someone/x, id 12345678-1234-1234-1234-123456789abc\n' >"$S/journal"; doctor --report; F=$R/home/ayaneo-report.txt; ok "writes a file" test -s "$F"
ok "without addresses, names and ids" no grep -qE 'aa:bb|192\.168|someone|12345678-' "$F"; ok "with the state of the modules" grep -q "Modules: in order: .*tdp" "$F"; rm "$F" "$S/journal"
echo 80 >"$R/etc/ayaneo-charge/limit"; echo "40:25 60:40 70:60 90:100" >"$R/etc/ayaneo-fan/curve"; F1=$(ours); : >"$S/calls"
LAST="second run"; run --vibration-strength 40; ok "succeeds" eq $RC 0; ok "same files" eq "$(ours)" "$F1"; ok "strength changed" eq "$(cat "$R/etc/ayaneo-haptics/level")" "25 40 100 0 100"
ok "builds and downloads nothing again" no ran '^curl\|^bwrap'; ok "chosen charge limit is kept" eq "$(cat "$R/etc/ayaneo-charge/limit")" 80; ok "own fan curve is kept" eq "$(cat "$R/etc/ayaneo-fan/curve")" "40:25 60:40 70:60 90:100"; run --fan cool fan; ok "another curve on request" grep -q "^35:35 .*80:100$" "$R/etc/ayaneo-fan/curve"; run fan; ok "and it stays" grep -q "^35:35" "$R/etc/ayaneo-fan/curve"; run --fan loud fan; ok "refuses a curve it does not know" eq $RC 2; run --fan quiet fan; ok "back to the quiet one" grep -q "^40:20 .*90:100$" "$R/etc/ayaneo-fan/curve"
LAST="third run"; run vibration; ok "keeps the chosen strength" eq "$(cat "$R/etc/ayaneo-haptics/level")" "25 40 100 0 100"; ok "still knows all modules" eq "$(wc -w <"$B/modules" | tr -d ' ')" 10
run --vibration-strength 0 vibration; ok "0 means off" eq "$(cat "$R/etc/ayaneo-haptics/level")" "0 0 1 0 0"; run vibration; ok "off stays off" eq "$(cat "$R/etc/ayaneo-haptics/level")" "0 0 1 0 0"
echo 'ATTRS{phys}=="usb-0000:c4:00.3-4/input0", MODE:="0000"' >"$R/etc/udev/rules.d/72-ayaneo-hide-pad.rules"; run --check; ok "notices the first version of the rule" says "controller *outdated"
run controller; ok "asks for no restart" no says "Shut the device down"; ok "replaces it" grep -q 'DEVPATH=="\*/0000:c4:00.3/usb' "$R/etc/udev/rules.d/72-ayaneo-hide-pad.rules"
rm "$R/etc/udev/rules.d/81-ayaneo-motion-sensor.rules"; run --check; ok "notices that the rule for the motion sensor is missing" says "controller *outdated"; run controller; ok "and brings it" test -s "$R/etc/udev/rules.d/81-ayaneo-motion-sensor.rules"
LAST="next start"; echo "amdgpu 1 0 - Live 0x0" >"$R/proc/modules"; : >"$S/calls"; boot; ok "succeeds" eq $RC 0; ok "loads all three drivers" eq "$(grep -c '^insmod' "$S/calls")" 3; ok "what they need comes first" ran "^modprobe led-class-multicolor"
boot; ok "a second time loads nothing twice" eq "$(grep -c '^insmod' "$S/calls")" 3

LAST="start guard"; guard; ok "a good start: nothing left out" no paused; ok "nothing remembered" test ! -e "$B/state/starts"
goes_down 2>/dev/null; ok "the device goes down: remembered" eq "$(starts)" "1 0"; guard; ok "next start without the package" paused; ok "says so" says "goes without"; ok "vibration too" grep -qx LD_PRELOAD= "$R/run/ayaneo-2s.no-haptics"
doctor; ok "doctor explains it" says "PROBLEM Package: left out of this start"; ok "and does not list what follows from it" no says "Module\|Service"
guard; ok "the one after tries again" no paused; ok "good: all forgotten" test ! -e "$B/state/starts"
goes_down 2>/dev/null; guard; goes_down 2>/dev/null; guard; ok "wrong twice: left out" paused; guard; ok "and stays out" paused; echo "old-kernel 1 1" >"$B/state/starts"; guard; ok "new kernel: tries again" no paused
echo ayaneo-platform >"$B/state/loading"; guard; ok "crash while loading a driver: left out" paused; ok "names the driver" says "while loading ayaneo-platform"; doctor; ok "the doctor too" says "while loading ayaneo-platform"
run tdp; ok "install.sh starts afresh" no paused; ok "forgets the driver" test ! -e "$B/state/suspect"; guard; ok "next start with everything" no paused
mv "$R/sys/class/hidraw/hidraw8/device/uevent" "$S/uevent"; rm -f "$R/run/ayaneo-2s.paused"; PATH="$BIN:$PATH" /bin/bash "$B/app/src/start-guard.sh" >"$S/out" 2>&1 & X=$!; /bin/sleep 0.7
ok "no controller: does not count as good" eq "$(starts)" "1 0"; kill -TERM $X; wait $X 2>/dev/null; ok "shut down properly: does" test ! -e "$B/state/starts"; mv "$S/uevent" "$R/sys/class/hidraw/hidraw8/device/uevent"
ok "all services at the start ask the guard" eq "$(for f in "$HERE"/../src/*.service; do grep -q '^WantedBy=multi-user' "$f" && grep -l '^ConditionPathExists=!/run/ayaneo-2s.paused' "$f"; done | wc -l | tr -d ' ')" 6
ok "controller service comes back after a crash" grep -qx Restart=on-failure "$R/etc/systemd/system/inputplumber.service.d/ayaneo-restart.conf"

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
ok "gives the reason in the summary" says "leds *FAILED: .*ayaneo-platform"; running; doctor; ok "the doctor remembers it" says "^PROBLEM Module leds: not installed. The last installation says: FAILED"; rm "$S/make-fails"; run; doctor; ok "and forgets it when it works" no says "The last installation says"
fresh "driver does not load"; echo ayaneo-platform >"$S/load-fails"; run leds; ok "reports it" eq $RC 1; ok "will build it again" no driver ayaneo-platform; ok "leaves nothing behind" test ! -e "$B"
fresh "corrected battery driver does not load"; echo ayaneo-ec >"$S/load-fails"; echo "amdgpu 1 0 - Live 0x0" >"$R/proc/modules"; run charge; ok "reports it" eq $RC 1; ok "leaves nothing behind" eq "$(ours)" 0; ok "SteamOS' own fan driver is loaded" grep -q '^ayaneo_ec ' "$R/proc/modules"
fresh "SteamOS ships another battery driver"; echo ABC >"$S/ec-version"; run charge; ok "refuses" eq $RC 1; ok "changes nothing" untouched; ok "says why" says "ships another version"
fresh "kernel already knows the 2S"; : >"$R/sys/class/power_supply/BAT0/charge_behaviour"; echo ABC >"$S/ec-version"; run charge; ok "succeeds" eq $RC 0; ok "builds nothing" no ran '^bwrap'; ok "Steam has the setting" says "offers the charge limit"; run --check charge; ok "is installed" says "charge *installed"
fresh "Handheld Daemon keeps the controller"; with_hhd; : >"$S/hhd-stuck"; run controller; ok "reports it" eq $RC 1; ok "old mode restored" eq "$(hhd $CO)" hori_steam; ok "InputPlumber stays masked" grep -qx inputplumber.service "$S/masked"
fresh "InputPlumber finds no controller"; with_hhd; : >"$S/no-pad"; run controller; ok "reports it" eq $RC 1; ok "old mode restored" eq "$(hhd $CO)" hori_steam
fresh "buttons of the SuiPlay0X1"; P=$R/etc/inputplumber/devices.d/49-ayaneo-2s-steamos.yaml M=$R/etc/inputplumber/capability_maps.d/ayaneo-2s-steamos.yaml; run controller; ok "succeeds" eq $RC 0; ok "lets the four keys through" eq "$(grep -c 'KeyF2[1-4]' "$P")" 4; ok "and still those of the 2S" grep -q KeyF18 "$P"
ok "takes both sensors" grep -q '"{i2c-BMI0160:00,bmi260,bmi323-imu}"' "$P"; ok "uses its own table" grep -qx "capability_map_id: ayaneo-2s-steamos" "$P"; ok "which knows the keys" eq "$(grep -c 'keyboard: KeyF2[1-4]' "$M")" 4; ok "and the old ones" grep -q "name: Custom" "$M"; ok "every file survives a SteamOS update" listed
: >"$S/calls"; run controller; ok "a second run restarts nothing" no ran "restart inputplumber"; echo "# new" >>"$R/usr/share/inputplumber/devices/50-ayaneo_2s.yaml"; run --check controller; ok "notices a new profile from SteamOS" says "controller *outdated"; run controller; ok "takes it over" grep -q "^# new" "$P"
sed -i.x 's/aya4/aya9/' "$R/usr/share/inputplumber/devices/50-ayaneo_2s.yaml"; run controller; ok "a profile it does not understand stays alone" test ! -e "$R/etc/inputplumber"; ok "says so" says "has a new profile"; run --check controller; ok "and is content" says "controller *installed"
sed -i.x 's/aya9/aya4/' "$R/usr/share/inputplumber/devices/50-ayaneo_2s.yaml"; : >"$S/bad-table"; run controller; ok "controller does not come back: reports it" eq $RC 1; ok "the table is gone again" test ! -e "$R/etc/inputplumber"
fresh "controller lost after the vibration change"; : >"$S/no-return"; run vibration; ok "reports it" eq $RC 1; ok "removed again" test ! -e "$R/etc/ayaneo-haptics"
fresh "silent motion sensor"; C=$R/etc/modprobe.d/ayaneo-silent-sensor.conf; run sensor; ok "succeeds" eq $RC 0; ok "keeps both drivers away" eq "$(grep -c ^blacklist "$C")" 2; ok "tried the one for the BMI260" ran "^modprobe bmi270_i2c"; ok "and the one for the BMI323" ran "^insmod .*ayaneo-bmi323.ko"
ok "leaves no driver behind" no driver ayaneo-bmi323; ok "says what that means" says "there is no motion control"; ok "blames nobody" no says "dead\|warranty\|broken"; : >"$S/calls"; run sensor; ok "a second run does not try again" no ran "^insmod"; run --check sensor; ok "is installed" says "sensor *installed"
fresh "motion sensor of the 2S, wrong driver"; C=$R/etc/modprobe.d/ayaneo-silent-sensor.conf; : >"$S/bmi260"; run sensor; ok "succeeds" eq $RC 0; ok "says that it works" says "motion sensor works"; ok "keeps only the wrong driver away" eq "$(grep ^blacklist "$C")" "blacklist bmi160_i2c"; ok "builds nothing" no ran "^bwrap"; ok "Steam gets it" says "Steam gets its values"
fresh "motion sensor of the SuiPlay0X1"; C=$R/etc/modprobe.d/ayaneo-silent-sensor.conf; : >"$S/bmi323"; run; ok "succeeds" eq $RC 0; ok "says that it works" says "with the driver for the BMI323"; ok "keeps the other two away" eq "$(grep -c ^blacklist "$C")" 2; ok "fourth driver" eq "$(count)" 4
ok "Steam gets it" says "Steam gets its values"; running; echo bmi323-imu >"$I/name"; doctor; ok "the doctor sees it" says "bmi323-imu delivers values, and Steam gets them"; : >"$S/no-gyro"; doctor; ok "and if Steam does not get it" says "PROBLEM Motion sensor: .*Steam does not get them"; rm "$S/no-gyro"
ok "every file survives a SteamOS update" listed; echo "amdgpu 1 0 - Live 0x0" >"$R/proc/modules"; : >"$S/calls"; boot; ok "next start loads it" ran "^insmod .*ayaneo-bmi323.ko"
updated; echo 0 >"$I/in_accel_z_raw"; run --check sensor; ok "after a SteamOS update: driver missing" says "sensor *driver missing"; repair; ok "the repair builds it again" driver ayaneo-bmi323; ok "and it works" eq "$(cat "$I/in_accel_z_raw")" -4096; run --check sensor; ok "is installed" says "sensor *installed"
O=$R/home/.ayaneo-2s/drivers/$K/ayaneo-bmi323.ko; sed -i.x '/^MODULE_VERSION/d' "$O"; rm -f "$O.x"; run --check sensor; ok "a driver from an older version: outdated" says "sensor *outdated"; run sensor; ok "is built again" grep -q ^MODULE_VERSION "$O"; ok "says from when on" says "new driver starts with the next restart"; run --check sensor; ok "is installed again" says "sensor *installed"
: >"$S/calls"; run sensor; ok "only once" no ran "^bwrap"; ok "and says it only once" no says "next restart"
LAST="motion sensor, what the doctor says"; Q="Motion sensor"; echo bmi323-imu >"$I/name"; : >"$S/late-gyro"; doctor; ok "waits for a controller service that has just started" says "^ok *$Q: .*Steam gets them"
: >"$R/run/ayaneo-2s.no-haptics"; doctor; ok "after a crash of the controller service: numbers too small" says "^note *$Q: .*too small until the next restart"; rm "$R/run/ayaneo-2s.no-haptics"
mkdir "$I/in_temp_raw"; doctor; ok "a chip that is silent behind the last values" says "^PROBLEM $Q: does not answer"; rmdir "$I/in_temp_raw"
mv "$I/in_accel_x_raw" "$S/x"; mkdir "$I/in_accel_x_raw"; doctor; ok "an error is not a zero" says "^PROBLEM $Q: does not answer"; rmdir "$I/in_accel_x_raw"; mv "$S/x" "$I/in_accel_x_raw"
for f in x y z; do echo -32768 >"$I/in_accel_${f}_raw"; done; doctor; ok "a chip that measures nothing" says "^PROBLEM $Q: measures nothing"; for f in x y z; do echo 0 >"$I/in_accel_${f}_raw"; done
LAST="motion sensor that does not answer at a start"; mv "$I" "$S/iio"; rm "$S/bmi323"; doctor; ok "the doctor says so" says "^PROBLEM $Q: does not answer"; ok "and what helps" says "Switch the device off and on again"
run sensor; ok "an installation fails" eq $RC 1; ok "says what helps" says "FAILED: the motion sensor does not answer right now. Switch the device off"; ok "still knows the chip" grep -q "is a BMI323" "$C"; ok "keeps the driver" driver ayaneo-bmi323; ok "and loads it at the next start" grep -qx ayaneo-bmi323 "$B/wanted"
updated; repair; ok "the repair after a SteamOS update succeeds" eq $RC 0; ok "keeps the driver too" driver ayaneo-bmi323; ok "and still knows the chip" grep -q "is a BMI323" "$C"
LAST="motion sensor that does not reach Steam"; mv "$S/iio" "$I"; : >"$S/bmi323"; : >"$S/no-gyro"; updated; repair; ok "the repair leaves the controller alone, somebody could be playing" no ran "^systemctl restart inputplumber"; : >"$S/calls"; run sensor; ok "an installation restarts it" ran "^systemctl restart inputplumber"; rm "$S/no-gyro"; LAST="motion sensor of the SuiPlay0X1"
run --uninstall sensor; ok "uninstall: driver gone" no driver ayaneo-bmi323; ok "no longer loaded" no grep -qx ayaneo-bmi323 "$B/wanted"; ok "SteamOS decides again" test ! -e "$C"
fresh "version 2.0.0 gave up on the sensor"; C=$R/etc/modprobe.d/ayaneo-silent-sensor.conf; : >"$S/bmi323"; mkdir -p "${C%/*}"; printf '# AYANEO 2S: the motion sensor answers only zeros. Without a driver nothing keeps asking it.\nblacklist bmi160_i2c\nblacklist bmi270_i2c\n' >"$C"; run --check sensor; ok "says that there is something new" says "sensor *outdated"; run sensor; ok "looks again and finds it" says "with the driver for the BMI323"
fresh "motion sensor without the module controller"; : >"$S/bmi323"; run sensor; running; : >"$S/no-gyro"; doctor; ok "names the module, blames nothing" says "^note *Motion sensor: delivers values"
fresh "working motion sensor"; echo -16384 >"$I/in_accel_z_raw"; run sensor; ok "succeeds" eq $RC 0; ok "leaves it alone" test ! -e "$R/etc/modprobe.d/ayaneo-silent-sensor.conf"; ok "says so" says "nothing to do"; run --check; ok "shows it as not needed" says "sensor *not needed"
LAST="lights while charging"; mkdir -p "$R/etc/ayaneo-lights"; echo 12 >"$R/etc/ayaneo-lights/charging"; run leds; ok "keeps the brightness you have chosen" eq "$(cat "$R/etc/ayaneo-lights/charging")" 12; echo "255 0 255 90" >"$R/etc/ayaneo-lights/color"; run --charge-lights 0 leds; ok "switches the display off" eq "$(cat "$R/etc/ayaneo-lights/charging")" 0; run --charge-lights 101 leds; ok "refuses too much" eq $RC 2; ok "and changes nothing" eq "$(cat "$R/etc/ayaneo-lights/charging")" 0; ok "your color stays" eq "$(cat "$R/etc/ayaneo-lights/color")" "255 0 255 90"; ok "the service is there" cmp -s "$HERE/../src/lights.py" "$R/etc/ayaneo-lights/lights.py"
fresh "headphone jack"; run headphones; ok "succeeds" eq $RC 0; ok "waits for the restart" says "next restart"; run --check headphones; ok "says so" says "needs restart"
jack; ok "works at the next start" eq $RC 0; ok "hides the wrong pin" eq "$(cat "$R/sys/class/sound/hwC1D0/user_pin_configs")" "0x1a 0x411111f0"; run --check headphones; ok "is installed" says "headphones *installed"; jack; ok "a second time does nothing" says "nothing to do"
fresh "headphone jack, no effect"; : >"$S/pin-ignored"; jack; ok "reports it" eq $RC 1; ok "puts the pin back" eq "$(cat "$R/sys/class/sound/hwC1D0/user_pin_configs")" "0x1a 0x0421111f"
fresh "headphone jack, sound chip busy"; rm "$R/sys/class/sound/hwC1D0/reconfig"; mkdir "$R/sys/class/sound/hwC1D0/reconfig"; jack; ok "gives up" eq $RC 1; ok "puts the pin back" eq "$(cat "$R/sys/class/sound/hwC1D0/user_pin_configs")" "0x1a 0x0421111f"
fresh "other sound chip"; echo 0x10ec0269 >"$R/sys/class/sound/hwC1D0/subsystem_id"; run headphones; ok "refuses" eq $RC 1; ok "changes nothing" untouched
fresh "other panel"; printf 'xxxxxxxx\001\002 WUXGA' >"$R/sys/class/drm/card0-eDP-1/edid"; run display; ok "refuses" eq $RC 1; ok "changes nothing" untouched
fresh "other panel, everything else"; printf 'xxxxxxxx\001\002 WUXGA' >"$R/sys/class/drm/card0-eDP-1/edid"; run; ok "succeeds" eq $RC 0; ok "says what is left out and why" says "display *left out: this 2S has another panel"; ok "nine modules" eq "$(wc -w <"$B/modules" | tr -d ' ')" 9
tapped setup; ok "the window says so too" page '"Smooth picture", "This 2S has another panel'; ok "and does not call it an error" page '"kind": "done"'
fresh "uninstall without install"; with_hhd; run --uninstall; ok "succeeds" eq $RC 0; ok "Handheld Daemon keeps the controller" eq "$(hhd $CO)" hori_steam; ok "and runs" active "hhd@$(id -un).service"
fresh "repair without install"; mkdir -p "$B"; cp -R "$HERE/.." "$B/app"; repair; ok "succeeds" eq $RC 0; ok "installs nothing" no active ayaneo-tdp.service
fresh "bad strength"; run --vibration-strength 101 vibration; ok "refuses" eq $RC 2; ok "changes nothing" test ! -e "$S/calls"
fresh "double-tapped"; tapped look; ok "opens" eq $RC 0; ok "nothing there yet" page '"kind": "fresh"'; ok "looking changes nothing" untouched; echo 2.16_S20 >"$R/sys/class/dmi/id/bios_version"; tapped look; ok "warns about BIOS 2.16" page "drains the battery"
tapped setup; ok "sets up everything" eq "$(wc -w <"$B/modules" | tr -d ' ')" 10; ok "says so" page '"kind": "done"'; ok "switches off only when asked" no ran "^systemctl poweroff"
tapped off; ok "switches the device off when asked" ran "^systemctl poweroff"; tapped vibration:12; ok "another strength at once" eq "$(cat "$R/etc/ayaneo-haptics/level")" "7 12 44 0 100"; tapped lights:60 fan:cool; ok "brighter lights" eq "$(cat "$R/etc/ayaneo-lights/charging")" 60; ok "another fan curve" grep -q "^35:35 " "$R/etc/ayaneo-fan/curve"; ok "all without a password" no ran "^sudo"
chmod 444 "$R/etc/ayaneo-haptics/level"; tapped vibration:18; ok "a file that is not ours yet: through the installer" eq "$(cat "$R/etc/ayaneo-haptics/level")" "11 18 56 0 100"; ok "with the password" ran "^sudo"; ok "and next time without" test -w "$R/etc/ayaneo-haptics/level"
running; tapped doctor; ok "shows what the doctor says" page '"Package", "Version'; tapped doctor save; ok "saves the report" page "Saved as ayaneo-report.txt"; ok "in the home folder" test -s "$R/home/ayaneo-report.txt"; rm "$R/home/ayaneo-report.txt"
tapped remove; ok "removes everything" eq "$(ours)" 0; ok "says so" page '"kind": "removed"'
: >"$S/offline"; tapped setup; ok "no connection: says so" page '"title": "No connection"'; ok "and what is missing" page "Still missing: .*Lights"; rm "$S/offline"; : >"$S/no-window"; tapped look; ok "no window: says what to do" ran "^kdialog .*--error .*install.sh"; ok "and that it went wrong" eq $RC 1
fresh "double-tapped on another device"; echo "ROG Ally" >"$R/sys/class/dmi/id/product_name"; tapped setup; ok "refuses" ran "^kdialog .*--error"; ok "changes nothing" untouched
fresh "double-tapped on a SuiPlay0X1 with its own BIOS"; echo SuiPlay0X1 >"$R/sys/class/dmi/id/product_name"; tapped setup; ok "says what is missing" ran "^kdialog .*--error .*still has its own BIOS"; ok "changes nothing" untouched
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
