#!/bin/bash
# Opens when you double-tap "AYANEO 2S" in this folder. Windows to tap on instead of commands to type. The work is done by
# install.sh and ayaneo-doctor, in the terminal window behind.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd) && cd "$HERE" || exit 1
T=${AYA_TEST_ROOT:-}
ask() { kdialog --title "AYANEO 2S" "$@" 2>/dev/null; }
report() { ./ayaneo-doctor --report; ask --textbox "$HOME/ayaneo-report.txt" 900 600; }
password="Then it asks for your password in the black window. You see nothing while you type it. If the device has no password yet, you choose one there. On-screen keyboard: Steam button + X, or a USB keyboard."
failed() {
  echo; echo "Looking for the reason ..."
  ask --sorry "Something did not work. What did work stays, and running it again finishes the rest.\n\nThe next window shows what is wrong and what helps. It is also saved as ayaneo-report.txt in your home folder, without personal data, for a question on GitHub."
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
    text="This sets up controller, watts, fan, sound, picture, lights and sleep. It downloads about 220 MB.\n\nClose your game first. The controller can drop out for up to a minute, that is normal.\n\n$password"
    case $(cat "$T/sys/class/dmi/id/bios_version" 2>/dev/null) in 2.16*) text="$text\n\nYour BIOS is version 2.16. With it the battery drains while the device sleeps, and this package cannot change that. The README explains it under Sleep." ;; esac
    ask --warningcontinuecancel "$text" || exit 0
    if ./install.sh --no-questions; then
      ask --yesno "Done. The device has to be switched off completely once.\n\nIf it ever does not start properly afterwards: hold the power button until it is off, then switch it on again. That start goes without this package.\n\nSwitch it off now?" && systemctl poweroff
    else failed; fi ;;
  doctor) echo "Looking, this takes a few seconds ..."; report ;;
  strength)
    now=$(awk 'NF == 5 { print $2 }' "$T/etc/ayaneo-haptics/level" 2>/dev/null); now=${now:-7}
    levels=(0 "Off" 3 "3, barely there" 5 "5" 7 "7, normal" 9 "9" 12 "12" 18 "18, strong" 30 "30" 50 "50" 100 "100, everything the motor has")
    case " 0 3 5 7 9 12 18 30 50 100 " in *" $now "*) ;; *) levels=("$now" "$now, as it is now" "${levels[@]}") ;; esac
    n=$(ask --menu "How strong should the vibration be?" "${levels[@]}" --default "$now") || exit 0
    ask --msgbox "$password" && { ./install.sh --no-questions --vibration-strength "$n" vibration || failed; } ;;
  remove)
    ask --warningcontinuecancel "This removes everything this package has set up. Handheld Daemon comes back if it was there before.\n\n$password" || exit 0
    if ./install.sh --uninstall; then ask --yesno "Removed. The device has to be switched off completely once. Switch it off now?" && systemctl poweroff; else failed; fi ;;
esac
