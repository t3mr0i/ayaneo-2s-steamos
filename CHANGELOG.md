# Changes

## 2.0.0, not released yet

- One script for everything. It asks for the password itself, checks its work, undoes what does not work and can be interrupted.
- Works on a fresh SteamOS. Handheld Daemon is no longer needed and is switched off. `--uninstall` brings it back.
- Leaves the system partition alone. Drivers live in `/home/.ayaneo-2s` and are built again by themselves after a SteamOS update.
- Own services for watts and fan. The installer checks that the chip obeys, and the firmware has the fan back within seconds if the service fails.
- New: `display` (48 to 60 Hz), `headphones` (volume at the jack), `ayaneo-doctor`.
- `slider` is now part of `tdp`.
- `sensor` tries the right driver first, so it no longer switches off a working sensor. It also brings a driver for the BMI323, the sensor of a SuiPlay0X1 with the
  BIOS of the 2S. Before, such a sensor was taken for a broken one.
- Motion control sends the numbers of a Steam Deck. InputPlumber 0.78 sent gravity as 10 instead of 16384, and turns a quarter too slow.
- `controller` knows the four extra buttons of the SuiPlay0X1. If the controller service crashes, it comes back by itself.
- `leds` brings your color back after the charger was plugged in or out.
- New: a start guard. After a start that went wrong, the next one goes without this package.
- New: double-tap `AYANEO 2S` instead of typing commands.

To go back: `./install.sh --uninstall`, then `git checkout 520b424` and `sudo ./install.sh`.

## 1

The version until 29 December 2026: needs Handheld Daemon and installs its drivers on the system partition.
