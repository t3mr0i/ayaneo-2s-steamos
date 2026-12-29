# shellcheck shell=bash
# Headphone jack, see src/headphones.sh. Bluetooth and USB headphones never had this problem.
headphones_about() { echo "normal volume at the headphone jack"; }
headphones_now() { bash "$HERE/src/headphones.sh" --state; }
headphones_check() { [ "$(headphones_now)" != none ] || unfit "this 2S has another sound chip than the tested one"; }
headphones_state() {
  if [ ! -e "$T/etc/ayaneo-headphones/headphones.sh" ]; then if [ "$(headphones_now)" = fixed ]; then echo "not needed"; else echo "not installed"; fi
  elif ! same headphones.sh /etc/ayaneo-headphones/headphones.sh || ! same ayaneo-headphones.service /etc/systemd/system/ayaneo-headphones.service; then echo outdated
  elif [ "$(headphones_now)" = fixed ]; then echo installed; else echo "needs restart"; fi
}
headphones_install() {
  [ "$(headphones_state)" != "not needed" ] || { info "the jack already has its own volume, nothing to do"; return 0; }
  put /etc/ayaneo-headphones/headphones.sh 755 <"$HERE/src/headphones.sh"
  put /etc/systemd/system/ayaneo-headphones.service <"$HERE/src/ayaneo-headphones.service"
  { systemctl daemon-reload && systemctl enable ayaneo-headphones.service; } || die "could not enable the headphone service"
  info "starts with the next restart"
}
headphones_remove() {
  [ -e "$T/etc/ayaneo-headphones/headphones.sh" ] || { info "not installed"; return 0; }
  systemctl disable ayaneo-headphones.service 2>/dev/null
  rm -f "$T/etc/systemd/system/ayaneo-headphones.service" "$T/etc/ayaneo-headphones/headphones.sh"
  rmdir "$T/etc/ayaneo-headphones" 2>/dev/null; systemctl daemon-reload
  info "as before after the next restart"
}
