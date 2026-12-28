# AYANEO 2S on SteamOS

One script that makes an AYANEO 2S behave more like a Steam Deck under SteamOS 3.9. It repairs the power limit, adds the
TDP slider to Steam's own menu, hands the buttons back to Steam, softens the vibration, turns the joystick lights off
during sleep and runs the fan more quietly.

**Status:** worked out on one device in December 2026. This installer has run there once, on a system
that already had the packages and drivers. A first installation from scratch has only been simulated. Read
[what was tested](#what-was-tested) before you use it.

| Module | Before | After |
|---|---|---|
| `tdp` | Handheld Daemon (HHD) shows a power limit, but the chip ignores it | The limit works: at 8 W the chip draws 10 W under full load, at 15 W it draws 17 W |
| `slider` | No TDP slider in Steam | Slider in the performance menu, 4 to 30 W |
| `controller` | Steam sees an Xbox controller | Steam sees a Steam Deck controller, with Deck layouts. Extra buttons not confirmed yet |
| `vibration` | Every menu tick is a 50 to 150 ms buzz at full strength | 20 ms clicks and softer rumble, in three levels |
| `leds` | Joystick rings glow while the device sleeps | The driver switches them off for sleep |
| `fan` | 2540 rpm after a minute of full load at 15 W | 1500 rpm, 2 °C warmer, see [Fan](#fan) |

## Install

You need SteamOS 3.9 on an AYANEO 2S, a password for your user (`passwd`) and
[Handheld Daemon](https://github.com/hhd-dev/hhd) (HHD) 4.1 or newer, already running. HHD's own installer refuses to
run on SteamOS. On the device used here it most likely came from a
[community setup for the SuiPlay0X1](https://www.reddit.com/r/ayaneo/comments/1vd9kgu/how_i_turned_my_suiplay0x1_into_an_ayaneo_2s/),
which this project has not reviewed. `leds` and `vibration` do not need HHD.

Close your game, switch to desktop mode and open Konsole. Have a keyboard ready: the controller drops out for up to a
minute, and the script asks you which vibration level feels best.

```bash
git clone https://github.com/t3mr0i/ayaneo-2s-steamos.git
cd ayaneo-2s-steamos
./install.sh --check
sudo ./install.sh
```

`--check` changes nothing. It lists the modules and says which ones cannot run and why. After the installation, shut the
device down completely and switch it on again.

```bash
sudo ./install.sh vibration fan            # only these modules
sudo ./install.sh --vibration-level 2 vibration   # 1 fine, 2 medium, 3 strong
sudo ./install.sh --uninstall              # undo everything
sudo ./install.sh --uninstall fan          # undo one module
```

**After a SteamOS update, run `sudo ./install.sh` again.** Updates replace the system partition, and the two kernel
drivers live there. The settings in `/etc` are put on SteamOS's keep list.

## What the script does to your system

- It installs `acpi_call-dkms` and the headers for your exact kernel from Valve's package sources, with signatures checked.
  It stops if pacman wants to replace an installed package or add a kernel. pacman's free space check is left out for this
  one step, because it does not know that the system partition is compressed. The script checks for 250 MB itself.
- The package installation rebuilds the boot image (initramfs), as every driver package on SteamOS does. There is no backup
  copy of the old one.
- It downloads one driver, [ayaneo-platform](https://github.com/ShadowBlip/ayaneo-platform), at a fixed commit and compares
  checksums before building it.
- It switches write protection off only while it installs, then puts it back the way it was.
- It does not touch the BIOS, the embedded controller's firmware, the bootloader or the kernel command line.
- `controller` switches off HHD's own controller shortcuts and gives the power button back to SteamOS. The button then starts
  normal sleep, which drains the battery, and no longer HHD's hibernation, which kept failing on this device.
- If the controller does not come back after a change, that change is undone on the spot.
- Its log and your previous settings are in `~/.local/state/ayaneo-2s/`.

## Fan

The firmware spins the fan up long before the chip gets warm. One minute with all CPU threads busy, 15 W limit, measured one
after the other on battery:

| | Fan idle | Fan at the end | CPU at the end | GPU at the end |
|---|---|---|---|---|
| Firmware | 1790 rpm | 2540 rpm | 51 °C | 43 °C |
| This curve | 1490 rpm | 1500 rpm | 53 °C | 46 °C |

At a 25 W limit this curve reached 2530 rpm, 73 °C at the CPU and 60 °C at the GPU after two minutes, still rising slowly.
The chip slows itself down only near 100 °C.

The curve runs in HHD and follows the GPU temperature:

| GPU temperature | 40 °C | 45 | 50 | 55 | 60 | 65 | 70 | 80 | 90 |
|---|---|---|---|---|---|---|---|---|---|
| Fan | 20 % | 24 % | 30 % | 36 % | 44 % | 54 % | 66 % | 85 % | 100 % |

20 % is about 1500 rpm, 25 % about 1800, 30 % about 2100. The fan never stops. Before the device goes to sleep, a small
service gives the fan back to the firmware, because the kernel driver does not do that itself for normal sleep.

These tests loaded the CPU, not a game, and lasted minutes, not hours. If HHD is killed hard, the fan keeps its last speed
until HHD runs again. `sudo ./install.sh --uninstall fan` brings the firmware's control back.

To compare on your device: `python3 -I tools/fan-measure.py firmware`, then `python3 -I tools/fan-measure.py quiet`.

## Sleep: the biggest open problem

The 2S has no deep sleep under Linux. Its firmware does not offer the power state, so the chip stays partly awake. On this
device a battery at 44 % was empty some time within five days of standby. No driver can fix that.

The BIOS comes in two variants. This device has 2.16 with the internal label `OnlyS4`, which means hibernation only. AYANEO's
[download 20241112](https://wiki.ayaneo.com.cn/docs/TDFQwwVtgi7N5vkNglFcKi2wngg), described as "adds system sleep", contains
2.15 with the label `MS` for Modern Standby. The number is lower, but the files differ in little more than the sleep setting
([details](docs/findings.md)). In
[this Bazzite thread](https://github.com/ublue-os/bazzite/issues/5580) an owner who has it reports working sleep. It has not
been tried here yet. Flashing a BIOS can brick the device. Until then, shut the device down when you will not use it for a
day or more.

## What was tested

Each step was developed and run on one AYANEO 2S with SteamOS 3.9.10, kernel 7.2.15, HHD 4.1.12 and InputPlumber 0.78.0.

- **On the device:** `tdp`, `slider`, `controller`, `vibration` and `leds` as separate scripts, one after another. Power
  limit, slider and vibration were confirmed by measurement or by hand. After a full shutdown the power limit and the light
  setting were still there. After one sleep of twelve minutes the controller, the power limit and the vibration setting were
  too. The fan curve was measured with the measuring tool.
- **This installer on the device:** one run over the separate scripts. All six modules reported ok, the controller came
  back, write protection was on again, and the idle fan went from 1850 to 1510 rpm. After a full shutdown the fan curve, the
  vibration setting, the controller and the power limit came back by themselves. In a sleep of nine seconds the fan service
  ran before and after as intended.
- **In simulation only:** a first installation from scratch and `--uninstall`. `tests/run.sh` runs both against a fake
  device, including failed builds, a controller that does not come back and repeated runs.
- **Not confirmed yet:** the extra buttons and the Steam + X keyboard by hand, whether the lights are really dark in sleep,
  how the fan behaves during a long sleep, and the fan curve in a long game.

Known gaps on this device: the motion sensor stays silent, and the vibration motor is only reachable as an Xbox-style
rumble motor, so real HD haptics are out of reach for now.

[docs/findings.md](docs/findings.md) has the measurements, the dead ends and the open questions.

## Tools

| Command | Purpose |
|---|---|
| `python3 -I tools/fan-measure.py quiet` | Compare fan curves under load |
| `sudo bash tools/vibration-test.sh` | Feel both rumble channels and grade them |
| `python3 -I tools/button-log.py` | See which buttons reach Steam |
| `bash tools/standby-log.sh` | Battery drain during sleep |
| `sudo bash experiments/motion-sensor.sh` | Try the other motion sensor driver. Failed here, undoes itself |
| `bash tests/run.sh` | Run the installer against a simulated device |

## Credits

[Handheld Daemon](https://github.com/hhd-dev/hhd) controls power and fan.
[InputPlumber](https://github.com/ShadowBlip/InputPlumber) runs the controller.
[ayaneo-platform](https://github.com/ShadowBlip/ayaneo-platform) (GPL-2.0, downloaded, not included) drives the lights.
The TDP bridge follows the idea of [hhd-steamos-bridge](https://github.com/OuinOuin74/hhd-steamos-bridge) (MIT).
Similar projects for sister devices:
[AIR 1S](https://github.com/jc-tanedo/ayaneo-air1s-steamos-fixes),
[SLIDE on CachyOS](https://github.com/dimitriuz/ayaneo-slide-fixes),
[SLIDE and Antec Core HS](https://github.com/jshsakura/ayaneo-slide-linux-fixes).

Not affiliated with AYANEO or Valve. MIT licence, no warranty.
