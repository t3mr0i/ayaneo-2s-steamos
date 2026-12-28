#!/bin/bash
# Makes an AYANEO 2S behave like a Steam Deck under SteamOS. See README.md.
#   ./install.sh --check                       look at the device, change nothing (no sudo)
#   sudo ./install.sh                          install every module that fits
#   sudo ./install.sh vibration fan            install only these modules
#   sudo ./install.sh --uninstall [module ...] undo, newest layer first
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
MODULES="tdp leds slider controller vibration fan charge standby sensor"
MODE=install PICK='' STRENGTH=''

usage() { sed -n '2,6s/^# \{0,1\}//p' "$0"; echo "Modules: $MODULES"; echo "Option:  --vibration-strength 0-100   0 is off, default 7 (asks if you run it in a terminal)"; }
while [ $# -gt 0 ]; do
  case $1 in
    --check) MODE=check ;;
    --uninstall) MODE=remove ;;
    --vibration-strength) STRENGTH=${2:-}; shift; [[ $STRENGTH =~ ^([0-9]|[1-9][0-9]|100)$ ]] || { usage; exit 2; } ;;
    -h | --help) usage; exit 0 ;;
    *) case " $MODULES " in *" $1 "*) PICK="$PICK $1" ;; *) echo "Unknown argument: $1"; usage; exit 2 ;; esac ;;
  esac
  shift
done

. "$HERE/lib/common.sh"
for m in $MODULES; do . "$HERE/modules/$m.sh"; done

preflight
[ -n "$PICK" ] || PICK=$MODULES
if [ "$MODE" = check ]; then
  for m in $MODULES; do
    case " $PICK " in *" $m "*) ;; *) continue ;; esac
    if why=$("${m}_check" 2>&1); then printf '%-11s %-14s %s\n' "$m" "$("${m}_state")" "$("${m}_about")"
    else printf '%-11s %-14s %s\n' "$m" "cannot run" "$(echo "$why" | xargs)"; fi
  done
  exit 0
fi

[ "$EUID" = 0 ] || [ -n "$T" ] || die "please run this with sudo"
no_game
mkdir -p "$ST" && exec > >(tee -a "$ST/install.log") 2>&1
date "+==== %Y-%m-%d %H:%M:%S $MODE:$PICK"
RO_BEFORE=$(steamos-readonly status 2>/dev/null)
trap 'protect_root; [ -n "$T" ] || chown -R "$U:" "$ST"' EXIT

ORDER=$MODULES
[ "$MODE" = remove ] && ORDER="sensor standby charge fan vibration controller slider leds tdp"
SUMMARY='' BAD=0
for m in $ORDER; do
  case " $PICK " in *" $m "*) ;; *) continue ;; esac
  say "$m: $("${m}_about")"
  if [ "$MODE" = install ] && ! why=$("${m}_check" 2>&1); then
    res="skipped: $(echo "$why" | xargs)"; BAD=1
  elif ("${m}_$MODE"); then res=ok
  else res="FAILED, see above"; BAD=1; fi
  protect_root; info "$res"
  SUMMARY="$SUMMARY$(printf '%-11s %s' "$m" "$res")"$'\n'
done
keep_list

say "Summary ($MODE)"; printf '%s' "$SUMMARY"
echo "Write protection: $(steamos-readonly status 2>/dev/null). Log: $ST/install.log"
# controller, standby and sensor work at once, everything else is only proven after a full restart
[ "$MODE" = install ] && [ $BAD = 0 ] && [ -n "$(echo " $PICK " | sed 's/ controller / /; s/ standby / /; s/ sensor / /' | xargs)" ] &&
  echo "Shut the device down completely once and switch it on again, then try it."
exit $BAD
