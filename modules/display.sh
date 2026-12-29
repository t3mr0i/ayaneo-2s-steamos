# shellcheck shell=bash
# Refresh rates. The panel is sold as 60 Hz only, so a game that manages 50 frames shows some of them twice and stutters. This tells
# SteamOS' display server that the panel also runs at 48 to 59 Hz. Steam's frame limit then switches the panel along, as on a Steam Deck.
DISPLAY_FILE=.config/gamescope/scripts/ayaneo-2s.lua
display_about() { echo "48 to 60 Hz for Steam's frame limit"; }
# Manufacturer MLI, name WUXGA. Other panels were not tested.
display_panel() { local f; for f in "$T"/sys/class/drm/card*-eDP-1/edid; do [ "$(od -An -tx1 -j8 -N2 "$f" 2>/dev/null | tr -d ' ')" = 3589 ] && grep -qa WUXGA "$f" && return 0; done; return 1; }
display_check() { display_panel || unfit "this 2S has another panel than the tested one"; }
display_state() { if [ ! -e "$H/$DISPLAY_FILE" ]; then echo "not installed"; elif cmp -s "$HERE/src/display.lua" "$H/$DISPLAY_FILE"; then echo installed; else echo outdated; fi; }
display_install() {
  as_user mkdir -p "$H/.config/gamescope/scripts"
  as_user tee "$H/$DISPLAY_FILE" <"$HERE/src/display.lua" >/dev/null || die "could not write $H/$DISPLAY_FILE"
  info "starts with the next change to gaming mode. Then choose 48 to 60 as frame limit in Steam's performance menu"
}
display_remove() { as_user rm -f "$H/.config/gamescope/scripts/ayaneo-2s.lua"; info "60 Hz only again, from the next change to gaming mode"; }
