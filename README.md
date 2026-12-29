# AYANEO 2S on SteamOS

One script that makes an AYANEO 2S behave more like a Steam Deck under SteamOS 3.9. It repairs the power limit, adds the
TDP slider and a battery charge limit to Steam's own menus, hands the buttons back to Steam, softens the vibration, turns the
joystick lights off during sleep, runs the fan more quietly and keeps the device from hanging for minutes when it falls asleep.

**Status:** worked out on one device in December 2026. This installer has run there several times, on a
system that already had the packages and drivers. A first installation from scratch has only been simulated. `charge` has not paused
the real battery yet, and `standby` and `sensor` are new and have passed only a first short test. Read [what was tested](#what-was-tested) before you use it.

| Module | Before | After |
|---|---|---|
| `tdp` | Handheld Daemon (HHD) shows a power limit, but the chip ignores it | The limit works: at 8 W the chip draws 10 W under full load, at 15 W it draws 17 W |
| `slider` | No TDP slider in Steam | Slider in the performance menu, 4 to 30 W |
| `controller` | Steam sees an Xbox controller | Steam sees a Steam Deck controller, with Deck layouts. Extra buttons not confirmed yet |
| `vibration` | Every menu tick is a 50 to 150 ms buzz at full strength | 20 ms clicks and softer rumble, strength 0 to 100 |
| `leds` | Joystick rings glow while the device sleeps | The driver switches them off for sleep |
| `fan` | 2540 rpm after a minute of full load at 15 W | 1500 rpm, 2 °C warmer, see [Fan](#fan) |
| `charge` | The battery always charges to 100 % | Charge limit in Steam's settings, for example 80 %. **New, not run on the real battery yet**, see [Charge limit](#charge-limit) |
| `standby` | Falling asleep sometimes takes one to two minutes with a black screen | It takes 0.2 seconds, even while false display events keep coming in. **New, five sleeps so far**, see [Sleep](#sleep) |
| `sensor` | A silent motion sensor is asked thousands of times a second, which keeps 9 % of a processor core busy | Its driver stays away. The controller service went from 9 to 3 %. Does nothing if your sensor works. **New** |

## Install

You need SteamOS 3.9 on an AYANEO 2S, a password for your user (`passwd`) and
[Handheld Daemon](https://github.com/hhd-dev/hhd) (HHD) 4.1 or newer, already running. HHD's own installer refuses to
run on SteamOS. On the device used here it most likely came from a
[community setup for the SuiPlay0X1](https://www.reddit.com/r/ayaneo/comments/1vd9kgu/how_i_turned_my_suiplay0x1_into_an_ayaneo_2s/),
which this project has not reviewed. `leds`, `vibration`, `charge`, `standby` and `sensor` do not need HHD.

Close your game, switch to desktop mode and open Konsole. Have a keyboard ready: the controller drops out for up to a
minute, and the script asks you how strong the vibration should be.

```bash
git clone https://github.com/t3mr0i/ayaneo-2s-steamos.git
cd ayaneo-2s-steamos
./install.sh --check
sudo ./install.sh
```

`--check` changes nothing. It lists the modules and says which ones cannot run and why. After the installation, shut the
device down completely and switch it on again. Without module names the script installs all nine, including the new `charge`, `standby` and `sensor`.

```bash
sudo ./install.sh tdp slider controller vibration leds fan standby sensor   # everything except the charge limit
sudo ./install.sh vibration fan            # only these modules
sudo ./install.sh --vibration-strength 10 vibration   # 0 is off, 100 is full, default 7
sudo ./install.sh --uninstall              # undo everything
sudo ./install.sh --uninstall fan          # undo one module
```

To get a newer version of this project, run this in its folder. `--check` marks what is outdated, your settings stay:

```bash
git pull
./install.sh --check
sudo ./install.sh
```

**After a SteamOS update, run `sudo ./install.sh` again.** Updates replace the system partition, and the three kernel
drivers live there. The settings in `/etc` are put on SteamOS's keep list.

## What the script does to your system

- It installs `acpi_call-dkms` and the headers for your exact kernel from Valve's package sources, with signatures checked.
  It stops if pacman wants to replace an installed package or add a kernel. pacman's free space check is left out for this
  one step, because it does not know that the system partition is compressed. The script checks for 250 MB itself.
- The package installation rebuilds the boot image (initramfs), as every driver package on SteamOS does. There is no backup
  copy of the old one.
- It downloads the source of two drivers at fixed versions, [ayaneo-platform](https://github.com/ShadowBlip/ayaneo-platform)
  and Linux' own `ayaneo-ec`, and compares checksums before building them.
- It switches write protection off only while it installs, then puts it back the way it was.
- It does not touch the BIOS, the embedded controller's firmware, the bootloader or the kernel command line.
- `controller` switches off HHD's own controller shortcuts and gives the power button back to SteamOS. The button then starts
  normal sleep and no longer HHD's hibernation, which kept failing on this device. With BIOS 2.16 that sleep drains the battery.
- If the controller does not come back after a change, that change is undone on the spot.
- Its log and your previous settings are in `~/.local/state/ayaneo-2s/`.

## Power

It works as on a Steam Deck, only with more room: 30 W instead of 15 W. While the TDP limit in Steam's performance menu is off, the
chip may take up to 30 W. On the idle desktop it still drew only 3.8 W. A game without a frame limit can use all of it, which
drains the battery fast: in Hi-Fi RUSH the whole device drew 43 to 51 W for minutes at a time. The
battery holds 49 Wh, so that is about one hour of play. Switch the limit on to choose any value from 4 to 30 W. For most games, 15 W, an automatic GPU clock and a frame
limit of 40 or 45 are a good start. These ways work side by side and stay in step:

- the TDP slider in Steam's performance menu (the ... button)
- HHD's own menu. It can jump to 8 W when you go down to 13 W or less. Set the value a second time then
- `steamosctl set-tdp-limit 15`, and every program that uses SteamOS' own interface like this command

The Decky plugin **PowerTools** cannot change the watts here. Version 2.0.3 does not recognise this chip. Leave it that way: its
profile for the 7840U goes up to 53 W, and it would write to the chip next to HHD.

At 7 W the graphics chip stayed at its lowest clock under load. At 15 W it was two and a half times as fast, in one short benchmark
run each. 30 W added another 23 % over 15 W, but the chip drew about twice as much, 37 instead of 18 W. If a game stays slow, look for a fixed GPU clock in the same menu and switch it off. If you want a fixed clock, it now
stays when the watts change. HHD used to reset it.

## Charge limit

**This module is new. It is installed on a real 2S, but has only controlled a simulated battery so far.** The driver it
replaces also controls the fan. The fan code is unchanged.

After the installation and a restart, Steam's settings should offer a battery charging limit from 50 to 100 %.

The 2S can only charge or pause, so a small service checks the battery every 20 seconds, pauses at your limit and
charges again 3 % below it. So the limit holds only while the device is on:

- Switched off on the charger, the battery always charges to 100 %.
- Asleep on the charger, it also charges to 100 %, unless charging was already paused when the device fell asleep. The pause should
  then last through the sleep, according to the driver's author.
- If the service stops for any reason, normal charging comes back.

SteamOS' kernel driver `ayaneo_ec` cannot pause charging on the 2S yet. The correction is part of Linux 7.4. The script builds
SteamOS' own version of the driver with only [that change](https://github.com/torvalds/linux/commit/9f7e4762f8200691e50c3fb5f74d06e834bf11e0)
and leaves the original file in place. If SteamOS ships a different driver one day, the module stops and says so. If that driver
already knows the 2S, nothing is built.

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

## Sleep

It depends on your BIOS, which comes in two variants. `cat /sys/class/dmi/id/bios_version` shows yours.

- **2.16**, internal label `OnlyS4`, means hibernation only. The firmware does not offer Linux a low-power sleep, so the chip
  stays partly awake. This device had it until 28 December 2026, and a battery at 44 % was empty some time within five days
  of standby. No driver can fix that.
- **2.15**, label `MS` for Modern Standby, is AYANEO's
  [download 20241112](https://wiki.ayaneo.com.cn/docs/TDFQwwVtgi7N5vkNglFcKi2wngg), described as "adds system sleep". The number
  is lower, but the files differ in little more than the sleep setting ([details](docs/findings.md)).

This device now runs 2.15. Linux finds the low-power sleep and AMD's power management device since then, and the modules kept
working. In one night of almost 16 hours of standby on battery, the charge went from 51 to 46 %, about 0.15 W. The chip was in its deepest
sleep all the time. Waking up takes about half a second. In
[this Bazzite thread](https://github.com/ublue-os/bazzite/issues/5580) an owner with the same package reports working sleep.

**Falling asleep is the weak spot.** Usually it takes 0.2 seconds, but several times it took 30 to 120 seconds with a black screen,
the fan on and no reaction to the power button. Once the device was switched off by force during that. It looks like false
events from the USB-C display connection: with no charger or USB device in the log, up to a thousand of them waited in the graphics driver, which
works through all of them before it sleeps ([details](docs/findings.md#falling-asleep-slowly)). With `standby`, the driver ignores
these events as long as no screen is connected. It looks for a screen when you plug in a charger, a dock or a USB device, when a
connected screen disappears, and when only a few display events come in, as from a television that is switched on. If a screen stays
dark anyway, let the device sleep once with the screen connected. None of this has been tried with a real screen yet.
`journalctl -u ayaneo-standby-guard` shows how many false events came in and at which port.

Flashing a BIOS can brick the device, and this project neither does it for you nor ships the files. With 2.16, shut the device
down when you will not use it for a day or more.

## What was tested

Each step was developed and run on one AYANEO 2S with SteamOS 3.9.10, kernel 7.2.15, HHD 4.1.12 and InputPlumber 0.78.0, on
BIOS 2.16 unless noted.

- **On the device:** `tdp`, `slider`, `controller`, `vibration` and `leds` as separate scripts, one after another. Power
  limit, slider and vibration were confirmed by measurement or by hand. After a full shutdown the power limit and the light
  setting were still there. After one sleep of twelve minutes the controller, the power limit and the vibration setting were
  too. The fan curve was measured with the measuring tool.
- **This installer on the device:** one run over the separate scripts, before `charge` existed. The other six modules reported
  ok, the controller came back, write protection was on again, and the idle fan went from 1850 to 1510 rpm. After a full shutdown the fan curve, the
  vibration setting, the controller and the power limit came back by themselves. In a sleep of nine seconds the fan service
  ran before and after as intended.
- **On BIOS 2.15:** after flashing, the same six modules were still active. 25 power limits between 4 and 30 W, up and down, set
  with `steamosctl`, all arrived in HHD. Two limits set in HHD arrived in SteamOS. A fixed GPU clock survived three changes of the
  watts. All of this from the desktop, not in a game. One sleep of two minutes worked, with the power button, on the charger.
- **30 W:** 45 seconds of full load on processor and graphics with the fan curve from this repository. The chip held 32 W and reached
  72 °C, still rising by about 1 °C every five seconds, with the fan at 3000 rpm.
- **`charge` so far:** the corrected driver is active on the device since a restart, but has not paused the real battery yet. The
  service switched a simulated battery correctly there. The owner of another 2S with BIOS 2.15
  [showed that pausing works](https://github.com/ublue-os/bazzite/issues/5506).
- **In simulation only:** a first installation from scratch and `--uninstall`. `tests/run.sh` runs both against a fake
  device, including failed builds, a controller that does not come back and repeated runs. `tests/test_services.py` checks the
  background services of `tdp` and `charge`.
- **`standby` so far:** its first version caught a real pile-up of 300 jobs on the idle desktop. The driver's switch stopped it from growing, but
  the waiting jobs still took their time. The current version keeps the switch on from the start. In Hi-Fi RUSH it ignored at least 241 false
  events in one minute without a single job waiting. Five sleeps since then took 0.2 seconds each. The device came back within a second, after a
  few seconds of sleep as well as after a whole night. The search for a screen was rewritten after that and has only run in the simulation.
- **`sensor` so far:** on the device the sensor's interrupts went from about 4800 a second to none, and InputPlumber from 9 to 2.8 % of a core. The
  controller kept working. The idle desktop drew 5.3 instead of about 6 W, measured on two different days.
- **Not confirmed yet:** whether the extra Xbox controller stays away after every sleep (the first version of the rule failed in some, the
  corrected one has held for three), how the vibration feels in a game at the new default, the charge limit on the real battery, the extra buttons and the Steam + X keyboard by hand, whether the lights are really dark in sleep,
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
| `python3 -I tools/game-log.py` | Record a game second by second and find out why it stutters |
| `bash tools/standby-log.sh` | Battery drain during sleep |
| `sudo bash tools/standby-test.sh` | Eight short sleeps in a row, for example in a game, to find hangs |
| `sudo bash experiments/motion-sensor.sh` | Try the other motion sensor driver. Failed here, undoes itself |
| `bash tests/run.sh` | Run the installer against a simulated device |

## Credits

[Handheld Daemon](https://github.com/hhd-dev/hhd) controls power and fan.
[InputPlumber](https://github.com/ShadowBlip/InputPlumber) runs the controller.
[ayaneo-platform](https://github.com/ShadowBlip/ayaneo-platform) (GPL-2.0, downloaded, not included) drives the lights.
The charge correction is by Antheas Kapenekakis, reported by Tiago Silva (GPL-2.0-or-later, `src/ayaneo-ec-2s.patch`).
The TDP bridge follows the idea of [hhd-steamos-bridge](https://github.com/OuinOuin74/hhd-steamos-bridge) (MIT).
Similar projects for sister devices:
[AIR 1S](https://github.com/jc-tanedo/ayaneo-air1s-steamos-fixes),
[SLIDE on CachyOS](https://github.com/dimitriuz/ayaneo-slide-fixes),
[SLIDE and Antec Core HS](https://github.com/jshsakura/ayaneo-slide-linux-fixes).

Not affiliated with AYANEO or Valve. MIT licence except for that patch, no warranty.
