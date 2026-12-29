#!/bin/bash
# Makes an AYANEO 2S behave like a Steam Deck under SteamOS. See README.md.
#   ./install.sh --check                       look at the device, change nothing (no sudo)
#   ./install.sh                               install or update everything that fits, asks for your password
#   ./install.sh vibration fan                 install only these modules
#   ./install.sh --uninstall [module ...]      undo, newest layer first
#   ./ayaneo-doctor                            something does not work? This finds out what
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
MODULES="controller tdp vibration fan charge leds standby sensor display headphones"
MODE=install PICK='' NAMED='' STRENGTH='' LIGHTS='' CURVE='' QUIET='' ARGS=("$@")

usage() { sed -n '2,7s/^# \{0,1\}//p' "$0"; echo "Modules: $MODULES"; echo "Options: --vibration-strength 0-100   0 is off, default 7 (asks if you run it in a terminal)"; echo "         --fan quiet|balanced|cool    another fan curve"; echo "         --charge-lights 0-100        how bright the joystick rings show the charge, 0 is off, default 30"; echo "         --no-questions               does not ask"; }
while [ $# -gt 0 ]; do
  case $1 in
    --check) MODE=check ;;
    --uninstall) MODE=remove ;;
    --repair) MODE=repair ;;   # used by ayaneo-repair.service after a SteamOS update
    --no-questions) QUIET=1 ;;   # keeps the vibration strength instead of asking for it
    --vibration-strength) STRENGTH=${2:-}; shift; [[ $STRENGTH =~ ^([0-9]|[1-9][0-9]|100)$ ]] || { usage; exit 2; } ;;
    --charge-lights) LIGHTS=${2:-}; shift; [[ $LIGHTS =~ ^([0-9]|[1-9][0-9]|100)$ ]] || { usage; exit 2; } ;;
    --fan) CURVE=${2:-}; shift; case $CURVE in quiet | balanced | cool) ;; *) usage; exit 2 ;; esac ;;
    -h | --help) usage; exit 0 ;;
    slider) PICK="$PICK tdp" ;;   # one module since version 2
    *) case " $MODULES " in *" $1 "*) PICK="$PICK $1" ;; *) echo "Unknown argument: $1"; usage; exit 2 ;; esac ;;
  esac
  shift
done

. "$HERE/lib/common.sh"
. "$HERE/lib/drivers.sh"
for m in $MODULES; do . "$HERE/modules/$m.sh"; done

NAMED=$PICK
preflight
[ "$MODE" != repair ] || PICK=$(cat "$T$BASE/modules" 2>/dev/null)
[ -n "$PICK" ] || [ "$MODE" = repair ] || PICK=$MODULES
if [ "$MODE" = check ]; then
  for m in $MODULES; do
    case " $PICK " in *" $m "*) ;; *) continue ;; esac
    if why=$("${m}_check" 2>&1); then printf '%-11s %-14s %s\n' "$m" "$("${m}_state")" "$("${m}_about")"
    else printf '%-11s %-14s %s\n' "$m" "cannot run" "$(flat <<<"$why")"; fi
  done
  exit 0
fi

if [ "$EUID" != 0 ] && [ -z "$T" ]; then
  [ -t 0 ] || die "please run this in a terminal, it needs your password"
  if passwd -S 2>/dev/null | grep -q ' NP '; then
    info "SteamOS has no password yet, but needs one for installing. Choose one now and keep it in mind."
    passwd || die "no password set, nothing was changed"
  fi
  exec sudo bash "$HERE/install.sh" ${ARGS[@]+"${ARGS[@]}"}
fi
umask 022
exec 9>"$T/run/ayaneo-2s.lock" && flock -n 9 || die "the script is already running. After a SteamOS update it does that on its own. Try again in a few minutes."
[ "$MODE" = repair ] || no_game
mkdir -p "$ST" && exec > >(trap '' INT TERM HUP; exec tee -a "$ST/install.log") 2>&1
date "+==== %Y-%m-%d %H:%M:%S $MODE:$PICK"
RO_BEFORE=$(steamos-readonly status 2>/dev/null)
finish() {
  if [ "$MODE" = repair ] && [ "$1" -ge 75 ]; then build_done keep; else build_done; fi
  protect_root; [ -n "$T" ] || [ "$MODE" = repair ] || chown -Rh "$U:" "$ST"
}
trap 'finish $?' EXIT
trap 'trap "" INT TERM HUP; keep_list; say "Interrupted. Run the same command again, it finishes the rest."; exit 130' INT TERM HUP

# --- what is installed, and a copy of this script that only root can change. The repair after a SteamOS update runs that copy ---
# Both are written before the work starts. So the device puts itself in order even if somebody pulls the plug in the middle.
listed() { grep -qsw "$1" "$T$BASE/modules"; }
note() { # add|drop MODULE
  local m l=''
  for m in $MODULES; do
    if [ "$m" = "$2" ]; then [ "$1" = drop ] || l="$l $m"; elif listed "$m"; then l="$l $m"; fi
  done
  [ ! -d "$T$BASE" ] || echo "$l" >"$T$BASE/modules"
}
store_copy() {
  local a=$T/home/.ayaneo-2s/app
  base_dir
  [ "$HERE" != "$a" ] || return 0
  rm -rf "$T/home/.ayaneo-2s/app.new"; mkdir -p "$a.new"
  cp -R "$HERE/VERSION" "$HERE/install.sh" "$HERE/ayaneo-doctor" "$HERE/lib" "$HERE/modules" "$HERE/src" "$a.new/" || die "could not store a copy for the repair after SteamOS updates"
  [ -n "$T" ] || chown -R root:root "$a.new"
  chmod -R u=rwX,go=rX "$a.new"
  rm -rf "$T/home/.ayaneo-2s/app"; mv "$a.new" "$a"
}
start_guard() { # see src/start-guard.sh. A break it has ordered ends here, because you are at the keyboard now
  rm -f "$T/home/.ayaneo-2s/state/starts" "$T/home/.ayaneo-2s/state/loading" "$T/home/.ayaneo-2s/state/suspect" "$T/run/ayaneo-2s.paused" "$T/run/ayaneo-2s.no-haptics"
  put /etc/systemd/system/ayaneo-start.service <"$HERE/src/ayaneo-start.service"
  { systemctl daemon-reload && systemctl enable ayaneo-start.service; } || die "could not enable the start guard, nothing else was changed"
}
clear_all() { # nothing is installed any more
  build_done
  systemctl disable ayaneo-drivers.service ayaneo-start.service 2>/dev/null
  rm -f "$T/etc/systemd/system/ayaneo-start.service" "$T/run/ayaneo-2s.paused" "$T/run/ayaneo-2s.no-haptics" "$T/etc/systemd/system/ayaneo-drivers.service" "$T/etc/systemd/system/ayaneo-repair.service" "$T/etc/modprobe.d/ayaneo-ec.conf"
  rm -rf "$T/home/.ayaneo-2s/app" "$T/home/.ayaneo-2s/drivers" "$T/home/.ayaneo-2s/state"
  rm -f "$T/home/.ayaneo-2s/modules" "$T/home/.ayaneo-2s/wanted"; rmdir "$T/home/.ayaneo-2s" 2>/dev/null
}

ORDER=$MODULES
[ "$MODE" = remove ] && ORDER="headphones display sensor standby leds charge fan vibration tdp controller"
# Handheld Daemon comes back together with tdp's removal, and it runs the fan too
if [ "$MODE" = remove ] && [ -s "$ST/hhd-before" ] && listed fan && [[ " $PICK " = *" tdp "* && " $PICK " != *" fan "* ]]; then
  PICK="$PICK fan"; info "Handheld Daemon takes over again and controls the fan as well, so the fan curve goes too"
fi
[ "$MODE" != install ] || { store_copy; start_guard; }
SUMMARY='' BAD=0 LATER=''
for m in $ORDER; do
  case " $PICK " in *" $m "*) ;; *) continue ;; esac
  if [ "$MODE" = repair ]; then
    [ "$("${m}_state")" != installed ] || continue
    action=install
  else action=$MODE; fi
  say "$m: $("${m}_about")"
  rc=0
  [ "$action" != install ] || { why=$("${m}_check" 2>&1); rc=$?; why=$(flat <<<"$why"); }
  if [ $rc = 3 ] && [ "$MODE" = install ] && [ -z "$NAMED" ]; then res="left out: $why"
  elif [ $rc != 0 ]; then res="skipped: $why"; BAD=1
  else
    had=''; listed "$m" && had=1
    [ "$MODE" != install ] || note add "$m"
    : >"$WHY"; ("${m}_$action"); rc=$?; why=$(cat "$WHY"); rm -f "$T/run/ayaneo-2s.why"
    if [ "$MODE" = remove ] && [ $rc = 0 ]; then note drop "$m"
    elif [ "$MODE" = install ] && [ $rc != 0 ] && [ -z "$had" ]; then note drop "$m"; fi
    keep_list
    case $rc in
      0) res=ok ;;
      75) res="no connection to the internet, try again later"; BAD=1 LATER=1 ;;
      *) res="FAILED: ${why:-see above}"; BAD=1 ;;
    esac
  fi
  info "$res"
  SUMMARY="$SUMMARY$(printf '%-11s %s' "$m" "$res")"$'\n'
done

[ $BAD = 1 ] || rm -f "$T/home/.ayaneo-2s/state/failed"
if [ "$MODE" = repair ]; then
  # The drivers of the kernel before stay, SteamOS can go back to it. Older ones go
  n=0
  # shellcheck disable=SC2012
  while IFS= read -r d; do
    [ "$d" != "$KVER" ] && n=$((n + 1)) && [ $n -gt 1 ] && rm -rf "$T/home/.ayaneo-2s/drivers/${d:?}"
  done < <(ls -1t "$T$BASE/drivers")
elif ! grep -qs '[a-z]' "$T$BASE/modules"; then
  clear_all
  [ "$MODE" != remove ] || { old_parts_remove; as_user rm -f "$H/.local/share/applications/ayaneo-2s.desktop"; }   # src/open.sh has put it into the start menu
fi
keep_list

say "Summary ($MODE)"; printf '%s' "${SUMMARY:-everything was in order$'\n'}"
if [ "$MODE" = repair ]; then
  [ -z "$LATER" ] || exit 75
  exit $BAD
fi
echo "Log: $ST/install.log"
if [ "$MODE" = install ] && [ $BAD = 0 ]; then
  case " $PICK " in *" charge "* | *" tdp "* | *" leds "* | *" headphones "*) echo "Shut the device down completely once and switch it on again, then try it. If something is wrong: ./ayaneo-doctor" ;; esac
fi
[ $BAD = 0 ] || echo "Something did not work. ./ayaneo-doctor shows what, and writes a report without personal data that you can attach to an issue."
exit $BAD
