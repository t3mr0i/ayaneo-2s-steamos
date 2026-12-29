#!/bin/bash
# Loads the drivers this project built for the running kernel, in the order of the list "wanted". Runs at every start.
# Ends with an error if one is missing, for example after a SteamOS update. Then ayaneo-repair.service builds it again.
T=${AYA_TEST_ROOT:-} K=$(uname -r) D=$T/home/.ayaneo-2s BAD=0
loaded() { grep -qs "^${1//-/_} " "$T/proc/modules"; }
while read -r name; do
  [ -n "$name" ] || continue
  loaded "$name" && continue
  f=$D/drivers/$K/$name.ko
  [ -e "$f" ] || { echo "$name: not built for $K yet"; BAD=1; continue; }
  for need in $(modinfo -F depends "$f" | tr , ' '); do modprobe "$need"; done
  # If this one crashes the kernel, start-guard.sh finds its name at the next start
  echo "$name" >"$D/state/loading"; sync "$D/state/loading" "$D/state"
  if insmod "$f"; then echo "$name: loaded"; else BAD=1; fi
  rm -f "$T/home/.ayaneo-2s/state/loading"
done < <(cat "$D/wanted" 2>/dev/null)
# If the corrected battery driver is missing or does not load, SteamOS' own version runs the fan. It is on the blacklist, so it has
# to be asked for by name
if [ -e "$T/etc/modprobe.d/ayaneo-ec.conf" ] && ! loaded ayaneo_ec; then echo "ayaneo_ec: taking SteamOS' own version"; modprobe ayaneo_ec; BAD=1; fi
exit $BAD
