# shellcheck shell=bash
# Buttons. SteamOS itself uses InputPlumber for handheld controllers, and Steam then sees a Steam Deck controller, with Deck layouts
# and extra buttons. Setups with Handheld Daemon usually switch InputPlumber off. This gives the controller back to it.
CO=controllers.handheld.controller_mode.mode
CO_KEYS="$CO shortcuts.controller.xbox_b shortcuts.controller.xbox_y shortcuts.controller.allow_select hhd.settings.powerbuttond"
controller_about() { echo "controller through InputPlumber, so Steam sees a Steam Deck"; }
controller_check() {
  [ -x "$T/usr/bin/inputplumber" ] || die "InputPlumber is not installed"
  grep -qs 'product_name: AYANEO 2S' "$T/usr/share/inputplumber/devices/50-ayaneo_2s.yaml" || die "this InputPlumber version does not know the 2S"
}
HIDE=/etc/udev/rules.d/72-ayaneo-hide-pad.rules
hhd_has_pad() { hhd_runs && [ "$(hget $CO)" != disabled ]; }
controller_active() { systemctl is-active -q inputplumber.service && ! hhd_has_pad; }
controller_state() { if ! controller_active; then echo "not installed"; elif controller_rule | cmp -s - "$T$HIDE"; then echo installed; else echo outdated; fi; }
# After every sleep the built-in pad comes back under a new number. InputPlumber hides it again, but Steam is faster and
# lists an extra "Xbox 360 Controller". This hides the pad from the first moment, as long as InputPlumber runs.
# The rule may only use the path: after waking the pad appears twice in a row, and when udev gets to the first one, its name
# and numbers are gone already. A rule that asks for them misses, and udev opens the node of the second one to Steam.
controller_rule() {
  cat <<'R'
# AYANEO 2S: Steam should only see InputPlumber's controller, not the built-in Xbox pad behind it
SUBSYSTEM=="input", KERNEL=="event*|js*", DEVPATH=="*/0000:c4:00.3/usb*/*-4/*-4:1.0/input/input*/*", TEST=="/sys/fs/cgroup/system.slice/inputplumber.service", MODE:="0000", GROUP:="root", TAG-="uaccess"
R
}
controller_hide_pad() { controller_rule | put $HIDE; udevadm control --reload; }
# Virtual Valve controllers: HHD's carry "(HHD)" in their name, InputPlumber's do not.
pads() {
  local f t
  for f in "$T"/sys/class/hidraw/hidraw*/device/uevent; do
    t=$(cat "$f" 2>/dev/null) || continue
    case $t in *:000028DE:*) ;; *) continue ;; esac
    case $t in *'(HHD)'*) [ "$1" = hhd ] && echo "$f" ;; *) [ "$1" = ip ] && echo "$f" ;; esac
  done
  return 0
}
has_pad() { [ -n "$(pads "$1")" ]; }
no_pad() { [ -z "$(pads "$1")" ]; }
controller_give_up() { controller_remove; die "$1, previous state restored"; }
controller_install() {
  local k f
  controller_active && has_pad ip && { controller_hide_pad; info "already active, the built-in Xbox pad stays hidden after sleep"; return 0; }
  if [ ! -e "$ST/controller-before" ]; then
    : >"$ST/controller-before"
    if hhd_runs; then for k in $CO_KEYS; do echo "$k=$(hget "$k" | tr '[:upper:]' '[:lower:]')"; done >"$ST/controller-before"; fi
    echo "inputplumber=$(systemctl is-enabled inputplumber.service 2>/dev/null)" >>"$ST/controller-before"
  fi
  if hhd_runs; then
    hset shortcuts.controller.xbox_b=disabled shortcuts.controller.xbox_y=disabled shortcuts.controller.allow_select=false hhd.settings.powerbuttond=false
    hset $CO=disabled; [ "$(hget $CO)" = disabled ] || controller_give_up "Handheld Daemon did not accept the setting"
    # From here on a restart must bring up InputPlumber, even if somebody switches the device off while this waits
    systemctl unmask inputplumber.service inputplumber.socket; systemctl daemon-reload; systemctl enable inputplumber.service
    info "Handheld Daemon keeps its controller open for a while, this can take 45 seconds"
    wait_for 45 no_pad hhd || controller_give_up "Handheld Daemon did not release the controller"
  fi
  systemctl unmask inputplumber.service inputplumber.socket; systemctl daemon-reload
  systemctl enable --now inputplumber.service || controller_give_up "InputPlumber does not start"
  wait_for 25 has_pad ip || controller_give_up "InputPlumber created no controller"
  controller_hide_pad
  f=$(pads ip | head -1); info "Steam now sees: $(sed -n 's/^HID_NAME=//p' "$f")"
}
controller_remove() {
  local k v
  rm -f "$T/etc/udev/rules.d/72-ayaneo-hide-pad.rules"; udevadm control --reload
  udevadm trigger --action=change --subsystem-match=input --property-match=ID_VENDOR_ID=045e
  [ -e "$ST/controller-before" ] || { info "InputPlumber was in charge before, it stays"; return 0; }
  # Handheld Daemon is still switched off by the module tdp. The old settings wait until that is gone too
  if [ -s "$ST/hhd-before" ] && ! hhd_runs; then info "InputPlumber keeps the controller until the module tdp is removed too"; return 0; fi
  # Only if Handheld Daemon is back to take over. Otherwise nobody would run the controller
  if hhd_runs && [ "$(sed -n 's/^inputplumber=//p' "$ST/controller-before")" = masked ]; then
    systemctl disable --now inputplumber.service; systemctl mask inputplumber.service inputplumber.socket
  fi
  if hhd_runs; then for k in $CO_KEYS; do v=$(sed -n "s/^$k=//p" "$ST/controller-before"); [ -n "$v" ] && hset "$k=$v"; done; fi
  mv "$ST/controller-before" "$ST/controller-before.used"; info "previous controller settings restored"
}
