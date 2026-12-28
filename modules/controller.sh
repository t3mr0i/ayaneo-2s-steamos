# shellcheck shell=bash
# Buttons. HHD setups usually switch off InputPlumber, the service SteamOS itself uses for handheld controllers.
# This gives the controller back to it: Steam then sees a Steam Deck controller, with Deck layouts and extra buttons.
CO=controllers.handheld.controller_mode.mode
CO_KEYS="$CO shortcuts.controller.xbox_b shortcuts.controller.xbox_y shortcuts.controller.allow_select hhd.settings.powerbuttond"
controller_about() { echo "controller through InputPlumber, so Steam sees a Steam Deck"; }
controller_check() {
  need_hhd; [ -x "$T/usr/bin/inputplumber" ] || die "InputPlumber is not installed"
  grep -qs 'product_name: AYANEO 2S' "$T/usr/share/inputplumber/devices/50-ayaneo_2s.yaml" || die "this InputPlumber version does not know the 2S"
}
controller_state() { systemctl is-active -q inputplumber.service && [ "$(hget $CO)" = disabled ] && echo installed || echo "not installed"; }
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
  [ "$(controller_state)" = installed ] && has_pad ip && { info "already active"; return 0; }
  if [ ! -e "$ST/controller-before" ]; then
    for k in $CO_KEYS; do echo "$k=$(hget "$k" | tr '[:upper:]' '[:lower:]')"; done >"$ST/controller-before"
    echo "inputplumber=$(systemctl is-enabled inputplumber.service 2>/dev/null)" >>"$ST/controller-before"
  fi
  hset shortcuts.controller.xbox_b=disabled shortcuts.controller.xbox_y=disabled shortcuts.controller.allow_select=false hhd.settings.powerbuttond=false
  hset $CO=disabled; [ "$(hget $CO)" = disabled ] || controller_give_up "HHD did not accept the setting"
  info "HHD keeps its controller open for a while, this can take 45 seconds"
  wait_for 45 no_pad hhd || controller_give_up "HHD did not release the controller"
  systemctl unmask inputplumber.service inputplumber.socket; systemctl daemon-reload
  systemctl enable --now inputplumber.service || controller_give_up "InputPlumber does not start"
  wait_for 25 has_pad ip || controller_give_up "InputPlumber created no controller"
  f=$(pads ip | head -1); info "Steam now sees: $(sed -n 's/^HID_NAME=//p' "$f")"
}
controller_remove() {
  local k v
  [ -e "$ST/controller-before" ] || { info "no saved state, nothing to undo"; return 0; }
  if [ "$(sed -n 's/^inputplumber=//p' "$ST/controller-before")" = masked ]; then
    systemctl disable --now inputplumber.service; systemctl mask inputplumber.service inputplumber.socket
  fi
  for k in $CO_KEYS; do v=$(sed -n "s/^$k=//p" "$ST/controller-before"); [ -n "$v" ] && hset "$k=$v"; done
  mv "$ST/controller-before" "$ST/controller-before.used"; info "previous controller settings restored"
}
