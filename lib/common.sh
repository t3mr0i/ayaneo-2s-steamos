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
HHDCTL='' HHDSTEAM='' HHDSVC=''

say() { printf '\n== %s\n' "$*"; }
info() { printf '   %s\n' "$*"; }
die() { printf '   %s\n' "$*" >&2; exit 1; }   # modules run in a subshell, so this ends one module only
wait_for() { local n=$1 i; shift; for ((i = 0; i < n; i++)); do "$@" >/dev/null 2>&1 && return 0; sleep "${AYA_TEST_STEP:-1}"; done; return 1; }

as_user() {
  if [ "$EUID" != 0 ]; then "$@"; return; fi
  local id; id=$(id -u "$U")
  runuser -u "$U" -- env HOME="$H" XDG_RUNTIME_DIR="/run/user/$id" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$id/bus" "$@"
}
# put PATH [MODE]: write a file from stdin in one step
put() { mkdir -p "$(dirname "$T$1")" && cat >"$T$1.new" && chmod "${2:-644}" "$T$1.new" && mv "$T$1.new" "$T$1"; }

preflight() {
  [ "$(cat "$T/sys/class/dmi/id/product_name" 2>/dev/null)" = "AYANEO 2S" ] || die "This is not an AYANEO 2S. Nothing was changed."
  grep -qsE '^ID="?steamos' "$T/etc/os-release" || die "This is not SteamOS. Nothing was changed."
  [ -n "$U" ] && [ -n "$H" ] && [ -d "$H" ] || die "No normal user account found."
  find_hhd
}
dbus_reload() { systemctl reload dbus-broker.service 2>/dev/null || systemctl reload dbus.service || die "D-Bus did not load the new rule"; }
no_game() { ! pgrep -f 'reaper SteamLaunch' >/dev/null || die "A game is running. Please close it and start again."; }

# --- Handheld Daemon (HHD) -------------------------------------------------------------------------------------------
find_hhd() {
  local d s
  for d in "$T/usr/bin" "$H/.local/share/hhd/venv/bin"; do
    [ -x "$d/hhdctl" ] && HHDCTL=$d/hhdctl && HHDSTEAM=$d/hhd.steamos && break
  done
  for s in "hhd@$U.service" "hhd_local@$U.service" hhd.service; do
    systemctl is-active -q "$s" 2>/dev/null && HHDSVC=$s && break
  done
}
need_hhd() { [ -n "$HHDCTL" ] && [ -n "$HHDSVC" ] || die "Handheld Daemon (HHD) is not installed or not running, see README"; }
hget() { as_user "$HHDCTL" get "$1" --values 2>/dev/null; }
hset() { as_user "$HHDCTL" set "$@" >/dev/null; }

# --- system partition, packages, kernel modules ----------------------------------------------------------------------
unprotect_root() { steamos-readonly disable >/dev/null 2>&1; }
# Put write protection back to what it was before the script started.
protect_root() { [ "${RO_BEFORE:-}" = disabled ] || steamos-readonly enable >/dev/null 2>&1; }

# pac_add PACKAGE...: only ever adds packages. Refuses upgrades and kernels, signatures stay on.
pac_add() {
  local todo p free rc
  todo=$(pacman -Sp --needed --print-format '%n' "$@" 2>/dev/null) ||
    die "pacman cannot find: $*. On a fresh SteamOS run once: sudo steamos-readonly disable; sudo pacman-key --init; sudo pacman-key --populate archlinux holo; sudo pacman -Sy"
  [ -n "$todo" ] || return 0
  for p in $todo; do
    pacman -Qq "$p" >/dev/null 2>&1 && die "pacman would replace the installed package $p. Stopped, nothing installed."
    case $p in *-headers) ;; linux | linux-neptune*) die "pacman would install a kernel ($p). Stopped, nothing installed." ;; esac
  done
  free=$(df -B1M --output=avail "$T/" | tail -1 | tr -d ' ')
  [ "$free" -ge 250 ] || die "only $free MB free on the system partition, 250 MB needed"
  info "installing: $(echo "$todo" | xargs) ($free MB free)"
  # The headers unpack to about 330 MB but take about 116 MB on the compressed system partition. pacman's own space check
  # does not know that and refuses, so it is left out for this one transaction. The check above takes its place.
  sed '/^CheckSpace/d' "$T/etc/pacman.conf" >"$ST/pacman.conf"
  unprotect_root; pacman --config "$ST/pacman.conf" -S --needed --noconfirm "$@"; rc=$?
  [ $rc = 0 ] || die "pacman failed ($rc)"
  echo "$todo" >>"$ST/packages"
}
# Headers for exactly the running kernel, plus what dkms needs to build.
need_headers() {
  local k hv
  k=$(cat "$T/usr/lib/modules/$KVER/pkgbase" 2>/dev/null) || k=$(pacman -Qqo "$T/usr/lib/modules/$KVER/vmlinuz" 2>/dev/null)
  [ -n "$k" ] || die "cannot tell which package the running kernel $KVER belongs to"
  if ! pacman -Qq "$k-headers" >/dev/null 2>&1; then
    hv=$(LC_ALL=C pacman -Si "$k-headers" 2>/dev/null | awk '/^Version/{print $3; exit}')
    [ "$hv" = "$(pacman -Q "$k" | awk '{print $2}')" ] || die "headers ${hv:-(none found)} do not match the installed kernel. Update SteamOS or refresh the package lists first."
  fi
  pac_add "$k-headers" dkms "$@"
  [ "$(cat "$T/usr/lib/modules/$KVER/build/include/config/kernel.release" 2>/dev/null)" = "$KVER" ] || die "the installed headers do not match the running kernel $KVER. Restart and try again."
}
dkms_has() { dkms status "$1" -k "$KVER" 2>/dev/null | grep -q installed; }
dkms_build() { # NAME VERSION
  dkms_has "$1" && return 0
  unprotect_root
  dkms install "$1/$2" -k "$KVER" || { tail -20 "$T/var/lib/dkms/$1/$2/build/make.log" 2>/dev/null; die "building $1 failed"; }
  depmod "$KVER"
}

# --- SteamOS updates keep only listed files in /etc ------------------------------------------------------------------
keep_list() {
  local f l=''
  for f in /etc/udev/rules.d/90-ayaneo-led-standby.rules /etc/udev/rules.d/72-ayaneo-hide-pad.rules /etc/dbus-1/system.d/ayaneo-tdp.conf /etc/steamos-manager/remotes.d/ayaneo-tdp.toml \
    /etc/ayaneo-haptics/haptics.so /etc/ayaneo-haptics/level /etc/systemd/system/inputplumber.service.d/ayaneo-haptics.conf \
    /etc/systemd/system/ayaneo-fan-sleep.service /etc/ayaneo-fan/sleep.sh \
    /etc/systemd/system/ayaneo-standby-guard.service /etc/systemd/system/ayaneo-standby-sleep.service /etc/ayaneo-standby/guard.sh /etc/modprobe.d/ayaneo-silent-sensor.conf \
    /etc/ayaneo-charge/charge-limit.py /etc/ayaneo-charge/limit /etc/systemd/system/ayaneo-charge-limit.service \
    /etc/dbus-1/system.d/ayaneo-charge.conf /etc/steamos-manager/remotes.d/ayaneo-charge.toml; do
    [ -e "$T$f" ] && l="$l$f"$'\n'
  done
  if [ -n "$l" ]; then printf '# Files from ayaneo-2s-steamos that a SteamOS update should keep\n%s' "$l" | put /etc/atomic-update.conf.d/ayaneo-2s.conf
  else rm -f "$T/etc/atomic-update.conf.d/ayaneo-2s.conf"; fi
}
