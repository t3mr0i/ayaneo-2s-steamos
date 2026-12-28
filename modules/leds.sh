# shellcheck shell=bash
# Joystick lights. Without a driver the firmware lets them breathe all night while the device sleeps.
AP_COMMIT=eb849d5deabe70fde004f67349fa281af322a499
AP_URL=https://codeload.github.com/ShadowBlip/ayaneo-platform/tar.gz/$AP_COMMIT
AP_SUMS="86da6d57233eeb7e415645c047c0b4a7b96db9b7645812b149d67e4e68f8c9c7  ayaneo-platform.c
1877dc602542e00ca707f08f98c1ee1b79e8c25419bd23222802eb03da88e1d2  Makefile"
LED=/sys/class/leds/ayaneo:rgb:joystick_rings
leds_about() { echo "driver for the joystick lights, dark while the device sleeps"; }
leds_check() { :; }
leds_state() { [ -e "$T/etc/udev/rules.d/90-ayaneo-led-standby.rules" ] && [ -e "$T$LED/suspend_mode" ] && echo installed || echo "not installed"; }
# Prints the version of a source tree whose files match the reviewed commit. Downloads that commit if there is none.
leds_source() {
  local d w=$ST/driver-source
  for d in "$T"/usr/src/ayaneo-platform-*; do
    [ -d "$d" ] && (cd "$d" && echo "$AP_SUMS" | sha256sum -c >/dev/null 2>&1) && { echo "${d##*/ayaneo-platform-}"; return 0; }
  done
  rm -rf "$ST/driver-source"; mkdir -p "$w"
  curl -fsSL -m 60 "$AP_URL" | tar xz -C "$w" --strip-components=1 || return 1
  (cd "$w" && echo "$AP_SUMS" | sha256sum -c >&2) || { echo "the downloaded driver is not the reviewed version" >&2; return 1; }
  # dkms.conf runs as root during the build, so it is written here and not taken from the download
  cat >"$w/dkms.conf" <<'D'
PACKAGE_NAME="ayaneo-platform"
PACKAGE_VERSION="0.3.5.eb849d5"
MAKE="make TARGET=${kernelver}"
CLEAN="make clean"
BUILT_MODULE_NAME[0]="ayaneo-platform"
DEST_MODULE_LOCATION[0]="/kernel/drivers/leds"
AUTOINSTALL="yes"
D
  chmod -R u=rwX,go=rX "$w"; [ -n "$T" ] || chown -R root:root "$w"
  unprotect_root; mv "$w" "$T/usr/src/ayaneo-platform-0.3.5.eb849d5" && echo 0.3.5.eb849d5
}
leds_install() {
  local v
  need_headers
  if ! dkms_has ayaneo-platform; then
    v=$(leds_source) || die "could not get the driver source from $AP_URL"
    dkms_build ayaneo-platform "$v"
  fi
  modprobe ayaneo-platform || die "the LED driver does not load"
  wait_for 5 test -e "$T$LED/suspend_mode" || die "the LED driver shows no joystick lights"
  put /etc/udev/rules.d/90-ayaneo-led-standby.rules <<'R'
# AYANEO 2S: joystick lights off while the device sleeps
ACTION=="add|change", KERNEL=="ayaneo:rgb:joystick_rings", SUBSYSTEM=="leds", ATTR{suspend_mode}="off"
R
  udevadm control --reload; udevadm trigger --action=change "$LED"; udevadm settle -t 5
  grep -q '\[off\]' "$T$LED/suspend_mode" || die "the driver did not take over the sleep setting"
  info "lights while sleeping: off"
}
leds_remove() {
  local v
  rm -f "$T/etc/udev/rules.d/90-ayaneo-led-standby.rules"; udevadm control --reload
  v=$(dkms status ayaneo-platform 2>/dev/null | sed -n 's#^ayaneo-platform/\([^,:]*\).*#\1#p' | sort -u | head -1)
  if [ -n "$v" ]; then
    unprotect_root; dkms remove "ayaneo-platform/$v" --all || die "dkms could not remove the driver"
    rm -rf "$T/usr/src/ayaneo-platform-0.3.5.eb849d5"
  fi
  info "the driver stays loaded until you restart. Do not unload it by hand, that can crash the kernel."
}
