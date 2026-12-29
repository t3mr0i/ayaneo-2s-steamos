# Findings

Everything learned on one AYANEO 2S between 23 and 28 December 2026: what was wrong, what fixed it, and what did not.

Device: AYANEO 2S, Ryzen 7 7840U, Radeon 780M, BIOS 2.16_S20 until 28 December and 2.15_S20 since, SteamOS 3.9.10, kernel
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
profile "power" back to itself, which loads that profile's default. Setting the value a second time holds. The bridge in this
project does that for you.

**Range.** 25 values between 4 and 30 W, up and down, set with `steamosctl` as Steam does: each one arrived in HHD and was
reported back correctly. Four of them hit the bug above, showed 8 W for under two seconds and were then corrected.

**Graphics under load.** One short run each of vkmark's blur scene at 1920 x 1200, on the charger:

| Setting | GPU clock | Frames per second |
|---|---|---|
| 7 W | 800 MHz | 1082 |
| 15 W | 2064 MHz | 2653 |
| 15 W, clock fixed at 1600 MHz in Steam | 1600 MHz | 1668 |

So 7 W leaves the GPU at its lowest clock. A fixed clock costs speed at 15 W.

**Fixed GPU clock.** Steam sets it without HHD. When a change of the watts also switched HHD's power profile, HHD put the clock back
to automatic. From its code it does the same after sleep. The bridge now listens for Steam's setting and gives it to HHD too, so HHD
restores the right clock. Checked with 1200 MHz at 15, 11 and 25 W.

**PowerTools.** The Decky plugin 2.0.3 has a profile for this chip, but its search pattern expects two spaces in the name where the
2S reports one. It falls back to "Unknown" without a watt setting. That is just as well: the profile allows 53 W, and it would
write to the chip next to HHD.

## TDP slider in Steam

SteamOS Manager had no `TdpLimit1` interface for the 2S. Version 26.4.1 can take one from another service through a file in
`/etc/steamos-manager/remotes.d`. A small user service provides it and passes the value to HHD. If you switch the TDP limit
off in Steam, Steam sends the maximum, 30 W. HHD saves each change to its settings file, so the service watches that file and
reports changes made in HHD's own menu to SteamOS Manager as well.

**15 or 30 W.** Two short runs of vkmark (blur, 1920x1200) each, GPU clock automatic, on the charger:

| Limit | Frames per second | GPU clock | Drawn by the chip |
|---|---|---|---|
| 15 W | 2762 and 2530 | about 2000 MHz | 20 and 17 W |
| 30 W | 3258 and 3259 | 2700 MHz, its maximum | 36 and 37 W |

**Processor time.** HHD rewrites its settings file about every two seconds, usually with the same content. The service used to ask
HHD each time, which took 4.5 % of one CPU thread. It now reads the watts from the file and asks only when they changed: 3 ms in
20 s.

## Charge limit

Not installed on a real 2S yet. Built on the device, tested with a simulated battery.

The embedded controller can pause charging (register 0x1e, 0x55 pauses, 0xaa charges). The driver `ayaneo_ec` has code for it,
but up to Linux 7.3 it treats the 2S as an AYANEO 2 and leaves it off. Commit
[9f7e4762f820](https://github.com/torvalds/linux/commit/9f7e4762f8200691e50c3fb5f74d06e834bf11e0) adds the 2S from 7.4 on. It goes back to a report
by [another owner](https://github.com/ublue-os/bazzite/issues/5506), who measured 0 W into the battery while paused.

SteamOS 3.9.10 ships the driver from Linux 7.2.15 unchanged: a build of that source on the device gave the same program code and
the same source version (`0C700E8E7EC1F5A7FB529FA`) as Valve's file. So `charge` builds that source plus the correction. The new
file goes to `updates/`, which the kernel searches first, and becomes active at the next restart. The running driver is not
swapped, because it also controls the fan.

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

## Joystick lights

Without a driver the firmware lets the rings breathe white during sleep. `ayaneo-platform` supports the 2S and has a sleep
mode `off`. A udev rule sets it at every start. Unloading the driver by hand can crash the kernel, so removal waits for a
restart. On the SLIDE the same driver delays sleep by 15 to 30 seconds because of its charging thread. On the 2S that thread
does not run.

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

In manual mode the driver keeps the last speed through normal sleep. It only switches back for hibernation. HHD writes a speed
only when it changes, so after waking the old speed has to be written again. `src/fan-sleep.sh` does both.

HHD puts the fan back to automatic when it stops. If HHD is killed hard, the fan keeps its last speed until HHD runs again.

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

The firmware calls it BMI0160. The driver `bmi160_i2c` reads chip id 0 and then only zeros. The driver for the BMI260,
which some firmwares announce under that name, also reads 0, even when it goes first. The sensor or its connection may be
broken on this device. `experiments/motion-sensor.sh` repeats the attempt and undoes itself.

InputPlumber reads the sensor all the time, although it only gets zeros. Measured on the idle desktop, on battery: about 4800 interrupts
a second from the sensor's I2C bus, all on processor 3, 9 % of one core for InputPlumber, 6.0 W for the whole device. `sensor` checks that all six values stay at
0 and then blacklists both drivers. On the device this brought the interrupts to 0
and InputPlumber to 2.8 %. The idle desktop then drew 5.3 W (median of 40
seconds) instead of 5.9 to 6.1 W the evening before. Not a strict comparison: the brightness was not written down the first time.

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
