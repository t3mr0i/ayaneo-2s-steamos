#!/bin/bash
# Opens the window, which is window.py and window.qml. The icon "AYANEO 2S" starts open.sh, and that ends here.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) T=${AYA_TEST_ROOT:-}
sorry() { kdialog --title "AYANEO 2S" --error "$1" 2>/dev/null; exit 1; }
case $(cat "$T/sys/class/dmi/id/product_name" 2>/dev/null) in
  "AYANEO 2S") ;;
  SuiPlay0X1) sorry "This SuiPlay0X1 still has its own BIOS. The package needs the BIOS of the AYANEO 2S, see \"Before you start\" in the README. Nothing was changed." ;;
  *) sorry "This is not an AYANEO 2S. Nothing was changed." ;;
esac
/usr/bin/python3 -I "$HERE/window.py" || sorry "The window could not open. You can do the same in Konsole: open this folder there, type ./install.sh and press Enter."
