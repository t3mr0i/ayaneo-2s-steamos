# shellcheck shell=bash
# Falling asleep. The USB-C display connection sometimes reports events with nothing plugged in. The graphics driver queues
# them all and works through them before it sleeps, which took one to two minutes with a black screen. The guard lets it ignore them.
standby_about() { echo "falls asleep at once, even after false display events"; }
standby_check() { grep -qsw amdgpu "$T/proc/modules" || die "the graphics driver amdgpu is not loaded"; }
standby_state() {
  if [ ! -e "$T/etc/ayaneo-standby/guard.sh" ]; then echo "not installed"
  elif same standby-guard.sh /etc/ayaneo-standby/guard.sh && same ayaneo-standby-guard.service /etc/systemd/system/ayaneo-standby-guard.service; then echo installed
  else echo outdated; fi
}
standby_install() {
  compgen -G "$T/sys/kernel/debug/dri/*/amdgpu_dm_disable_hpd" >/dev/null || die "this graphics driver cannot switch off the display detection"
  put /etc/ayaneo-standby/guard.sh 755 <"$HERE/src/standby-guard.sh"
  put /etc/systemd/system/ayaneo-standby-guard.service <"$HERE/src/ayaneo-standby-guard.service"
  put /etc/systemd/system/ayaneo-standby-sleep.service <"$HERE/src/ayaneo-standby-sleep.service"
  { systemctl daemon-reload && systemctl enable ayaneo-standby-guard.service ayaneo-standby-sleep.service &&
    systemctl restart ayaneo-standby-guard.service; } || die "could not start the standby service"
  info "active now, no restart needed"
}
standby_remove() {
  systemctl disable --now ayaneo-standby-guard.service 2>/dev/null
  systemctl disable ayaneo-standby-sleep.service 2>/dev/null
  rm -f "$T/etc/systemd/system/ayaneo-standby-guard.service" "$T/etc/systemd/system/ayaneo-standby-sleep.service" "$T/etc/ayaneo-standby/guard.sh"
  rmdir "$T/etc/ayaneo-standby" 2>/dev/null; systemctl daemon-reload; return 0
}
