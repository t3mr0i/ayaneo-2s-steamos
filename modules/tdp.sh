# shellcheck shell=bash
# Power limit. HHD knows the 2S but talks to the chip through acpi_call, which SteamOS does not ship.
tdp_about() { echo "make HHD's power limit (TDP) actually work"; }
tdp_check() { need_hhd; }
tdp_state() { [ -e "$T/proc/acpi/call" ] && echo installed || echo "not installed"; }
tdp_ready() { [ -n "$(hget tdp.qam.tdp)" ]; }
tdp_install() {
  local loaded=''
  [ -e "$T/proc/acpi/call" ] && tdp_ready && loaded=1
  need_headers acpi_call-dkms
  dkms_build acpi_call "$(pacman -Q acpi_call-dkms | awk '{sub(/-[^-]*$/, "", $2); print $2}')"
  { modprobe acpi_call && [ -e "$T/proc/acpi/call" ]; } || die "acpi_call does not load"
  if [ -z "$loaded" ]; then
    systemctl restart "$HHDSVC"; sleep "${AYA_TEST_STEP:-3}"
    wait_for 25 tdp_ready || die "HHD still offers no power limit, see: journalctl -u $HHDSVC"
  fi
  info "power limit now: $(hget tdp.qam.tdp) W"
}
tdp_remove() {
  local p l=''
  dkms_has ayaneo-platform && info "the LED driver still needs the kernel headers, they stay"
  for p in $(sort -u "$ST/packages" 2>/dev/null); do
    [ "$p" = acpi_call-dkms ] || ! dkms_has ayaneo-platform || continue
    pacman -Qq "$p" >/dev/null 2>&1 && l="$l $p"
  done
  [ -n "$l" ] || { info "no packages recorded, nothing removed"; return 0; }
  unprotect_root
  # shellcheck disable=SC2086
  pacman -R --noconfirm $l || die "pacman could not remove:$l"
  info "removed:$l. The limit is gone after the next restart."
}
