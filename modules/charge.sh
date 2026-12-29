# shellcheck shell=bash
# Battery charge limit. The 2S can pause charging, but the kernel driver ayaneo_ec knows that only from Linux 7.4 on. SteamOS
# has 7.2, so this builds SteamOS' own version of the driver with just that correction. The original file stays where it is.
EC_STOCK=$(compgen -G "$T/usr/lib/modules/$KVER/kernel/drivers/platform/x86/ayaneo-ec.ko*" | head -1)
EC_KEEP=/etc/modprobe.d/ayaneo-ec.conf
charge_about() { echo "battery charge limit in Steam's settings"; }
charge_driver() { compgen -G "$T/sys/class/power_supply/*/charge_behaviour" >/dev/null; }
charge_fits() { [ -n "$EC_STOCK" ] && [ "$(modinfo -F srcversion "$EC_STOCK" 2>/dev/null)" = "$EC_VERSION" ]; }
charge_check() {
  python3 -c 'import dbus_next' 2>/dev/null || die "the Python package dbus_next is missing"
  if charge_driver || charge_fits; then return 0; fi
  [ -n "$EC_STOCK" ] || die "this kernel has no driver ayaneo_ec"
  unfit "SteamOS now ships another version of its battery driver. The charge limit needs an update of this package."
}
charge_state() {
  if [ ! -e "$T/etc/steamos-manager/remotes.d/ayaneo-charge.toml" ] || [ ! -e "$T/etc/ayaneo-charge/charge-limit.py" ]; then echo "not installed"
  elif charge_driver && { [ -e "$T$DRV/ayaneo-ec.ko" ] || ! grep -qsx ayaneo-ec "$T$BASE/wanted"; } && { ! charge_fits || [ -e "$T$EC_KEEP" ]; }; then
    if same charge-limit.py /etc/ayaneo-charge/charge-limit.py && same ayaneo-charge-limit.service /etc/systemd/system/ayaneo-charge-limit.service; then echo installed; else echo outdated; fi
  elif charge_driver; then echo outdated
  elif [ -e "$T$DRV/ayaneo-ec.ko" ]; then echo "needs restart"
  else echo "driver missing"; fi
}
charge_ready() { as_user busctl --user get-property com.steampowered.SteamOSManager1 /com/steampowered/SteamOSManager1 com.steampowered.SteamOSManager1.BatteryChargeLimit1 MaxChargeLevel; }
charge_install() {
  if charge_fits; then
    driver ayaneo-ec
    modinfo -F alias "$T$DRV/ayaneo-ec.ko" | grep -q AYANEO2S || { driver_forget ayaneo-ec; die "the built driver does not know the 2S"; }
    # SteamOS' own version would load first and block ours. If ours is ever missing, the firmware runs the fan
    printf '# AYANEO 2S: ayaneo-drivers.service loads a corrected version of this driver\nblacklist ayaneo_ec\n' | put $EC_KEEP
    # Usually SteamOS' version is loaded and ours follows after the restart. If none is, ours has to work now
    if ! driver_loaded ayaneo-ec && ! { driver_load ayaneo-ec && wait_for 3 charge_driver; }; then
      rm -f "$T/etc/modprobe.d/ayaneo-ec.conf"; driver_forget ayaneo-ec; driver_loaded ayaneo-ec || modprobe ayaneo_ec
      die "the corrected driver does not work here, so SteamOS' own stays, without a charge limit"
    fi
  else   # SteamOS' driver can do it by itself now
    driver_forget ayaneo-ec; rm -f "$T/etc/modprobe.d/ayaneo-ec.conf"
  fi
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
    <allow send_destination="org.ayaneo2s.ChargeLimit"/>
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
  if [ -e "$T$EC_KEEP" ]; then
    rm -f "$T/etc/modprobe.d/ayaneo-ec.conf"; driver_forget ayaneo-ec; info "SteamOS' own driver is back after the next restart"
  fi
  as_user systemctl --user restart steamos-manager.service; return 0
}
