# AYANEO 2S on SteamOS

One script that makes an AYANEO 2S work like a Steam Deck under SteamOS 3.9. It checks itself while it installs, undoes a step
that does not work, and is made to put itself back in order after a SteamOS update.

```bash
git clone https://github.com/t3mr0i/ayaneo-2s-steamos.git
./ayaneo-2s-steamos/install.sh
```

The name in brackets is the module, which you can install or remove on its own.

| What you notice | Before | After |
|---|---|---|
| Buttons (`controller`) | Setups with Handheld Daemon show Steam an Xbox controller | Steam sees a Steam Deck controller, with Deck layouts. LC and RC are L4 and R4 |
| Watts (`tdp`) | No TDP slider in Steam | Slider from 4 to 30 W. At 8 W the chip draws 9 to 10 W under full load, at 15 W it draws 17 W |
| Vibration (`vibration`) | Every menu tick is a 50 to 150 ms buzz at full strength | 20 ms clicks and softer rumble, strength 0 to 100 |
| Fan (`fan`) | 2540 rpm after a minute of full load at 15 W | 1500 rpm, 2 °C warmer |
| Battery (`charge`) | Always charges to 100 % | Charge limit in Steam's settings, for example 80 %. New, not run on the real battery yet |
| Lights (`leds`) | Joystick rings glow while the device sleeps, and change color with the charger | Off for sleep, and back to your color after plugging. New, nobody has watched it yet |
| Sleep (`standby`) | Falling asleep sometimes takes one to two minutes with a black screen | About 0.2 seconds in the sleeps measured so far |
| Motion control (`sensor`) | SteamOS can pick the wrong driver for the sensor, then it answers only zeros. And its numbers are too small for Steam | Finds the right driver, also for the other sensor in the SuiPlay0X1, and sends the numbers of a Steam Deck. The sensor of the SuiPlay0X1 answers. New, not tried in a game yet |
| Smooth picture (`display`) | 60 Hz only, so a game with 50 frames stutters | 48 to 60 Hz, switched by Steam's frame limit. New, not seen on the real screen yet |
| Wired headphones (`headphones`) | SteamOS turns the volume of the wrong jack, so they are almost silent | Should be normal. New, nobody has listened yet |

**Status, December 2026:** version 2 runs on one real device since 29 December, installed as an update from version 1. After a full restart all ten modules
are in order and `./ayaneo-doctor` finds no problem. "New" in the table means that nobody has confirmed the effect on a real device yet.

Not tried yet: a first installation on a fresh device, a real SteamOS update, and any device sold as an AYANEO 2S. The one it ran on is a **SuiPlay0X1 with the BIOS of the AYANEO 2S**, nearly
the same hardware. [This list](#what-was-tested) has the details. This is not an official AYANEO package.

## Install

**Look at your BIOS version first**, best while Windows is still on the device: `msinfo32` there, `cat /sys/class/dmi/id/bios_version` on SteamOS.
With version 2.16 the battery drains while the device sleeps, and AYANEO describes the change to 2.15 for Windows only. The section [Sleep](#sleep)
explains it.

**If you use Handheld Daemon:** the script switches it off and its menu disappears. `--uninstall` brings it back.

You need an AYANEO 2S with SteamOS 3.9 and an internet connection. Close your game and switch to desktop mode. Then either

- **without typing commands:** on this page tap *Code*, then *Download ZIP*. Unpack it and double-tap `AYANEO 2S` in the folder. The same window later finds problems, changes
  the vibration and removes everything. Or
- **in Konsole:** enter the two lines above. The script also asks how strong the vibration should be.

Have a keyboard ready, because the controller can drop out for up to a minute. The script asks for your password. If your device has none yet, it lets you choose one.

It downloads about 220 MB, so the time depends on your connection. Then shut the device down completely and switch it on again. If the installation was interrupted, run it again.

**If the device ever does not start properly afterwards:** hold the power button until it is off, then switch it on again. That start should go without
this package, so you can use the device and look for the reason ([details](#if-a-start-goes-wrong), only simulated so far).

More commands for Konsole:

```bash
cd ayaneo-2s-steamos
./install.sh --check                             # look only, changes nothing
./install.sh vibration fan                       # only these modules
./install.sh --vibration-strength 10 vibration   # 0 is off, 100 is full, default 7
./install.sh --uninstall                         # undo everything
./install.sh --uninstall fan                     # undo one module
git pull && ./install.sh                         # newer version, your settings stay
```

**After a SteamOS update you should not have to do anything** (only simulated so far). The settings are on SteamOS' keep list. The kernel drivers have to be built
again for a new kernel. The device does that by itself in the background as soon as it is online, but not over a phone hotspot. Until then the
fan curve still works, the watt slider, the charge limit and the lights do not. On a SuiPlay0X1 motion control waits for its driver too.

**A newer version of this package,** if you used the ZIP: download it again and choose *Set up everything, or update it*. Your settings stay.

## Something does not work

Double-tap `AYANEO 2S` again and choose *Find out why something does not work*. The same in Konsole, if you used the first two lines on this page:

```bash
cd ~/ayaneo-2s-steamos
./ayaneo-doctor             # says what is wrong and what helps, changes nothing
./ayaneo-doctor --test      # also checks for ten seconds that the chip obeys the power limit
./ayaneo-doctor --report    # writes ayaneo-report.txt without names, addresses and serial numbers
```

A module that does not fit your device, for example because of another screen, is left out, and the script says so. If the advice does not help, [open an issue](https://github.com/t3mr0i/ayaneo-2s-steamos/issues/new/choose) and attach the report.
`./install.sh --uninstall` undoes everything.

### If a start goes wrong

A start counts as good after two minutes with a working controller, or when the device is shut down properly before that. After any other start, the next one
leaves out the drivers, services, vibration and picture settings of this package. The controller stays. `./ayaneo-doctor` then says so, and which driver it was, if one
crashed. The start after that tries again, in case only the battery was empty. If that goes wrong too, the package stays out until SteamOS brings a new
kernel or you run `./install.sh` again. This is meant to end a loop of crashes. Only tried with simulated ones so far.

## What the script does to your system

- It leaves SteamOS' system partition alone. Write protection stays on, no package is installed there, and the kernel, the boot image, the
  BIOS and the embedded controller's firmware stay as they are.
- It builds three drivers for your exact kernel in a folder of its own: `acpi_call`, [ayaneo-platform](https://github.com/ShadowBlip/ayaneo-platform)
  and Linux' own `ayaneo-ec` with [one correction](#charge-limit). A device with the sensor of the SuiPlay0X1 gets a small fourth one, `ayaneo-bmi323`.
  Compiler and kernel headers come from Valve's package server, with signatures
  checked. The driver sources are fixed versions, `acpi_call` from Valve and the others [in this repository](src/drivers). This downloads about 220 MB,
  needs 2.5 GB in `/home` for a moment, and is deleted afterwards.
- The drivers and a copy of this script are in `/home/.ayaneo-2s`, which only root can change. Small services in `/etc/systemd/system` load the
  drivers, set the watts, run the fan, watch the charge limit and keep the display detection quiet. Only the one that rebuilds the drivers after an update goes online.
- [Handheld Daemon](https://github.com/hhd-dev/hhd) (HHD), which many setups for this device use, is switched off, because two programs must not set the same
  watts and fan. Its menu is gone then. It is not deleted, and `--uninstall` switches it on again with your settings.
- During the installation the script limits the chip to 8 W, loads the processor for a few seconds and measures. If the chip does not obey, the
  previous state comes back. The same happens if the controller does not return or the fan service does not take over.
- The log and your previous settings are in `~/.local/state/ayaneo-2s/`.

## Power

It works as on a Steam Deck, only with more room: 30 W instead of 15 W. While the TDP limit in Steam's performance menu is off, the
chip may take up to 30 W. A game without a frame limit can use all of it, which drains the battery fast: in Hi-Fi RUSH the whole device drew
43 to 51 W for minutes at a time. The battery holds 49 Wh, so that is about one hour of play. Switch the limit on to choose any value from 4 to 30 W.

A good start for most games is **15 W and a frame limit of 48**. Nobody has looked at 48 Hz on the real screen yet, so go back to 60 if it flickers:

- 15 W gives 84 % of the speed of 30 W for about half the power. 8 W gives half the speed of 15 W, also for half the power.
- A frame limit saves on top of that. 48 instead of 60 frames took 13 % off the chip's power in one test.
- With a limit from 48 to 60, the panel runs at the same rate, so every frame is shown once. 24 to 30 works too, because each frame is then shown
  twice. At 40 or 45 the panel stays at 60 Hz and the picture stutters.

`steamosctl set-tdp-limit 15` does the same as the slider. Leave the watt settings of Decky plugins such as PowerTools and SimpleDeckyTDP alone,
they would write to the chip as well. If a game stays slow, look for a fixed GPU clock in Steam's performance menu and switch it off.

## Charge limit

After the restart, Steam's settings offer a battery charging limit from 50 to 100 %. The 2S can only charge or pause, so a small service
checks the battery every 20 seconds, pauses at your limit and charges again 3 % below it. So the limit holds only while the device is on:

- Switched off on the charger, the battery always charges to 100 %.
- Asleep on the charger, it also charges to 100 %, unless charging was already paused when the device fell asleep. The pause should
  then last through the sleep, according to the driver's author.
- If the service stops for any reason, normal charging comes back.

SteamOS' kernel driver `ayaneo_ec` cannot pause charging on the 2S yet. The correction is part of Linux 7.4. The script builds
SteamOS' own version of the driver with only [that change](https://github.com/torvalds/linux/commit/9f7e4762f8200691e50c3fb5f74d06e834bf11e0).
If SteamOS ships a different driver one day, the module stops and says so. If that driver already knows the 2S, nothing is built.

## Fan

The firmware spins the fan up long before the chip gets warm. One minute with all CPU threads busy, 15 W limit, on battery:

| | Fan idle | Fan at the end | CPU at the end | GPU at the end |
|---|---|---|---|---|
| Firmware | 1790 rpm | 2540 rpm | 51 °C | 43 °C |
| This curve | 1490 rpm | 1500 rpm | 53 °C | 46 °C |

At 25 W this curve reached 2530 rpm, 73 °C at the CPU and 60 °C at the GPU after two minutes, still rising slowly. With processor and graphics at
full load at 30 W, the chip reached 72 °C after 45 seconds, still rising by about 1 °C every five seconds, with the fan at 3000 rpm. A long game at
30 W has not been measured. The chip slows itself down only near 100 °C.

The curve follows the GPU temperature. The processor counts too, less 13 °C, because it was that much hotter in the run at 25 W. You can change the
curve in `/etc/ayaneo-fan/curve`, then `sudo systemctl restart ayaneo-fan`:

| GPU temperature | 40 °C | 45 | 50 | 55 | 60 | 65 | 70 | 80 | 90 |
|---|---|---|---|---|---|---|---|---|---|
| Fan | 20 % | 24 % | 30 % | 36 % | 44 % | 54 % | 66 % | 85 % | 100 % |

20 % is about 1500 rpm. The service refuses a curve that goes below 20 %, or stays under 30 % at 60 °C, 55 % at 75 °C or 85 % at 90 °C. It switches
to full speed at 90 °C at the GPU or 95 °C at the CPU. If it crashes, the firmware has the fan back in under a second, if it hangs, in five. Before
sleep the firmware takes over too.

## Sleep

It depends on your BIOS, which comes in two variants. `./ayaneo-doctor` tells you if yours is the wrong one.

- **2.15**, label `MS` for Modern Standby, is AYANEO's [download 20241112](https://wiki.ayaneo.com.cn/docs/TDFQwwVtgi7N5vkNglFcKi2wngg), described as
  "adds system sleep". In one night of almost 16 hours on battery, the charge went from 51 to 46 %. Waking up takes about half a second.
- **2.16**, internal label `OnlyS4`, means hibernation only. The chip stays partly awake during sleep. With it, a battery at 44 % was empty some time
  within five days of standby. No driver can fix that. The number is higher, but the files differ in little more than the sleep setting ([details](docs/findings.md)).

Flashing a BIOS can brick the device, and this project neither does it for you nor ships the files. With 2.16, shut the device
down when you will not use it for a day or more.

**Falling asleep** used to take 30 to 120 seconds at times, with a black screen and no reaction to the power button. The USB-C display
connection sends false events, up to a thousand of them piled up in the graphics driver, and it works through all of them before it
sleeps ([details](docs/findings.md#falling-asleep-slowly)). With `standby`, the driver ignores them as long as no screen is connected. It looks for a
screen when you plug in a charger, a dock or a USB device, when a connected screen disappears, and when only a few events come in, as from a
television that is switched on. If a screen stays dark anyway, let the device sleep once with the screen connected.

## What was tested

One SuiPlay0X1 that its owner flashed with the BIOS of the AYANEO 2S, SteamOS 3.9.10, kernel 7.2.15, BIOS 2.15, screen `MLI0105`, sound chip `1f66:0103`.
Linux sees an AYANEO 2S. The differences found so far are the motion sensor and the extra buttons. Nothing here has run on a device sold as a 2S yet. Does it run on yours, or not?
Send the [report](#something-does-not-work), it names these parts. There are 2S devices with other screens.

| | On the device | Not tested on the device |
|---|---|---|
| Whole script | Update from version 1 to version 2 and to a newer version 2, all ten modules, then a full restart | First installation on a fresh device, SteamOS update, going back, the windows of the double-tap start (looked at, not used) |
| Start guard | Recognises a good start | A real crash |
| `controller` | In use. The four extra buttons of the SuiPlay0X1 arrive as L4, R4, Steam and quick menu | The extra buttons of a real 2S, which send other keys |
| `tdp` | The new service: at a limit of 8 W the chip took 9 to 10 W under full load, also after a restart. Before that 25 values from 4 to 30 W with the same command, sent by HHD | |
| `vibration` | In use, strength chosen by hand | |
| `fan` | The curve, measured. The new service runs the fan, and in a trial with a fake fan it gave way after a crash and a hang | |
| `charge` | The driver runs | Pausing the real battery. [Another owner](https://github.com/ublue-os/bazzite/issues/5506) showed that it works |
| `leds` | The driver runs, setting kept after a restart | Nobody has watched the lights during sleep or after plugging |
| `standby` | Seven sleeps of up to 16 hours, in games too, all with the version before the last change | An external screen. The last change has searched for a screen several times with none connected, but not slept yet |
| `sensor` | The sensor of the SuiPlay0X1 delivers values, and Steam gets 1 g as 16064, where a Steam Deck has 16384. Held for playing and tilted to every side, the directions are right | A game, and the sensor of a real 2S |
| `display` | The script loads, the rates add up | Whether 48 Hz flickers |
| `headphones` | The mix-up is visible in the sound driver. [Nobara](https://github.com/Nobara-Project/rpm-sources/blob/HEAD/baseos/kernel/mainline/6.16/ayaneo-headset-fix.patch) corrects the same chip. After a restart, headphones and speakers have separate volumes | Nobody has listened yet |
| Drivers | Built on the device and loaded from `/home` | |

`tests/run.sh` runs the installer against a simulated device with more than 300 checks, for example failed builds, downloads that break off, an
interrupted installation, a chip that ignores the limit and a controller that does not come back.

**What a Steam Deck does and this device does not:**

- Real HD haptics. The motor is only reachable as an Xbox-style rumble motor.
- Downloads while the screen is off. Steam does not offer them here: its log says that the device does not support them.

Some 2S devices have a fingerprint reader, which has no Linux driver. Other models, even close relatives such as the AIR 1S, are refused. So is a
SuiPlay0X1 with its own BIOS, because nobody has tried that.

[docs/findings.md](docs/findings.md) has the measurements, the dead ends and the open questions.

## Tools

| Command | Purpose |
|---|---|
| `python3 -I tools/game-log.py` | Record a game second by second and find out why it stutters |
| `python3 -I tools/button-log.py` | See which buttons reach Steam |
| `bash tools/standby-log.sh` | Battery drain during sleep |
| `sudo bash tools/standby-test.sh` | Eight short sleeps in a row, for example in a game, to find hangs |
| `sudo python3 -I tools/fan-measure.py curve` | Fan and temperatures under load, `firmware` instead of `curve` to compare |
| `sudo bash tools/vibration-test.sh` | Feel both rumble channels and grade them |
| `bash tests/run.sh` | Run the installer against a simulated device |

## Credits

[Handheld Daemon](https://github.com/hhd-dev/hhd) (LGPL-2.1) worked out how this chip takes its power limits. `src/tdp.py` sends the same command.
[InputPlumber](https://github.com/ShadowBlip/InputPlumber) runs the controller.
[ayaneo-platform](https://github.com/ShadowBlip/ayaneo-platform) (GPL-2.0-or-later) drives the lights.
[TiPSilva/ayaneo-leds](https://github.com/TiPSilva/ayaneo-leds) found out that the firmware repaints them when the charger changes.
`src/drivers/ayaneo-bmi323.c` is derived from Linux' driver for the BMI323 by Jagath Jog J (GPL-2.0).
[rare-os](https://github.com/rare-market/rare-os) showed that the SuiPlay0X1 has this sensor.
The charge correction is by Antheas Kapenekakis, reported by Tiago Silva (GPL-2.0-or-later, `src/ayaneo-ec-2s.patch`).
Similar projects for sister devices:
[AIR 1S](https://github.com/jc-tanedo/ayaneo-air1s-steamos-fixes),
[SLIDE on CachyOS](https://github.com/dimitriuz/ayaneo-slide-fixes),
[SLIDE and Antec Core HS](https://github.com/jshsakura/ayaneo-slide-linux-fixes).

Not affiliated with AYANEO or Valve. MIT licence except for that patch and `src/drivers`, no warranty.
