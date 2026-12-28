#!/bin/bash
# Makes an AYANEO 2S behave like a Steam Deck under SteamOS. See README.md.
#   ./install.sh --check                       look at the device, change nothing (no sudo)
#   sudo ./install.sh                          install the default modules
#   sudo ./install.sh vibration fan            install only these modules
#   sudo ./install.sh --uninstall [module ...] undo, newest layer first
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
MODULES="tdp leds slider controller vibration fan"
DEFAULT="tdp leds slider controller vibration"   # fan only on request until its curve has been measured
MODE=install PICK='' LEVEL=''

usage() { sed -n '2,6s/^# \{0,1\}//p' "$0"; echo "Modules: $MODULES (default: all but fan)"; echo "Option:  --vibration-level 1|2|3   fine, medium, strong (default 1, asks if you run it in a terminal)"; }
while [ $# -gt 0 ]; do
  case $1 in
    --check) MODE=check ;;
    --uninstall) MODE=remove ;;
    --vibration-level) LEVEL=${2:-}; shift; [[ $LEVEL =~ ^[123]$ ]] || { usage; exit 2; } ;;
    -h | --help) usage; exit 0 ;;
    *) case " $MODULES " in *" $1 "*) PICK="$PICK $1" ;; *) echo "Unknown argument: $1"; usage; exit 2 ;; esac ;;
  esac
  shift
done

. "$HERE/lib/common.sh"
for m in $MODULES; do . "$HERE/modules/$m.sh"; done

preflight
if [ -z "$PICK" ]; then [ "$MODE" = install ] && PICK=$DEFAULT || PICK=$MODULES; fi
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
[ "$MODE" = remove ] && ORDER="fan vibration controller slider leds tdp"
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
[ "$MODE" = install ] && [ $BAD = 0 ] && echo "Shut the device down completely once and switch it on again, then try it."
exit $BAD
