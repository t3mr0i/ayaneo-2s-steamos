#!/bin/bash
# Opens when you double-tap "AYANEO 2S" in this folder. Windows to tap on instead of commands to type. The work is done by
# install.sh and ayaneo-doctor, in the terminal window behind.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd) && cd "$HERE" || exit 1
T=${AYA_TEST_ROOT:-}
ask() { kdialog --title "AYANEO 2S" "$@" 2>/dev/null; }
report() { ./ayaneo-doctor --report; ask --textbox "$HOME/ayaneo-report.txt" 900 600; }
password="Then it asks for your password in the black window. You see nothing while you type it. If the device has no password yet, you choose one there. On-screen keyboard: Steam button + X, or a USB keyboard."
out=$(mktemp) || exit 1; trap 'rm -f "$out"' EXIT
install() { ./install.sh "$@" 2>&1 | tee "$out"; return "${PIPESTATUS[0]}"; }
summary() { awk '/^== Summary/ { p = 1; next } /^Log: / { p = 0 } p' "$out" | sed -n "/$1/s/^\([a-z]*\)  */\1: /p"; }
failed() {
  local why; why=$(summary '^[a-z]*  *\(FAILED\|skipped\|no connection\)'); [ -n "$why" ] || why=$(grep '[a-z]' "$out" | tail -1)
  echo; echo "Looking at the device ..."
  ask --sorry "This did not work:\n\n$why\n\nEverything else stays, and you can simply run it again.\n\nThe next window shows the state of the device. It is also saved as ayaneo-report.txt in your home folder, without personal data, for a question on GitHub."
  report
}

if [ "$(cat "$T/sys/class/dmi/id/product_name" 2>/dev/null)" != "AYANEO 2S" ]; then ask --error "This is not an AYANEO 2S. Nothing was changed."; exit 1; fi
what=$(ask --menu "What do you want to do?" \
  setup "Set up everything, or update it" \
  doctor "Find out why something does not work" \
  strength "Change the strength of the vibration" \
  remove "Remove everything again") || exit 0
case $what in
  setup)
    text="This sets up controller, watts, fan, sound, picture, lights and sleep. It downloads about 220 MB.\n\nClose your game first. The controller can drop out for up to a minute, that is normal. If you use Handheld Daemon, it is switched off.\n\n$password"
    case $(cat "$T/sys/class/dmi/id/bios_version" 2>/dev/null) in 2.16*) text="$text\n\nYour BIOS is version 2.16. With it the battery drains while the device sleeps, and this package cannot change that. The README explains it under Sleep." ;; esac
    ask --warningcontinuecancel "$text" || exit 0
    if install --no-questions; then
      left=$(summary "  *left out")
      ask --yesno "Done.${left:+ Except for this, which does not fit this device or SteamOS version:\n$left}\n\nThe device has to be switched off completely once.\n\nIf it ever does not start properly afterwards: hold the power button until it is off, then switch it on again. That start should go without this package.\n\nSwitch it off now?" && systemctl poweroff
    else failed; fi ;;
  doctor) echo "Looking, this takes a few seconds ..."; report ;;
  strength)
    now=$(awk 'NF == 5 { print $2 }' "$T/etc/ayaneo-haptics/level" 2>/dev/null); now=${now:-7}
    levels=()
    for n in $(printf '%s\n' 0 3 5 7 9 12 18 30 50 100 "$now" | sort -nu); do
      case $n in 0) text="0, off" ;; 3) text="3, barely there" ;; 7) text="7, normal" ;; 18) text="18, strong" ;; 100) text="100, everything the motor has" ;; *) text=$n ;; esac
      [ "$n" != "$now" ] || { text="$text (now)"; marked=$text; }   # kdialog wants the text here, not the number
      levels+=("$n" "$text")
    done
    n=$(ask --menu "How strong should the vibration be?" "${levels[@]}" --default "$marked") || exit 0
    ask --msgbox "$password" && { install --no-questions --vibration-strength "$n" vibration || failed; } ;;
  remove)
    ask --warningcontinuecancel "This removes everything this package has set up. Handheld Daemon comes back if it was there before.\n\n$password" || exit 0
    if install --uninstall; then ask --yesno "Removed. The device has to be switched off completely once. Switch it off now?" && systemctl poweroff; else failed; fi ;;
esac
