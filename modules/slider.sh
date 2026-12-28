# shellcheck shell=bash
# The TDP slider in Steam's own quick access menu. SteamOS Manager has an official extension point for it (remotes.d).
slider_about() { echo "TDP slider in Steam's performance menu"; }
slider_check() {
  need_hhd; [ -e "$HHDSTEAM" ] || die "this HHD version has no hhd.steamos helper"
  python3 -c 'import dbus_next' 2>/dev/null || die "the Python package dbus_next is missing"
}
slider_state() { [ -e "$T/etc/steamos-manager/remotes.d/ayaneo-tdp.toml" ] && [ -e "$H/.local/share/ayaneo-tdp/bridge.py" ] && echo installed || echo "not installed"; }
slider_max() { as_user busctl --user get-property com.steampowered.SteamOSManager1 /com/steampowered/SteamOSManager1 com.steampowered.SteamOSManager1.TdpLimit1 TdpLimitMax 2>/dev/null | grep -oE '[0-9]+$'; }
slider_ready() { [ -n "$(slider_max)" ]; }
slider_install() {
  tdp_ready || die "HHD offers no power limit yet. Install the module tdp first."
  put /etc/dbus-1/system.d/ayaneo-tdp.conf <<X
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <policy user="$U">
    <allow own="com.steampowered.HhdBridge.Tdp"/>
    <allow send_destination="com.steampowered.HhdBridge.Tdp"/>
  </policy>
</busconfig>
X
  put /etc/steamos-manager/remotes.d/ayaneo-tdp.toml <<'X'
[TdpLimit1]
bus_name = "com.steampowered.HhdBridge.Tdp"
object_path = "/com/steampowered/HhdBridge"
X
  dbus_reload
  as_user mkdir -p "$H/.local/share/ayaneo-tdp" "$H/.config/systemd/user"
  as_user tee "$H/.local/share/ayaneo-tdp/bridge.py" <"$HERE/src/tdp-bridge.py" >/dev/null
  as_user tee "$H/.config/systemd/user/ayaneo-tdp-bridge.service" <"$HERE/src/ayaneo-tdp-bridge.service" >/dev/null
  { as_user systemctl --user daemon-reload && as_user systemctl --user enable ayaneo-tdp-bridge.service; } || die "could not enable the bridge service"
  as_user systemctl --user restart steamos-manager.service || die "could not restart SteamOS Manager"
  as_user systemctl --user restart ayaneo-tdp-bridge.service || die "could not start the bridge service"
  if wait_for 20 slider_ready; then info "SteamOS Manager offers the slider, up to $(slider_max) W"
  else info "installed, but SteamOS Manager does not show the slider yet. Restart the device, then check again."; fi
}
slider_remove() {
  as_user systemctl --user disable --now ayaneo-tdp-bridge.service 2>/dev/null
  [ -z "$HHDCTL" ] || hset tdp.amd_energy.gpu_freq.mode=auto   # the bridge may have left Steam's fixed clock there
  rm -f "$H/.local/share/ayaneo-tdp/bridge.py" "$H/.config/systemd/user/ayaneo-tdp-bridge.service"
  rm -f "$T/etc/dbus-1/system.d/ayaneo-tdp.conf" "$T/etc/steamos-manager/remotes.d/ayaneo-tdp.toml"
  as_user systemctl --user daemon-reload; as_user systemctl --user restart steamos-manager.service; return 0
}
