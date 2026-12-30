# Changes

## 2.0.0, December 2026

- One script for everything. It asks for the password itself, checks its work, undoes what does not work and can be interrupted.
- Made for a fresh SteamOS too, only simulated so far. Handheld Daemon is no longer needed and is switched off. `--uninstall` brings it back.
- Leaves the system partition alone. Drivers live in `/home/.ayaneo-2s` and are built again by themselves after a SteamOS update, also only simulated so far.
- Own services for watts and fan. The installer checks that the chip obeys, and the firmware has the fan back within seconds if the service fails.
- New: `display` (48 to 60 Hz), `headphones` (volume at the jack), `ayaneo-doctor`.
- `slider` is now part of `tdp`. A limit below 30 W holds from the first second, as on a Steam Deck. Handheld Daemon allowed 2 W more for the first minutes.
- `sensor` tries the right driver first, so it no longer switches off a working sensor. It also brings a driver for the BMI323, the sensor of a SuiPlay0X1 with the
  BIOS of the 2S. Before, such a sensor was taken for a broken one. A disturbed transfer no longer ends motion control until the next restart,
  and neither does a sensor that is silent for up to a minute, so far only tested with a fake chip. A sensor that has worked before is never switched off.
  And it no longer depends on luck at the start whether Steam gets it: a service for tablets sometimes blocked it at the wrong moment.
- Motion control sends the numbers of a Steam Deck. InputPlumber 0.78 sent gravity as 10 instead of 16384, and turns a quarter too slow.
- `controller` knows the four extra buttons of the SuiPlay0X1. If the controller service crashes, it comes back by itself.
- `leds` shows the battery in the joystick rings while it charges, and keeps a color of your own for the rest of the time.
- New: the window has a page with a large picture for each setting: vibration, fan curve, ring color and charge lights. A change counts at once and needs no password. The window takes
  the color of your rings, and shows watts, temperature, fan and battery.
- New: a start guard. After a start that went wrong, the next one goes without this package.
- A module that does not fit the device is left out without calling the installation failed. The summary gives the reason for everything that did not work.
- New: one file to download and a window made for touch and controller, instead of a ZIP and typed commands.

To go back: `./install.sh --uninstall`, then `git checkout e4fb15b` and `sudo ./install.sh`.

## 1

The version until 29 December 2026: needs Handheld Daemon and installs its drivers on the system partition.
