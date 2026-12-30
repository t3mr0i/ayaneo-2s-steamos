# shellcheck shell=bash
# Shared helpers, sourced by install.sh. AYA_TEST_ROOT points all file access at a fake device (see tests/).
# Deletions in this project always name a fixed file. No removal target may consist of variables only.
T=${AYA_TEST_ROOT:-}
KVER=$(uname -r)
if [ -n "$T" ]; then U=$(id -un) H=$T/home
else
  U=${SUDO_USER:-$(id -un)}
  [ "$U" = root ] && U=$(getent passwd 1000 | cut -d: -f1)
  H=$(getent passwd "$U" | cut -d: -f6)
fi
ST=$H/.local/state/ayaneo-2s
# Without you at the keyboard nothing may be written to a folder that your user controls
[ "$MODE" != repair ] || ST=$T/home/.ayaneo-2s/state
HHDCTL='' HHDSVC=''

flat() { tr -s "\n " " " | sed "s/^ //; s/ $//"; }   # one line
say() { printf '\n== %s\n' "$*"; }
info() { printf '   %s\n' "$*"; }
WHY=$T/run/ayaneo-2s.why   # the reason goes into the summary too
die() { printf '   %s\n' "$*" >&2; [ ! -e "$WHY" ] || echo "$*" 2>/dev/null >"$WHY"; exit 1; }   # modules run in a subshell, so this ends one module only
unfit() { printf '   %s\n' "$*" >&2; exit 3; }   # in a module's check: trying again will not help, this device or SteamOS has something else in it
wait_for() { local n=$1 i; shift; for ((i = 0; i < n; i++)); do "$@" >/dev/null 2>&1 && return 0; sleep "${AYA_TEST_STEP:-1}"; done; return 1; }

as_user() {
  if [ "$EUID" != 0 ]; then "$@"; return; fi
  local id; id=$(id -u "$U")
  runuser -u "$U" -- env HOME="$H" XDG_RUNTIME_DIR="/run/user/$id" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$id/bus" "$@"
}
# put PATH [MODE]: write a file from stdin in one step
put() { mkdir -p "$(dirname "$T$1")" && cat >"$T$1.new" && chmod "${2:-644}" "$T$1.new" && mv "$T$1.new" "$T$1"; }
# yours PATH: a setting that you, and the window, may change without a password. Its folder stays root's, and what reads it checks every number
yours() { chmod 664 "$T$1"; [ -n "$T" ] || chown "$U:root" "$T$1"; }

preflight() {
  case $(cat "$T/sys/class/dmi/id/product_name" 2>/dev/null) in
    "AYANEO 2S") ;;
    SuiPlay0X1) die "This SuiPlay0X1 still has its own BIOS. The package needs the BIOS of the AYANEO 2S, see \"Before you start\" in the README. Nothing was changed." ;;
    *) die "This is not an AYANEO 2S. Nothing was changed." ;;
  esac
  grep -qsE '^ID="?steamos' "$T/etc/os-release" || die "This is not SteamOS. Nothing was changed."
  [ -n "$U" ] && [ -n "$H" ] && [ -d "$H" ] || die "No normal user account found."
  find_hhd
}
# same SOURCE FILE: is it installed the way this version has it?
same() { cmp -s "$HERE/src/$1" "$T$2"; }
dbus_reload() { systemctl reload dbus-broker.service 2>/dev/null || systemctl reload dbus.service || die "D-Bus did not load the new rule"; }
no_game() { ! pgrep -f 'reaper SteamLaunch' >/dev/null || die "A game is running. Please close it and start again."; }

# --- Handheld Daemon (HHD) -------------------------------------------------------------------------------------------
# Many setups for this device use it. It owns watts, fan and controller, and only one program may own each of them. So the module
# tdp switches it off and --uninstall switches it on again. Without HHD all of this does nothing.
find_hhd() {
  local d s
  HHDCTL='' HHDSVC=''
  for d in "$T/usr/bin" "$H/.local/share/hhd/venv/bin"; do
    [ -x "$d/hhdctl" ] && HHDCTL=$d/hhdctl && break
  done
  [ -n "$HHDCTL" ] || return 0
  for s in "hhd@$U.service" "hhd_local@$U.service" hhd.service; do
    systemctl is-active -q "$s" 2>/dev/null && HHDSVC=$s && break
  done
}
hhd_runs() { find_hhd; [ -n "$HHDSVC" ]; }   # looks each time: every module runs in a subshell and may have switched it
hget() { as_user "$HHDCTL" get "$1" --values 2>/dev/null; }
hset() { as_user "$HHDCTL" set "$@" >/dev/null; }
hhd_answers() { [ -n "$(hget controllers.handheld.controller_mode.mode)" ]; }
hhd_off() {
  hhd_runs || return 0
  echo "$HHDSVC" >"$ST/hhd-before"
  systemctl disable --now "$HHDSVC"
  ! hhd_runs || die "Handheld Daemon does not stop"
  info "Handheld Daemon is switched off, not deleted. --uninstall switches it on again"
}
hhd_back() {
  local s
  [ -s "$ST/hhd-before" ] || return 0
  s=$(cat "$ST/hhd-before")
  if systemctl enable --now "$s"; then wait_for 30 hhd_answers; info "Handheld Daemon runs again"
  else info "Handheld Daemon is no longer there"; fi
  rm -f "$ST/hhd-before"
}

# --- what earlier versions of this project left on the system partition ------------------------------------------------
# Version 1 installed its drivers there. They do no harm, and the next SteamOS update removes them. --uninstall does it now.
old_parts() { [ -s "$ST/packages" ] || [ -e "$T/usr/lib/modules/$KVER/updates/ayaneo-2s/ayaneo-ec.ko" ] || [ -d "$T/usr/src/ayaneo-platform-0.3.5.eb849d5" ]; }
old_parts_remove() {
  local p l=''
  old_parts || return 0
  steamos-readonly disable >/dev/null 2>&1
  if [ -d "$T/usr/src/ayaneo-platform-0.3.5.eb849d5" ]; then
    dkms remove ayaneo-platform/0.3.5.eb849d5 --all; rm -rf "$T/usr/src/ayaneo-platform-0.3.5.eb849d5"
  fi
  rm -f "$T/usr/lib/modules/$KVER/updates/ayaneo-2s/ayaneo-ec.ko"; rmdir "$T/usr/lib/modules/$KVER/updates/ayaneo-2s" 2>/dev/null
  depmod "$KVER"
  for p in $(sort -u "$ST/packages" 2>/dev/null); do
    # another LED driver still needs the kernel headers
    [ "$p" = acpi_call-dkms ] || ! dkms status ayaneo-platform -k "$KVER" 2>/dev/null | grep -q installed || continue
    pacman -Qq "$p" >/dev/null 2>&1 && l="$l $p"
  done
  # shellcheck disable=SC2086
  if [ -z "$l" ] || pacman -R --noconfirm $l; then rm -f "$ST/packages"; info "removed from the system partition:${l:- driver files}"
  else info "pacman could not remove:$l"; fi
}
# Put write protection back to what it was before the script started.
protect_root() { [ "${RO_BEFORE:-}" = disabled ] || steamos-readonly enable >/dev/null 2>&1; }

# --- SteamOS updates keep only listed files in /etc ------------------------------------------------------------------
keep_list() {
  local f l=''
  for f in /etc/udev/rules.d/90-ayaneo-led-standby.rules /etc/systemd/system/ayaneo-lights.service /etc/ayaneo-lights/lights.py /etc/ayaneo-lights/charging /etc/ayaneo-lights/color /etc/udev/rules.d/72-ayaneo-hide-pad.rules /etc/udev/rules.d/81-ayaneo-motion-sensor.rules \
    /etc/inputplumber/devices.d/49-ayaneo-2s-steamos.yaml /etc/inputplumber/capability_maps.d/ayaneo-2s-steamos.yaml \
    /etc/ayaneo-tdp/tdp.py /etc/systemd/system/ayaneo-tdp.service /etc/dbus-1/system.d/ayaneo-tdp.conf /etc/steamos-manager/remotes.d/ayaneo-tdp.toml \
    /etc/ayaneo-fan/fan.py /etc/ayaneo-fan/curve /etc/systemd/system/ayaneo-fan.service /etc/systemd/system/ayaneo-fan-sleep.service \
    /etc/ayaneo-haptics/haptics.so /etc/ayaneo-haptics/level /etc/ayaneo-haptics/source /etc/systemd/system/inputplumber.service.d/ayaneo-haptics.conf \
    /etc/systemd/system/ayaneo-standby-guard.service /etc/systemd/system/ayaneo-standby-sleep.service /etc/ayaneo-standby/guard.sh /etc/modprobe.d/ayaneo-silent-sensor.conf \
    /etc/ayaneo-charge/charge-limit.py /etc/ayaneo-charge/limit /etc/systemd/system/ayaneo-charge-limit.service /etc/modprobe.d/ayaneo-ec.conf \
    /etc/dbus-1/system.d/ayaneo-charge.conf /etc/steamos-manager/remotes.d/ayaneo-charge.toml \
    /etc/ayaneo-headphones/headphones.sh /etc/systemd/system/ayaneo-headphones.service \
    /etc/systemd/system/inputplumber.service.d/ayaneo-restart.conf /etc/systemd/system/ayaneo-start.service \
    /etc/systemd/system/ayaneo-drivers.service /etc/systemd/system/ayaneo-repair.service; do
    [ -e "$T$f" ] && l="$l$f"$'\n'
  done
  if [ -n "$l" ]; then printf '# Files from ayaneo-2s-steamos that a SteamOS update should keep\n%s' "$l" | put /etc/atomic-update.conf.d/ayaneo-2s.conf
  else rm -f "$T/etc/atomic-update.conf.d/ayaneo-2s.conf"; fi
}
