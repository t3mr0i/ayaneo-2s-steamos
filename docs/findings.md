# Findings

Everything learned on one device between 23 and 29 December 2026: what was wrong, what fixed it, and what did not.

Device: a SuiPlay0X1 with the BIOS of the AYANEO 2S, so Linux and this page call it an AYANEO 2S. Ryzen 7 7840U, Radeon 780M, BIOS 2.16_S20 until 28 December and 2.15_S20 since, SteamOS 3.9.10, kernel
7.2.15-valve-stable3.9-3-1-neptune-72, HHD 4.1.12, SteamOS Manager 26.4.1, InputPlumber 0.78.0. A community setup script
for SteamOS 3.8 had been run on it before.

## Power limit

**Problem.** HHD offered a TDP setting but logged errors. Without a limit, 16 busy threads drew 18 W, then 16 W.

**Cause.** HHD talks to the chip through the kernel module `acpi_call`, which was missing. The community script had
downloaded it but not installed it. The likely reason: the kernel headers unpack to about 330 MB, 333 MB were free, and
pacman wants a reserve. The system partition is compressed, so the headers really take about 116 MB.

**Fix.** Install the headers and `acpi_call-dkms` without pacman's space check, for that one transaction. The build also
needs `pahole`, which pacman pulls in.

| Limit in HHD | Chip power under full load, settled | Work units in 20 s |
|---|---|---|
| none effective | 16 W | 496 |
| 15 W | 17 W | 524 |
| 8 W | 10 W | 299 |

The chip draws 2 W more than the setting because HHD allows a small boost. Steam's performance overlay shows a higher
number still. That is most likely the battery drain of the whole device: at a 7 W limit the chip drew 9 W and the
battery supplied about 18 W.

**HHD bug.** Going from more than 13 W to 9 to 13 W makes HHD 4.1.12 jump to 8 W. Its power profile service reports the
profile "power" back to itself, which loads that profile's default. Setting the value a second time holds.

**Graphics under load.** One short run each of vkmark's blur scene at 1920 x 1200, on the charger:

| Setting | GPU clock | Frames per second |
|---|---|---|
| 7 W | 800 MHz | 1082 |
| 15 W | 2064 MHz | 2653 |
| 15 W, clock fixed at 1600 MHz in Steam | 1600 MHz | 1668 |

So 7 W leaves the GPU at its lowest clock. A fixed clock costs speed at 15 W.

**PowerTools.** The Decky plugin 2.0.3 has a profile for this chip, but its search pattern expects two spaces in the name where the
2S reports one. It falls back to "Unknown" without a watt setting. That is just as well: the profile allows 53 W.

## TDP slider in Steam

SteamOS Manager had no `TdpLimit1` interface for the 2S. Version 26.4.1 can take one from another service through a file in
`/etc/steamos-manager/remotes.d`. If you switch the TDP limit off in Steam, Steam sends the maximum, 30 W. Version 1 of this project
passed the value on to HHD. Version 2 sends it to the chip itself.

## Without Handheld Daemon

Version 1 needed HHD for watts and fan, and it built its drivers on the system partition. Every SteamOS update removed both, and a
new device had no way to get HHD, because its installer refuses SteamOS. Three ways out were worked out independently and compared:

| | For | Against |
|---|---|---|
| Keep HHD, install a fixed version of it into the system image after every update | Nothing changes for current users | About 60 extra packages, 250 MB on a partition with 225 MB free, write protection off, and again after each update |
| Own small service for each job, drivers in `/home` | Nothing on the system partition, survives updates | Has to be written and tested, HHD's menu is gone |
| Wait for a kernel driver | The clean way | Linux 7.2 has none for this chip's power limit, and no date for one |

The second won. What would have ruled it out: a driver that does not run when loaded from `/home`, or 12 W that do not arrive at the chip.
The installer checks the watts on every device and goes back if they do not arrive.

**The command.** The firmware function is `\_SB.ALIB` with function 0x0c and four values: lasting, 10 second and short peak power, and the
skin temperature limit in watts. `src/tdp.py` builds the same bytes as HHD 4.1.12 at 30 W, compared with HHD's own log. Below that it differs in one value: HHD allows 2 W
more for the 10 second average. In a game on 29 December with a limit of 11 W the chip took 13 W for more than three minutes that way, and only then came down. Valve's
[steamos-manager](https://github.com/evlaV/steamos-manager/blob/HEAD/steamos-manager/src/power.rs) writes the same number to both limits on a Steam Deck, so here the 10 second value is the limit itself now.
The short peak stays, because it takes the edge off sudden load. Not measured yet.

**Where the battery goes in a game.** One game on 29 December, chip and whole device: 30.6 and 47.4 W at 30 W, 13.0 and 22.3 W at 11 W,
9.0 and 16.2 W at 9 W (only 16 seconds, the graphics chip stood at its lowest clock). So with a low limit 7 to 9 W go to the
screen, memory, SSD, wireless, fan and losses, and at 30 W about 17 W, probably because the memory works harder and the losses grow with the current.

**Building the drivers.** `pacman --root` fills a folder with compiler and headers, `bwrap` builds in it without network. On the device: 28 seconds
to load and unpack, one second per driver. The results have the same `srcversion` as the drivers built by DKMS. The headers for a kernel that is
no longer the newest are still on Valve's server.

**If a service dies.** Tried on the device with a fake fan: after `kill -9` the firmware has the fan after less than 0.7 s, after a hang
after 4.9 s, and the service comes back by itself.

**If the installation or the repair is cut off.** The list of modules and the copy for the repair are written before each module starts, so the device
finishes the work at the next start or the next run. Tried on the device in a folder of its own: an empty driver file was built again, and a second
attempt took the 220 MB from what was already loaded.

**If a start goes wrong.** SteamOS sets `kernel.panic=-1` and `panic_on_oops=1`, so it restarts at once after a kernel crash. The drivers load again at every start,
and both system images share them, so going back to the previous SteamOS would not help. A driver that crashes would restart the device for ever. `src/start-guard.sh` notes
every start before anything else of this package runs, and takes the note back when the start was good. Simulated ten times in a row with a driver that crashes at every start: without the guard
ten crashes, with it the second start works and the package gives up after the third.

## What saves power, and what does not

On battery, 29 December, chip power from `power1_average`:

| Limit | vkmark, frames per second | Chip | Frames per joule |
|---|---|---|---|
| 8 W | 1321 | 9.9 W | 133 |
| 15 W | 2532 | 19.0 W | 133 |
| 30 W | 3005 | 35.9 W | 84 |

- **A frame limit** saves on top of the watt limit. An artificial game with fixed work per frame drew 32.6 W at 48 and 37.6 W at 60 frames per second, one run each.
- **Even frames.** The panel runs at 60 Hz. At a limit of 40 or 45 some frames stay on screen longer than others. The panel's own timing also
  works with a slower pixel clock, so `display` offers 48 to 60 Hz to gamescope, as Valve's own files do for the Steam Deck LCD.
- **Processor boost off** saved nothing measurable. At 15 W it made 24 % of the frames late instead of 0.3 %. It stays on. A first test had shown half the
  power, but its helper threads were busy waiting, which a game does not do.
- **The scheduler `scx_lavd`** made no difference at 15 W under overload.
- **SSD trim, PCIe, Wi-Fi and SSD power saving, compressed swap**: SteamOS already does all of it. Starting up takes 13.5 s, with nothing to gain.

**15 or 30 W.** Two short runs of vkmark (blur, 1920x1200) each, GPU clock automatic, on the charger:

| Limit | Frames per second | GPU clock | Drawn by the chip |
|---|---|---|---|
| 15 W | 2762 and 2530 | about 2000 MHz | 20 and 17 W |
| 30 W | 3258 and 3259 | 2700 MHz, its maximum | 36 and 37 W |

## Charge limit

The corrected driver runs on the device. Pausing was tested with a simulated battery only.

The embedded controller can pause charging (register 0x1e, 0x55 pauses, 0xaa charges). The driver `ayaneo_ec` has code for it,
but up to Linux 7.3 it treats the 2S as an AYANEO 2 and leaves it off. Commit
[9f7e4762f820](https://github.com/torvalds/linux/commit/9f7e4762f8200691e50c3fb5f74d06e834bf11e0) adds the 2S from 7.4 on. It goes back to a report
by [another owner](https://github.com/ublue-os/bazzite/issues/5506), who measured 0 W into the battery while paused.

SteamOS 3.9.10 ships the driver from Linux 7.2.15 unchanged: a build of that source on the device gave the same program code and
the same source version (`0C700E8E7EC1F5A7FB529FA`) as Valve's file. So `charge` builds that source plus the correction. SteamOS' own
version goes on the blacklist, and `ayaneo-drivers.service` loads the corrected one at the next start. If that one is missing, it loads
SteamOS' version. The running driver is not swapped, because it also controls the fan.

SteamOS Manager 26.4.1 takes the setting from another service (`BatteryChargeLimit1`), like the TDP slider. Steam's slider starts
at 50 %. The controller has no percentage, only the switch, so the service does the counting. [According to the
driver's author](https://github.com/torvalds/linux/commits/master/drivers/platform/x86/ayaneo-ec.c) the switch survives sleep and is
reset by a restart. The controller takes about 20 seconds to react.

## Controller

HHD setups mask InputPlumber, so HHD owned the controller and Steam saw an Xbox pad or HHD's own controller. With HHD's
controller mode off and InputPlumber running, Steam sees `28DE:12F0`, a Steam Deck controller, and the real pad is hidden.
HHD releases its controller only after a delay, up to 45 seconds. The power button goes back to SteamOS too
(`hhd.settings.powerbuttond=false`), because HHD answered it with hibernation, which failed twice with "Device or resource
busy" and made waking up take 13 to 20 seconds.

The built-in pad drops off USB in every sleep and returns under a new input number. InputPlumber 0.78.0 hides it by that number,
so its old rule misses and the new one comes too late: Steam has already listed an extra "Xbox 360 Controller" next to the Deck
controller, after each of six sleeps in Steam's log. `72-ayaneo-hide-pad.rules` matches the USB port instead and hides the pad,
but only while InputPlumber runs. Without InputPlumber the pad stays visible, so the device is never left without a controller.

The first version of that rule asked for `ATTRS{phys}` and the vendor number and failed after some sleeps. udev's debug log shows why:
after waking, the pad appears, vanishes and appears again within a tenth of a second. When udev processes the first appearance, its
files in `/sys` are gone, so the attributes are empty and the rule misses. The device node already belongs to the second one, and
udev opens it to the user for 170 ms. That was enough for Steam. The rule now uses only `DEVPATH`, which comes with the event itself.
`udevadm test` on the device: it hits `event5` and `js0` of the built-in pad and none of the other 16 input devices.
In the three sleeps since then, the pad stayed closed and Steam did not open it.

**Extra buttons.** The 2S sends LC, RC and the two system buttons as key combinations with F15 to F18 and D. A SuiPlay0X1 with the same firmware sends F21 to F24, according to
[Handheld Daemon's table](https://github.com/hhd-dev/hhd/blob/master/src/hhd/device/generic/const.py), and InputPlumber's profile for the 2S does not let those through. `controller` makes a copy of
the profile and its button table with these four keys and the second motion sensor added: LC is L4, RC is R4, the Sui button is the Steam button and the one with the lines opens the quick menu.
The copy is made from the installed version. If InputPlumber's profile changes, `--check` says so, and if the additions no longer fit, the original stays in charge. Pressed on 29 December: all four
arrive at the Deck controller as planned, read with `tools/button-log.py`.

Games may still talk about an Xbox 360 controller. That one comes from Steam itself: Steam Input shows most games a virtual
"Microsoft X-Box 360 pad".

## Vibration

AYANEO advertises the HD linear motor of the Nintendo Switch. Under Linux the pad appears as an Xbox 360 controller, which
only knows two strengths and no frequency. InputPlumber also turns Steam's fine haptic ticks into 50 or 150 ms rumble.

Test on the device, graded from 0 (bad) to 6 (great):

| Pattern | Channel A, "strong" | Channel B, "weak" |
|---|---|---|
| full strength | 0 | 3 |
| 40 % | 3 | 5 |
| 20 ms clicks | 6 | 6 |
| rising and falling | 5 | 6 |

So channel B should lead, A should stay low, and ticks should last 20 ms. `src/haptics.c` does that inside the InputPlumber
service. In a direct comparison with plain rumble at 19 % the finest of its first three levels won. That was strength 40 on
today's scale. In real games it was still louder than the speakers. Of 3, 7, 8 and 11, compared by hand,
7 won and is now the default. Both channels are felt in the
whole device, not left and right.

Dead ends:

- Turning the driver gain down helps, but 50 % is still too strong and at 19 % the clicks lose their edge.
- InputPlumber's profile for the 2S also lists the pad as "Nintendo Co., Ltd. Pro Controller" on the same port, so a Switch
  mode with real HD haptics may exist. No way to switch was found.
- AYANEO's controller firmware V1.6 (20 KB) looks encrypted: no readable text, random-looking data. It was not flashed.

A lead for others: on the SLIDE, [dimitriuz](https://github.com/dimitriuz/ayaneo-slide-fixes/blob/HEAD/docs/GAMEPAD-PROTOCOL.md)
found that the pad's chip takes settings such as dead zone, stick sensitivity and motor strength over a serial port. The 2S
has a port at the same address (`ttyS2`, 0x3e8). It was not tried here, because the chip cannot tell you its current settings.

## Headphone jack

Found by reading, not by ear. The firmware lists two headphone jacks: pin 0x15, which can tell whether something is plugged in, and pin 0x1a, which
cannot and which does not exist. Linux takes 0x1a for the headphones, with a volume of its own, and treats 0x15 as "line out", which shares the
volume `Speaker+LO` with the speakers. When a plug goes into 0x15, the sound server switches to its path "headphones". That path turns
`Speaker+LO` down to zero, and the headphones with it. It matches [reports from the AYANEO 2](https://github.com/ChimeraOS/chimeraos/issues/574), and
[Nobara's kernel](https://github.com/Nobara-Project/rpm-sources/blob/HEAD/baseos/kernel/mainline/6.16/ayaneo-headset-fix.patch) has a correction for
the 2S with the same sound chip (`1f66:0103`).

`src/headphones.sh` tells the driver that pin 0x1a is not connected (`user_pin_configs`) and lets it look again (`reconfig`), before the desktop
starts. Then 0x15 is the headphone jack and gets its own volume. If that does not come out, it puts the pin back.

## Card reader

On other handhelds with the same reader (RTS525A), cards hang for a second or two, and Valve switches the reader's power saving off for them. The 2S is
not on that list and does not need to be, at least not this one: the driver only uses that power saving if the firmware asks for it. In more than two hours
with an empty slot the reader never went to sleep (`runtime_suspended_time` is 0), although the driver would send it to sleep after ten seconds.
Tried without a card.

## Joystick lights

Without a driver the firmware lets the rings breathe white during sleep. `ayaneo-platform` supports the 2S and has a sleep
mode `off`. A udev rule sets it at every start. Unloading the driver by hand can crash the kernel, so removal waits for a
restart. On the SLIDE the same driver delays sleep by 15 to 30 seconds because of its charging thread. On the 2S that thread
does not run.

When a charger comes or goes, the firmware paints the rings in its own color, says [TiPSilva](https://github.com/TiPSilva/ayaneo-leds), who has a 2S with BIOS 2.15 and Linux 7.2 and
sets the color again two seconds later. The first version of `ayaneo-lights.service` did the same. The result was a device that gave no sign of charging, because the owner had the rings
switched off. So since 29 December `src/lights.py` shows the battery in the rings while it charges. It runs only while a charger is connected and writes once for every percent. The driver takes one
color for both rings. The rings have four zones each, so a gauge that fills up would be possible with a driver that can address them, like the one of TiPSilva.

## Fan

The kernel driver `ayaneo_ec` controls the fan. All runs on battery, all 16 threads busy, no game. Values after the given time
under load:

| | 15 W, firmware | 15 W, this curve | 25 W, this curve |
|---|---|---|---|
| idle before | 1790 rpm, CPU 34 °C | 1490 rpm, CPU 29 °C | 1500 rpm, CPU 35 °C |
| 28 s | 2430 rpm, CPU 49 °C, GPU 42 °C | 1500 rpm, CPU 48 °C, GPU 41 °C | 2110 rpm, CPU 67 °C, GPU 54 °C |
| 56 s | 2540 rpm, CPU 51 °C, GPU 43 °C | 1500 rpm, CPU 53 °C, GPU 46 °C | 2530 rpm, CPU 71 °C, GPU 57 °C |
| 112 s | not measured | not measured | 2520 rpm, CPU 73 °C, GPU 60 °C |
| chip power | 17 W | 17 W | 27 W |

An earlier firmware run on the charger gave the same picture: 2620 rpm and 52 °C after 56 s. The quiet run at 15 W started
5 °C cooler than the firmware run, so its real disadvantage in temperature is a little larger than the table shows.

Fixed speeds: 20 % is about 1500 rpm, 25 % about 1800, 30 % about 2100. The percentage the driver reports in automatic mode
follows a different scale (61 % at 1790 rpm), so do not compare the two.

In manual mode the driver keeps the last speed through normal sleep. It only switches back for hibernation. So `ayaneo-fan-sleep.service`
stops the fan service before every sleep, which gives the fan to the firmware, and starts it again afterwards.

The curve looks at the GPU. A game that mostly works the processor would have left the fan at 54 % with the processor at 94 °C, and full speed at 95 °C
only. So the processor counts too, less 13 degrees. That is the difference in the run at 25 W, so the fan stays as quiet as measured in ordinary
games. A run of an hour at 30 W has not been measured.

No published fan curve for the 2S turned up. Reviews measured about
[55 dB at full speed](https://overkill.wtf/posts/ayaneo-2s-review).

## Graphics clock

The GPU was stuck at 1300 MHz, idle or busy, because the driver got an empty clock table from the firmware (0 to 0 MHz). A
complete shutdown fixed it: 800 to 2700 MHz since then. The cause is unknown. If it comes back, shut down instead of
restarting.

## Sleep

With BIOS 2.16, until 28 December:

- `s2idle` is the only sleep state. The firmware does not declare low-power idle and has no AMD power management device, so
  the kernel driver `amd_pmc` has nothing to work with.
- Sleep from the desktop worked anyway, for a whole night on the charger.
- With `tdp`, `leds`, `slider`, `controller` and `vibration` in place, one sleep of 11 min 42 s from the desktop went through cleanly. After waking,
  the controller, the power limit, the vibration setting and the light setting were all still there.
- Earlier, on 23 December, three sleeps ended by themselves after one to two seconds. The cause was not found. It has not
  happened since.
- Hibernation started by HHD worked once in the morning of the same day (three hours), then failed twice.
- Away from the charger, a battery at 44 % (21.6 Wh) was empty when the device was next switched on five days later.

With BIOS 2.15, since 28 December:

- The kernel now reports "Low-power S0 idle used by default for system suspend", and `amd_pmc` is active. Boot order, graphics
  memory and all modules were unchanged after flashing.
- First sleep, started with the power button, on the charger: 117.6 s, of which the hardware reports 116.4 s in its deepest state
  (`/sys/power/suspend_stats/last_hw_sleep`). So falling asleep and waking took about a second together, not the 26 seconds seen on
  the SuiPlay0X1. The controller was back within a second. With 2.16 the graphics driver had warned at each sleep that the BIOS is
  not set up for it. That warning is gone.
- Three seconds after waking, the power button was reported again and the device slept for another 1.5 seconds. Whether that was a
  second press by hand is open.
- A sleep of 307.7 s from the desktop, on battery, spent 306.7 s in the deepest state. The battery drain has not been measured yet.

About the two versions:

- AYANEO's BIOS download 20241112 "adds system sleep". The file inside is 2.15_S20 from 20 March 2024 with the build label
  `6400_MS`. 2.16_S20 is from 22 March 2024 and has the label `6400_OnlyS4`. Both share the same ROM ID and AGESA
  version, and 287 of 322 firmware modules are identical. There is also an embedded controller update from 20240526.
- What differs between the two, read from the files: the AMD setting "S3/Modern Standby Support" defaults to `S3 Enable` in
  2.16 and to `Modern Standby Enable` in 2.15, the ACPI table of 2.16 has no `_S3_` entry, the setup data differs slightly,
  and version, dates and signature differ. So 2.16 selects a sleep state that its own ACPI table does not offer, which leaves
  hibernation. No other fix was found that 2.15 would lack.
- Owners used to flip that setting with a BIOS editor. It [worked on a Geek 1S but kept resetting](https://universal-blue.discourse.group/t/1046).
  Not recommended here.
- After waking with working sleep, a Geek 1S owner sometimes had [no controller](https://github.com/ShadowBlip/ayaneo-platform/issues/26)
  until the next sleep or restart. Watch for this after the BIOS change.
- The closely related SuiPlay0X1 needed about [26 seconds to fall asleep](https://github.com/ublue-os/bazzite/issues/4976) on
  an older kernel. Wait half a minute before you judge a sleep test.

- A sleep of 2 h 34 min on battery: 70 % five minutes before, 68 % after.
- A sleep of 15 h 55 min on battery, 29 December, 01:05 to 17:00: 51 % half a minute before, 46 % after. That is about 2.4 Wh or 0.15 W.
  The hardware reports 57,282 of 57,283 seconds in its deepest state. It did not wake up in between, and waking up took 0.55 s.

### Falling asleep slowly

Time from "Suspending console" to the point where the hardware sleeps, all on 28 and 29 December with BIOS 2.15:

| Sleep | Situation | Time |
|---|---|---|
| more than ten | desktop, menu, or a game just started | 0.2 s |
| 21:08 | Hi-Fi RUSH, over three minutes | not finished after 95 s, switched off by force |
| 21:28 | game, one minute | broken off after 95 s |
| 21:31 | game, four minutes | 31 s |
| 21:43 | game, 30 W and automatic GPU clock | broken off after 122 s, second attempt 64 s |
| 21:56 | desktop | 71 s |
| 00:36 and 00:37 | game, three and four minutes, display detection off | 0.2 s |
| 01:01 and 01:03 | game, two and four minutes, current `standby`, at least 241 false events in the minute before the first | 0.2 s |
| 01:04 and 01:05, three times | game, current `standby` | 0.2 s |

So the 21:08 case was probably the same slow sleep and not a crash. The game, the power limit and a fixed GPU clock are not the cause:
it also happened on the desktop, at 30 W and with the automatic clock. Waking up took half a second each time.

What was going on: the load average was 685 at 21:48. Over a thousand kernel jobs (`kworker/13:...H+events_highpri`) were
waiting on processor 13, the one that also receives all interrupts of the graphics chip. At 21:52 there were 122 without any game. At 00:35
there were none, and the sleeps were fast.

The source of `amdgpu` in Linux 7.2.15 fits this. `amdgpu_dm_irq_schedule_work` queues one high-priority job for every event on a display
connector, on the processor that took the interrupt. The jobs run one after the other under a lock and try to talk to a screen.
Before sleep, `amdgpu_dm_irq_suspend` waits for every one of them. 71 seconds for some hundred jobs means about a tenth of a second for each.
During the slow sleeps the driver also logged "Alt mode has timed out after 558 ms", which it does when a USB-C port reports a screen
that never answers. KDE's log shows hotplug events on `DP-2` at 21:38 and from 21:54 to 21:56. The log shows no charger and no USB device at that time.

Caught in the act on 29 December, 00:45:51, on the idle desktop: 300 waiting jobs, probably within ten seconds. Three minutes earlier
there were none. One of them waited in `handle_hpd_rx_irq`, the handler for short signals from a connected screen. The guard set the driver's switch
`amdgpu_dm_disable_hpd`. Five seconds later 222 were left, so each job takes about 64 ms. The switch is checked before the lock, so
it only helps against new events. Jobs that already wait for the lock run in full. A pile of 1000 therefore blocks sleep for over a
minute, whatever is done at that point. That is why the switch now stays on while no screen is connected.

The current version went through that on the same night. `standby-guard.sh` records every display event with the kernel's trace point
`amdgpu_iv` and writes the count for each port to the journal. In Hi-Fi RUSH it counted 241 short signals in one minute, all from port 3
of the graphics chip, and no job was waiting. At 64 ms each they would have blocked sleep for at least 15 seconds. The real number may be
higher: the kernel's record held only about 240 to 300 entries then. It is larger now and read every five seconds. The sleep 19 seconds
later took 0.2 seconds.

On 29 December between 17:26 and 18:18 it counted 27 to 7873 events in a minute, again all from port 3, and never found a waiting job. The
bursts fell into the minutes in which load tests and driver builds ran on the device, and between 17:41 and 18:17, without such work, there was none. So
load on the chip may set them off. That is one afternoon, not a controlled test.

Not known: why the signals come, and only at times. Port 3 is probably the USB-C connector `DP-2`, if the chip counts `eDP-1`, `DP-1`, `DP-2` in
this order. The hotplug events in KDE's log fit that, but the built-in screen `eDP-1` is not ruled out.

The switch has a price: `handle_hpd_irq_helper` and `handle_hpd_rx_irq` return at once and remember nothing, so a screen that appears
while the switch is on stays dark. The guard therefore asks the ports itself. `trigger_hotplug` in debugfs does not look at the switch,
finds a screen and tells the desktop. It asks when a charger or USB device appears, when a connected screen is gone (a quick replug, or a
dock that needs longer after sleep), and when a round of five seconds brings 1 to 15 events. More than that is taken for a flood. Such
events lead to a question at most once a minute, later every ten minutes. A dock for several screens announces each screen by a short
signal, so the driver listens as soon as `amdgpu_mst_topology` lists one. During a shutdown the switch stays on, because the driver waits
for its jobs there too.

## Motion sensor

**Which one it is.** The firmware of the 2S calls it BMI0160. In a 2S that is a BMI260. The tested device is a SuiPlay0X1 with the firmware of the 2S, and there
both of SteamOS' drivers for that name read chip id 0 and then only zeros. Until 29 December this page called the sensor broken. That was wrong:

- The SuiPlay0X1's own firmware 2.19 announces the sensor as `BOSC0200`. Linux' driver for the BMI323 has that name in its list. The 2S firmware 2.15 and 2.16 announce `BMI0160`.
- A BMI323 puts two empty bytes in front of every answer on this bus. Drivers that do not expect them take the empty bytes for the chip id and the values, so they
  read 0 without any error.

`src/drivers/ayaneo-bmi323.c` connects the name `BMI0160` with the driver Linux already has for the chip. It asks for the chip id first and leaves every other chip alone.
On 29 December the sensor answered for the first time: lying flat with the screen up, it reports -4010 on the z axis at 4096 per g, so 0.98 g, and next to nothing when
turning is measured. It still works after a full restart.

**One lost transfer.** 75 seconds after a wake-up on 29 December the kernel logged `i2c_designware AMDI0010:03: spurious STOP detected`, and in the same millisecond InputPlumber
`Failed running device iio://iio:device0: EINVAL`. It does not try again, so Steam got no motion until the next restart, while the sensor itself went on without an error in 5.6 million
reads. Since then the driver repeats a failed transfer up to two times.

**A second program wanted the sensor.** On 29 December at 23:16 a start ended without motion, although the sensor delivered values. `iio-sensor-proxy`, which turns the desktop of a tablet along with
the device, tries out every motion sensor when it starts and holds it for half a second. InputPlumber asked for it 0.4 s after it had begun, got `EBUSY` and gave up on it until the next restart. The start
before that had gone well, because it depends on who comes first. On SteamOS only a device in tablet mode turns its desktop, and a 2S has none, so nobody needs that service here. `controller` brings a
udev rule that takes this one sensor off its list, `81-ayaneo-motion-sensor.rules`. `udevadm test` on the device: with the rule the service is no longer started. After installing it and
a restart, motion works again.

**What else could end motion control.** Read from the sources of Linux 7.2 and InputPlumber 0.78 on 30 December, the disturbances tested against a fake chip only. The new driver runs on the device:

- A disturbance of more than about 2 ms, three failed tries. Now the driver answers as if the device were held still: the last acceleration and no rotation, because a frozen rotation would
  turn the picture for ever. It asks again after 8 ms, then ever more slowly, up to once a second. After 64 tries, about a minute, the error gets through.
- A flag in the chip's error register. [Linux' driver](https://github.com/torvalds/linux/blob/v7.2/drivers/iio/imu/bmi323/bmi323_core.c) reads it before every value and makes `EINVAL` of any flag, even if the
  transfer was fine. [Bosch's list](https://github.com/boschsensortec/BMI323_SensorAPI/blob/main/bmi3_defs.h) has four that are gone after one look: two of the feature engine and two of the I3C
  bus. They say nothing about the values, so our driver keeps them to itself. The other three get through.
- A failed write while the driver starts. Then there is no sensor until the next restart. Writes are repeated now, too.
- `./install.sh` or the repair after a SteamOS update, at a moment when the sensor did not answer. Both took a known BMI323 for an unknown chip and switched it off for good. Now the driver stays
  and asks again at the next start.
- A crash of InputPlumber. It comes back without `src/haptics.c`, so gravity arrives as 10 instead of 16384 until the next restart. `ayaneo-doctor` says so.

A late sensor is no problem: InputPlumber [listens for new ones](https://github.com/ShadowBlip/InputPlumber/blob/v0.78.0/src/input/manager.rs) and adds them to the running controller. One it has given
up on stays in its list of sensors in use, so it is not added again.

**Sleep.** Nothing gives the chip its settings back after sleep. Linux' own driver has functions for it, but only for runtime power management, which nobody switches on for this chip, so it makes no
difference that ours leaves them out. [rare-os](https://github.com/rare-market/rare-os) lets a SuiPlay0X1 with its own firmware sleep without setting the chip's rate again, so the chip probably keeps it. With
the firmware of the 2S this is not checked. A chip that has lost its settings shows -32768 on all axes. The kernel stops InputPlumber before the bus sleeps and wakes the bus first, so no
question falls into the gap.

On a 2S the order matters. InputPlumber's profile looks for a BMI260, but both drivers claim the name, and the one for
the BMI160 only logs a warning if it finds another chip. Then all values stay 0. So `sensor` first tries the driver for the BMI260 alone, then the one for the BMI323, and
switches the sensor off only if neither gets anything.

**Too small numbers.** A Steam Deck reports 16384 for 1 g and 16.4 for one degree a second. InputPlumber 0.78 writes m/s² and 12 times the degrees a second into the
same fields, so gravity arrives as 10 and turns are a quarter too slow. Versions from 0.82 convert. Until SteamOS has one, `src/haptics.c` corrects the
factor that InputPlumber asks libiio for. With a newer version nobody asks, so nothing is converted twice.
Read from the report to Steam on 29 December, device lying flat: 16064 for gravity, 588 reports and 174 new values a second.

**Directions.** The matrix in 0.78 for the 2S agrees with Handheld Daemon's table and with InputPlumber 0.86. Versions 0.82 to 0.84 had another one, which
0.85 took back. So it stays as it is. Both firmwares give the sensor the same mounting matrix. Recorded on the SuiPlay0X1 on
29 December, raw values at 4096 per g:

| Position | x | y | z |
|---|---|---|---|
| Flat, screen up | 221 | 115 | -4022 |
| Held for playing | -2900 | 50 | -2800 |
| Left side down | -2582 | -2451 | -1817 |
| Right side down | -2312 | 3704 | -748 |
| Upper edge towards the player | -3879 | 397 | 1947 |

InputPlumber turns that into x = -y, y = -x, z = -z, which is what a Steam Deck reports in these positions. This covers the acceleration. Rotation comes from the same chip with the
same axes, but nobody has aimed with it in a game yet.

**What asking costs.** InputPlumber 0.78 asks for each of the six values 400 times a second. Measured with the wrong driver on the idle desktop, on battery: about 4800 interrupts
a second from the sensor's I2C bus, all on processor 3, 9 % of one core for InputPlumber, 6.0 W for the whole device. Without
both drivers the interrupts went to 0 and InputPlumber to 2.8 %. The idle desktop then drew 5.3 W (median of 40
seconds) instead of 5.9 to 6.1 W the evening before. Not a strict comparison: the brightness was not written down the first time. The new driver fetches all
values in one transfer and keeps the answer for 4 ms, so it needs 250 transfers a second at most. The bus still
raises about 3200 interrupts a second, probably because it reports each transfer in several pieces, and InputPlumber takes 7 % of a core. That is the price of motion control.

## Memory errors

The kernel logged three corrected memory errors in games on 28 and 29 December, and the hardware counter showed 7 since the last start, all on
the second of four memory channels (`umc_1`). Error code 12 means a failed transfer between the processor and the memory chip
([AMD's register reference](https://docs.amd.com/v/u/en-US/57019-A0-PUB_3.00), "LinkEccErr"). The hardware corrected
all of them. No uncorrected error was logged. The oldest log on the device starts on 28 December at 14:28, shortly before BIOS 2.15, so whether 2.16 had them too
is unknown. Laptops with the processor generation before show the same code,
[one of them passed five hours of memory tests](https://discussion.fedoraproject.org/t/72301). Read the counter with:

```bash
cat /sys/devices/system/machinecheck/machinecheck0/umc_*/misc_umc/error_count
```

`tools/game-log.py` writes it down during play. Many more errors every day, a line with "Uncorrected", or crashes would point to a real problem.

## USB-C and display

Plugging a keyboard into USB-C made the port report a new display hundreds of times in ten seconds. About 1000 driver tasks
piled up and the network dropped for a moment. They cleared after half an hour. The cause is unknown. Try another cable if
you see this.

On 23 December the graphics driver also logged long series of read errors on the display port (`dce_aux`), 1722 lines in three
minutes at worst. They began after the first failed hibernation and survived a restart. Nothing visible went wrong. On 28 December one
boot had none and the next had 128 lines within six seconds. Whether the two problems belong together is open.

## Not needed

BIOS and SSD have no updates in the Linux firmware service. The CPU driver (`amd-pstate-epp`), compressed swap and the SSD
power mode are already set well by SteamOS.
