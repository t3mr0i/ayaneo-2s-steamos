# shellcheck shell=bash
# Kernel drivers without touching the system partition. They are built in a folder of their own and live in /home, which a
# SteamOS update leaves alone. Everything below BASE belongs to root, because root loads and runs it.
BASE=/home/.ayaneo-2s DRV=$BASE/drivers/$KVER
EC_VERSION=0C700E8E7EC1F5A7FB529FA   # what modinfo reports for a driver built from exactly src/drivers/ayaneo-ec.c

base_dir() {
  mkdir -p "$T$BASE/state" "$T$DRV" && chmod 755 "$T$BASE" "$T$BASE/drivers" "$T$DRV" || die "cannot create $BASE"
  [ -n "$T" ] || [ "$(stat -c '%u %a' $BASE)" = "0 755" ] || die "$BASE does not belong to root alone"
}
build_done() { # keep: what is already downloaded stays, so that the next try goes on from there
  rm -rf "$T/home/.ayaneo-2s/build/root" "$T/home/.ayaneo-2s/build/src" "$T/home/.ayaneo-2s/build/gnupg" "$T/home/.ayaneo-2s/build/ready"
  [ "${1:-}" = keep ] || rm -rf "$T/home/.ayaneo-2s/build"
}

# A small second system with compiler and kernel headers, only for building. The packages come from Valve's sources, pacman
# checks their signatures against the keys SteamOS ships. The installed system, its package list and its keys stay as they are.
build_pacman() {
  local b=$T$BASE/build
  pacman --config "$b/pacman.conf" --root "$b/root" --dbpath "$b/root/var/lib/pacman" --cachedir "$b/cache" --gpgdir "$b/gnupg" \
    --logfile "$b/pacman.log" --noconfirm --noscriptlet "$@"
}
build_env() {
  local b=$T$BASE/build k v have free hdr
  [ -e "$b/ready" ] && return 0
  k=$(cat "$T/usr/lib/modules/$KVER/pkgbase" 2>/dev/null)
  [ -n "$k" ] || die "cannot tell which package the running kernel $KVER belongs to"
  if [ "$MODE" = repair ]; then
    [ "$(cat "$T$BASE/state/failed" 2>/dev/null)" != "$KVER" ] || die "building for this kernel failed before. Update this package"
    ! metered || no_net "waiting for a connection without data limit"
  fi
  online || no_net "no connection to Valve's package server"
  v=$(pacman -Q "$k" | awk '{print $2}')
  free=$(df -B1M --output=avail "$T/home" | tail -1 | tr -d ' ')
  [ "$free" -ge 2500 ] || die "only $free MB free in /home, building the drivers needs 2500 MB for a moment"
  base_dir; build_done keep
  mkdir -p "$b/root/var/lib/pacman" "$b/cache" "$b/src" && mkdir -m 700 "$b/gnupg" || die "cannot create $b"
  sed '/^CheckSpace/d; /^DBPath/d' "$T/etc/pacman.conf" >"$b/pacman.conf"
  info "getting compiler and kernel headers, about 220 MB, gone again afterwards"
  { pacman-key --gpgdir "$b/gnupg" --init && pacman-key --gpgdir "$b/gnupg" --populate archlinux holo; } >"$b/keys.log" 2>&1 ||
    { tail -3 "$b/keys.log"; die "could not set up the signature check"; }
  build_pacman -Sy >"$b/sync.log" 2>&1 || { tail -3 "$b/sync.log"; no_net "Valve's package sources do not answer"; }
  # A newer SteamOS may already be out. Then its headers are in the list, and the matching ones are still on the server.
  hdr=$k-headers have=$(LC_ALL=C build_pacman -Si "$hdr" 2>/dev/null | awk '/^Version/{print $3; exit}')
  if [ "$have" != "$v" ]; then
    info "the package list has headers for ${have:-no kernel}, getting those for $v directly"
    hdr=$(pacman-conf --repo="$(build_pacman -Sl 2>/dev/null | awk -v n="$k-headers" '$2 == n { print $1; exit }')" Server 2>/dev/null | head -1)/$k-headers-$v-x86_64.pkg.tar.zst
    build_pacman -U "$hdr" >"$b/headers.log" 2>&1 || { tail -3 "$b/headers.log"; online || no_net "the connection broke off"; cannot "Valve offers no headers for the running kernel $v"; }
    hdr=''
  fi
  # shellcheck disable=SC2086
  build_pacman -S --needed --assume-installed dkms gcc make patch sed gawk grep diffutils xxhash acpi_call-dkms $hdr >"$b/install.log" 2>&1 ||
    { tail -3 "$b/install.log"; no_net "could not get the packages for building"; }
  [ "$(cat "$b/root/usr/lib/modules/$KVER/build/include/config/kernel.release" 2>/dev/null)" = "$KVER" ] || cannot "the headers do not match the running kernel $KVER. Restart and try again."
  mkdir -p "$b/root/src" && : >"$b/ready"
}
# in_build COMMAND...: runs it in that system, without network. The folder build/src is /src there.
in_build() {
  local b=$T$BASE/build
  bwrap --unshare-all --die-with-parent --clearenv --setenv PATH /usr/bin --ro-bind "$b/root" / --bind "$b/src" /src --proc /proc --dev /dev --tmpfs /tmp "$@"
}
no_net() { printf '   %s\n' "$1" >&2; exit 75; }
# For what another try cannot change. The repair then leaves this kernel alone, otherwise it would load 220 MB at every start
cannot() { [ "$MODE" != repair ] || echo "$KVER" >"$T$BASE/state/failed"; die "$1"; }
online() { curl -sS -m 20 -o /dev/null "$(pacman-conf --repo "$(pacman-conf --repo-list | head -1)" Server | head -1)/"; }
metered() { case $(busctl get-property org.freedesktop.NetworkManager /org/freedesktop/NetworkManager org.freedesktop.NetworkManager Metered 2>/dev/null) in "u 1" | "u 3") true ;; *) false ;; esac; }
driver_source() { # NAME FOLDER
  case $1 in
    acpi_call) cp "$T$BASE"/build/root/usr/src/acpi_call-*/acpi_call.c "$2/" ;;
    ayaneo-platform | ayaneo-bmi323) cp "$HERE/src/drivers/$1.c" "$2/" ;;
    ayaneo-ec) cp "$HERE/src/drivers/ayaneo-ec.c" "$2/" && patch -s -p4 -d "$2" <"$HERE/src/ayaneo-ec-2s.patch" ;;
  esac || die "no source for the driver $1"
}
driver_built() { [ "$(modinfo -F vermagic "$1" 2>/dev/null | cut -d' ' -f1)" = "$KVER" ]; }   # a power cut can leave half a file
driver_fits() { # FILE: also not from an older source
  local v; v=$(sed -n 's/^MODULE_VERSION("\(.*\)").*/\1/p' "$HERE/src/drivers/$(basename "$1" .ko).c" 2>/dev/null)
  driver_built "$1" && { [ -z "$v" ] || [ "$(modinfo -F version "$1")" = "$v" ]; }
}
# driver NAME: builds it for the running kernel if that has not happened yet, and has it loaded at every start.
driver() {
  local w=$T$BASE/build/src/$1
  base_dir
  if ! driver_fits "$T$DRV/$1.ko"; then
    build_env
    mkdir -p "$w"; driver_source "$1" "$w"
    echo "obj-m := $1.o" >"$w/Makefile"
    in_build make -C "/usr/lib/modules/$KVER/build" M="/src/$1" modules >"$w/make.log" 2>&1 || { tail -20 "$w/make.log"; cannot "building $1 failed"; }
    driver_fits "$w/$1.ko" || cannot "$1 was built for another kernel"
    { install -m 644 "$w/$1.ko" "$T$DRV/$1.ko.new" && sync "$T$DRV/$1.ko.new" && mv "$T$DRV/$1.ko.new" "$T$DRV/$1.ko"; } || die "cannot store $1"
    info "driver $1 built for $KVER"
  fi
  grep -qsx "$1" "$T$BASE/wanted" || echo "$1" >>"$T$BASE/wanted"
  put /etc/systemd/system/ayaneo-drivers.service <"$HERE/src/ayaneo-drivers.service"
  put /etc/systemd/system/ayaneo-repair.service <"$HERE/src/ayaneo-repair.service"
  { systemctl daemon-reload && systemctl enable ayaneo-drivers.service; } || die "could not enable the driver service"
}
driver_load() { # one that does not load is built again the next time
  driver_loaded "$1" || bash "$HERE/src/load-drivers.sh"
  driver_loaded "$1" || { rm -f "$T/home/.ayaneo-2s/drivers/$KVER/$1.ko"; (cannot "the driver $1 does not load"); return 1; }
}
driver_loaded() { grep -qs "^${1//-/_} " "$T/proc/modules"; }
driver_forget() { # NAME: it stays loaded until the next restart
  local f=$T$BASE/wanted
  rm -f "$T/home/.ayaneo-2s/drivers/"*"/$1.ko"
  [ -e "$f" ] && { grep -vx "$1" "$f" >"$f.new"; mv "$f.new" "$f"; }
  [ -s "$f" ] && return 0
  systemctl disable ayaneo-drivers.service 2>/dev/null
  rm -f "$T/etc/systemd/system/ayaneo-drivers.service" "$T/etc/systemd/system/ayaneo-repair.service" "$T/home/.ayaneo-2s/wanted"
  systemctl daemon-reload
}
