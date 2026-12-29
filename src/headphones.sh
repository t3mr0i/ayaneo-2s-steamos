#!/bin/bash
# The headphone jack of the AYANEO 2S. The firmware lists two: the real one (pin 0x15) and one that does not exist (pin 0x1a).
# Linux takes the wrong one for the headphones and lets the real one share the volume of the speakers. When you plug in
# headphones, the sound server turns the speakers down to zero, and the headphones with them. This hides the pin that does not
# exist and lets the sound driver look again. It runs before the desktop starts, because nothing may use the sound chip meanwhile.
#   headphones.sh          fix it, or put it back if that does not work
#   headphones.sh --state  fixed, wrong or none (another sound chip)
T=${AYA_TEST_ROOT:-} FAKE=0x1a NONE=0x411111f0 BEFORE=0x0421111f D='' N=''
find_chip() {
  local d
  for d in "$T"/sys/class/sound/hwC*D0; do
    [ "$(cat "$d/subsystem_id" 2>/dev/null)" = 0x1f660103 ] || continue
    D=$d N=${d##*/hwC}; N=${N%D0}; return 0
  done
  return 1
}
fixed() { awk '/^Node /{p = $2 == "0x15"} p && /name="Headphone Playback Switch"/{f = 1} END{exit !f}' "$T/proc/asound/card$N/codec#0" 2>/dev/null; }
pin() { # CONFIG: tells the driver what the pin is and lets it look again. Something may hold the chip for a moment, so more than one try
  local n
  echo "$FAKE $1" >"$D/user_pin_configs" || return 1
  for n in 1 2 3 4 5; do { echo 1 >"$D/reconfig"; } 2>/dev/null && { sleep "${AYA_TEST_STEP:-0.5}"; return 0; }; sleep "${AYA_TEST_STEP:-1}"; done
  return 1
}
if [ "${1:-}" = --state ]; then
  if ! find_chip; then echo none; elif fixed; then echo fixed; else echo wrong; fi
  exit 0
fi
for n in 1 2 3 4 5; do find_chip && break; sleep "${AYA_TEST_STEP:-1}"; done
[ -n "$D" ] || { echo "sound chip not found"; exit 1; }
fixed && { echo "nothing to do"; exit 0; }
if pin $NONE && fixed; then echo "headphone jack has its own volume now"; exit 0; fi
pin $BEFORE; echo "that did not work, back to the way it was"; exit 1
