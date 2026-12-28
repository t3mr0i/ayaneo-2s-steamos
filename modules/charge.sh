# shellcheck shell=bash
# Battery charge limit. The 2S can pause charging, but the kernel driver ayaneo_ec knows that only from Linux 7.4 on. SteamOS
# has 7.2, so this builds SteamOS' own version of the driver with just that correction. The original file stays where it is.
EC_URL=https://raw.githubusercontent.com/gregkh/linux/v7.2.15/drivers/platform/x86/ayaneo-ec.c
EC_SUM="aa534eecedab93bd0e9f7c79fd85985f9c2e1d6bb531bf1dc647d6f6b016068d  ayaneo-ec.c"
EC_VERSION=0C700E8E7EC1F5A7FB529FA   # what modinfo reports for a driver built from exactly that source
EC_KO=/usr/lib/modules/$KVER/updates/ayaneo-2s/ayaneo-ec.ko
charge_about() { echo "battery charge limit in Steam's settings"; }
charge_driver() { compgen -G "$T/sys/class/power_supply/*/charge_behaviour" >/dev/null; }
charge_check() {
  local f
  python3 -c 'import dbus_next' 2>/dev/null || die "the Python package dbus_next is missing"
  if charge_driver || [ -e "$T$EC_KO" ]; then return 0; fi
  f=$(compgen -G "$T/usr/lib/modules/$KVER/kernel/drivers/platform/x86/ayaneo-ec.ko*" | head -1)
  [ -n "$f" ] || die "this kernel has no driver ayaneo_ec"
  [ "$(modinfo -F srcversion "$f" 2>/dev/null)" = "$EC_VERSION" ] || die "SteamOS now ships another version of the driver ayaneo_ec. This module has to be updated for it first."
}
charge_state() {
  if [ ! -e "$T/etc/steamos-manager/remotes.d/ayaneo-charge.toml" ] || [ ! -e "$T/etc/ayaneo-charge/charge-limit.py" ]; then echo "not installed"
  elif charge_driver; then echo installed
  elif [ -e "$T$EC_KO" ]; then echo "needs restart"
  else echo "driver missing"; fi
}
charge_ready() { as_user busctl --user get-property com.steampowered.SteamOSManager1 /com/steampowered/SteamOSManager1 com.steampowered.SteamOSManager1.BatteryChargeLimit1 MaxChargeLevel; }
charge_build() {
  local w=$T/run/ayaneo-ec-build
  rm -rf "$T/run/ayaneo-ec-build"; mkdir -m 700 "$w" || die "cannot create $w"
  curl -fsSL -m 60 -o "$w/ayaneo-ec.c" "$EC_URL" || die "could not get the driver source from $EC_URL"
  (cd "$w" && echo "$EC_SUM" | sha256sum -c >/dev/null 2>&1) || die "the downloaded driver is not the reviewed version"
  need_headers
  patch -s -p4 -d "$w" <"$HERE/src/ayaneo-ec-2s.patch" || die "the correction does not fit the driver"
  echo 'obj-m := ayaneo-ec.o' >"$w/Makefile"
  make -C "$T/usr/lib/modules/$KVER/build" M="$w" modules >"$w/make.log" 2>&1 || { tail -20 "$w/make.log"; die "building the driver failed"; }
  modinfo -F alias "$w/ayaneo-ec.ko" | grep -q AYANEO2S || die "the built driver does not know the 2S"
  unprotect_root
  { install -D -m 644 "$w/ayaneo-ec.ko" "$T$EC_KO" && depmod "$KVER"; } || die "could not install the driver"
  rm -rf "$T/run/ayaneo-ec-build"
}
charge_install() {
  charge_driver || [ -e "$T$EC_KO" ] || charge_build
  put /etc/ayaneo-charge/charge-limit.py <"$HERE/src/charge-limit.py"
  [ -e "$T/etc/ayaneo-charge/limit" ] || echo -1 | put /etc/ayaneo-charge/limit
  put /etc/systemd/system/ayaneo-charge-limit.service <"$HERE/src/ayaneo-charge-limit.service"
  put /etc/dbus-1/system.d/ayaneo-charge.conf <<X
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <policy user="root">
    <allow own="org.ayaneo2s.ChargeLimit"/>
  </policy>
  <policy user="$U">
    <allow send_destination="org.ayaneo2s.ChargeLimit"/>
  </policy>
</busconfig>
X
  put /etc/steamos-manager/remotes.d/ayaneo-charge.toml <<'X'
[BatteryChargeLimit1]
bus_name = "org.ayaneo2s.ChargeLimit"
object_path = "/org/ayaneo2s/ChargeLimit"
X
  dbus_reload
  { systemctl daemon-reload && systemctl enable ayaneo-charge-limit.service && systemctl restart ayaneo-charge-limit.service; } || die "could not start the charge limit service"
  as_user systemctl --user restart steamos-manager.service || die "could not restart SteamOS Manager"
  if ! charge_driver; then info "the corrected driver starts with the next restart, the setting appears in Steam after that"
  elif wait_for 20 charge_ready; then info "SteamOS Manager offers the charge limit"
  else info "installed, but SteamOS Manager does not show the limit yet. Restart the device, then check again."; fi
}
charge_remove() {
  systemctl disable --now ayaneo-charge-limit.service 2>/dev/null
  rm -f "$T/etc/systemd/system/ayaneo-charge-limit.service" "$T/etc/dbus-1/system.d/ayaneo-charge.conf" "$T/etc/steamos-manager/remotes.d/ayaneo-charge.toml"
  rm -f "$T/etc/ayaneo-charge/charge-limit.py" "$T/etc/ayaneo-charge/limit"
  rmdir "$T/etc/ayaneo-charge" 2>/dev/null; systemctl daemon-reload; dbus_reload
  if [ -e "$T$EC_KO" ]; then
    unprotect_root
    rm -f "$T/usr/lib/modules/$KVER/updates/ayaneo-2s/ayaneo-ec.ko"; rmdir "$T/usr/lib/modules/$KVER/updates/ayaneo-2s"
    depmod "$KVER"; info "SteamOS' own driver is back after the next restart"
  fi
  as_user systemctl --user restart steamos-manager.service; return 0
}
