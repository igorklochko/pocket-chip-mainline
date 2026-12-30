# Working on this project

Read `README.md` first for the purpose, layout and list of changes. This file holds the rules and pitfalls.

## Safety

- **Ask the owner before every NAND write, install or restart on the device.** `CONFIRM_NAND_WRITE=YES` is a
  guard for scripts, not permission.
- `device.sh flash` erases the user's files. To change only U-Boot use `flash-uboot`. To change only the kernel,
  use `update-kernel.sh`.
- **Never run `nand scrub`.** It destroys the factory bad-block marks.
- Stop if `device.sh` does not know the NAND geometry (`nand_type`). `UNTESTED_NAND=YES` allows writing to the Toshiba
  chip: only its owner may decide that.
- `../vmdump` and `../chip-code` are the read-only vendor dump. Do not modify them.
- Do not commit `probe/` (device backups and logs), `wifi/` (Wi-Fi passwords) or `assets/installer_key`. Do not print
  the contents of `wifi/`.
- Test a new U-Boot from RAM over FEL before writing it to NAND.
- **Do not leave the device waiting** in fastboot, at the U-Boot prompt or in the installer Linux: only fastboot without a
  PC has a time limit. Anything else runs until the battery is empty.

## Commands

    make setup                    # once
    make                          # everything
    scripts/build-uboot.sh        # one part; then scripts/build-images.sh
    JOBS=10 scripts/build-linux.sh
    make launcher                 # not part of "make"; needs "make setup" first

There is no test suite. Checks that exist:

- The build fails if Kconfig drops an enabled option from a fragment, if `u-boot-dtb.bin` exceeds 768 KiB (the
  SPL's load limit), or if `zImage` reaches 16 MiB.
- `build-images.sh` must run after either build. It creates `out/u-boot.eb` and `out/overlay.tar.gz`, which are
  what gets installed; without it you flash an old version.

## Changing patches

- Sources are in `.cache/src/{linux,u-boot}`, branch `pocketchip`. Commit there, then
  `git format-patch -1 --start-number N -o` into the matching `patches/` folder.
- `setup.sh` applies patches only when it clones. If the source folder exists, new patch files are **not**
  applied: run `git am` yourself.
- The number of commits above the upstream tag must equal the number of patch files.
- Keep patches small and upstream-style, with the reason in the message.

## Things that must stay in step

- **NAND description:** U-Boot and Linux must use the same partitions and ECC, or neither reads the other's data.
  U-Boot takes the ECC from its chip table (`nand_ids.c`), Linux from `nand-ecc-maximize`: both give BCH-56 for Hynix and
  BCH-40 for Toshiba. Without that property Linux uses BCH-40 for Hynix too. The partitions are in U-Boot patch 0004, and
  U-Boot copies them into the kernel's device tree. They are also in Linux patch 0001, for older U-Boots.
- **Kernel and modules:** the release is always `7.4.0-pocketchip`, so a new kernel uses the same module folder.
  Replace both together.
- **Boot script:** `rootfs/boot.cmd` becomes the `flash-kernel` template *and* `/boot/boot.scr`. Change the
  source, not the generated file.
- **Headless:** `rootfs/boot.cmd` chooses the device tree and, without a PocketCHIP, passes `pocketchip.headless`.
  The files in `rootfs/headless/` act on that word. A new desktop-only unit needs `not-headless.conf` too, unless its
  name matches `pocketchip-*.timer`. Files added there also belong in `items` of `scripts/kernel-remote.sh`.
- **`Wants=` ignores conditions:** systemd starts what a unit wants even if the unit's own condition fails. So the
  headless units must not want anything that a PocketCHIP lacks, such as `serial-getty@ttyGS0`: it waits 90 s.
- **`w1 read` in U-Boot missed the ID chip:** `udelay()` runs cyclic functions, and the video console's (every 10 ms)
  stretched the 6 us pulse of a 1 into a 0. The chip then stays silent and the read gives only 0xff. Measured
  2026-12-29 on the device, from RAM: 189 of 300 reads correct before patch 0015, 300 of 300 with it. Use `__udelay()`
  for bit timing. 0013 repeats a missed search, 0014 drops IDs with a wrong CRC. `pin_model` in
  `scripts/kernel-remote.sh` covers older U-Boots; it reads the patch count from the U-Boot version, so check it when
  `UBOOT_TAG` changes. In Linux about 5% of the ID reads fail with an I/O error; nothing there depends on them.

## Installing a kernel on a running device

    scripts/update-kernel.sh chip@ADDRESS        # after a build and build-images.sh; does not restart
    scripts/update-kernel.sh chip@ADDRESS undo

- It installs the kernel, config, DTB, modules and boot script from `out/overlay.tar.gz`, after checking the copies
  on the device. It installs the headless files, but not the firmware or the other systemd settings from the overlay.
- The previous files stay next to the new ones as `.prev`. `/boot/kernel-update.state` records the update. The
  backup is replaced only once the updated kernel has been started.
- Restart with the serial console recorded. If the kernel does not start, use `setenv oldkernel 1; boot` at the
  U-Boot prompt to reach x-chip's kernel, then `undo`. Otherwise use FEL and the installer Linux.
- Tested on the device on 2026-12-27 with a rebuild of the same version: install, restart, undo, restart. A move to
  another kernel release was only tested on a simulated system.
- `scripts/kernel-remote.sh` is the device half. `ROOT=<dir>` runs it on a copy, for tests.

## Device access

- **Serial:** 115200 8N1 on ttyS0. Record it for every restart; most failures are only visible there. Large
  pastes overrun it, so use SSH for those.
- **USB IDs:** FEL is `1f3a:efe8`. The installer Linux uses the same ID, but its product name is
  `CHIP-installer`. U-Boot's own gadget is `1f3a:1010`.
- **`device.sh` loads over fastboot:** a FEL script starts `fastboot usb 0`, `scripts/fb.py` sends the files, `continue`
  runs the script at 45e00000. U-Boot takes commands of 64 characters at most, so longer ones go into a script. Uploads
  must stay outside the fastboot buffer (42000000-44000000). Measured 2026-12-28: `probe` 36 s; boot blocks written and
  the installer started 35 s.
- **Installer Linux back to FEL without touching the device** (jumper in place): `device.sh restart`, 4 s. The installer
  has no `reboot`, `poweroff` or sysrq, so perl makes the system call. Starting the watchdog through `/dev/watchdog`
  was not reliable: on 2026-12-28 it did not fire once, because Linux enables it only once.
  `release/flash.sh` restarts it by itself. From its serial shell, if SSH fails: `echo 3 > /proc/sys/kernel/panic; exit`.
- **FEL allows one U-Boot upload per entry.** A second one re-runs the SPL and resets the board.
- The probe DTB makes every partition read-only, so `probe` is safe for examining a broken filesystem.
- After a restart, wait about 50 s for Wi-Fi and 80 s for the launcher before deciding something is missing.
- `bluetoothctl` hangs when there is no controller. Look at `/sys/class/bluetooth` first.

## Pitfalls already met

| Symptom | Cause |
|---|---|
| U-Boot: `too large reserved_pebs 1960, good PEBs 1018` | partition size truncated to 32 bits (patch 0006) |
| U-Boot: `corrupt empty space at LEB ...`, Linux mounts fine | ECC status read too late (patch 0007) |
| U-Boot reports ECC errors that Linux corrects | U-Boot has no Hynix read-retry, Linux does |
| `unable to create IPC semaphore`, slow drawing | `CONFIG_SYSVIPC` missing |
| NAND reads near 1.4 MB/s | timing mode 0, or `bulk_read` missing |
| Everything hangs, but the network still answers; `sleep 1` never ends | timer stopped at count 1, then set to an interval of 1, never fires again (Linux patch 0006) |
| No `hci0` after a warm restart, fine after a power-off | Bluetooth reset line missing from the device tree (Linux patch 0004) |
| `/usr/lib/pocketchip-batt/*` are files, not symlinks | the old battery timer replaced them; stop it before linking, as `install.sh` does |

A few flipped bits in erased pages are normal on this flash. Check `ecc_failures` in `/sys/class/mtd/mtd*/`: it
should stay 0. `corrected_bits` rises all the time.

## Launcher

- `launcher/pocket-home` is a prebuilt armhf binary: the commit in `SOURCE_COMMIT` of
  https://github.com/nextthingco/PocketCHIP-pocket-home plus the patch. `make launcher` rebuilds it as
  `out/pocket-home` and says whether it is identical. With clang 23.1.7 it is, byte for byte; another compiler
  version may differ without being wrong.
- After changing the patch, run `make launcher`, test the result on the device, then copy it over
  `launcher/pocket-home`. The script never does that itself.
- The sysroot is the pinned Debian image's libraries plus the packages in `launcher/sysroot.lock` (checksum and
  path). Superseded versions come from snapshot.debian.org. If you add a package that is newer than the date in
  `scripts/build-launcher.sh`, move that date forward.
- The build fails if the binary needs other libraries than the packaged launcher does.
- Never run a blocking command on the JUCE message thread.
- The low-battery scripts power the device off below 3300 mV using the battery script's output. It must never
  report a false low value.
- `launcher/pocket-battery` replaces `pocket-exit-15`, `pocket-exit-5` and `pocket-off`, which the packaged checks call.
  It draws through awesome, so the messages need that window manager; the power-off does not. To test without a power-off
  set `BATT_SYSFS` to a folder with `status` and `voltage_now`, and `POWEROFF=echo`.
- `/run/pocketchip-batt` is empty at startup, so the low-battery checks pull in the battery script first
  (`batt-first.conf` drop-ins from `install.sh`).

## Startup time

Measured from the start of the kernel. The launcher starts at 77 s (75.8-77.6 s over four starts).

**Scattered flash reads are a main cost.** Programs are paged in 4 KiB at a time, and UBIFS does no read-ahead for
that: about 14,000 major faults by the end of startup, at 1.5-2.3 ms each, partly in parallel. Reading in order
runs at 8 MB/s, three to five times faster. Xorg alone takes 4,100 faults and only 4-5 s of CPU. It spends 9 s in
glamor setup, where it loads `libLLVM` (116 MB) and `libgallium` (25 MB).
`/proc/pressure/io` does not count UBIFS waits, so it shows almost nothing. Look at `pgmajfault` instead.

Tested and rejected:

- 3D off (`AccelMethod "none"`): saves 2-3 s, as the software renderer takes 8 s to load, and 3D drops from about
  65 to 17 frames per second. Basic 2D drawing did get faster (scrolling 3.5x, core text 12x).
- Xorg without root rights (`needs_root_rights=no`), to let Mesa use its shader cache: works, but saves nothing.

Do not log in over SSH while measuring: that alone costs over 2 s of CPU time.

`preload/` reads the desktop's program pages in order ahead of Xorg. With it the launcher starts at 69.9-71.8 s (four
starts) and glamor setup takes 1 s. The price: it slows the system services, so Wi-Fi connects at 66 s instead of
55 s. One of the four starts took 105 s for Wi-Fi, with rejected attempts and a later drop; cause unknown. Two
variants were worse (one start each): all files in order of need, 72.0 s; desktop files at idle priority, 81.9 s.
`preload.list` names page ranges, so record it again after larger package updates: `preload record`, as root, soon
after a normal start with the service disabled, with the wanted paths on stdin.

`fast-start.sh` installs a full copy of `systemd-user-sessions.service`, because a drop-in cannot remove `After=`.
The copy hides later changes to the packaged unit.

## 3D speed

Measured at 480x272 with the hardware driver (lima, 297 MHz). Filling the screen with one textured layer runs at
about 210 fps, four blended layers at 160-180 fps, and an empty 64x64 window at 400-435 fps. `glxgears` stays near
65 fps at any requested size and with vsync off: of 15 ms per frame only 5.5 ms is CPU time. So it does not
measure fill rate, and the rest is probably vertex work on the GPU.

- 16-bit colour (`DefaultDepth 16`): **rejected.** The panel is wired as RGB565, but with this X server 3D windows
  in the screen's own format fail (`dri3_alloc_render_buffer`), and DRI2 drops to 10-18 fps in software.
- The CPU already runs at 1008 MHz during 3D, so another cpufreq governor would not help.
- To restart only the desktop with autologin, stop `greetd`, delete `/run/greetd.run`, then start it. Each restart
  leaves an old `pocketchip-load` loop running; stop the older ones.
- **QuakeSpasm 0.96.3 needs `-noglsl`.** Its GLSL path draws walls almost black on lima; without it the picture
  matches software rendering. `timedemo demo1` at 480x272: 21 fps without sound, 19 fps with
  `-sndspeed 11025 -mixspeed 22050`. Half resolution, fewer effects and `-nomtex` do not help. Startup commands
  given with `+` are ignored; put them in `id1/autoexec.cfg`.

## Open work

- Linux patch 0006 is prepared for upstream with the same code; drop it once a kernel we use contains it. A one-line
  alternative (`TIMER_SYNC_TICKS + 2` as the minimum in `timer-sun4i.c`) was sent first, but it does not cover
  periodic mode, where no handler starts the timer again. Measured 2026-12-30 on timer 2, dead after stops at count 1: oneshot
  20825 of 20825, periodic 16 of 27668; with 0006 none in either. The freeze needs kernel commit d6e152d905bd (7.1 or later).
- x-chip's fallback kernel (6.12.107) starts with U-Boot's partitions and passes the health check. One of three runs on
  2026-12-28 crashed after 94 s in `sun4i_timer_sched_read`: register r3 lacked the upper half that the instruction
  before had just loaded. Not reproduced in 1800 clock changes and a 7 minute run; cause unknown. A serial BREAK
  followed by `b` restarts the board from such a crash.
- Toshiba 4 GB chip: needs an owner. First `flash.sh check`, then a boot from RAM, and only then writing.
- Hynix read-retry in U-Boot.
- Booting the v2026.10 SPL (`SPL=mainline`). An older report says SPL NAND reads without DMA fail on this SoC,
  and v2026.10 has no DMA path there.
- Touch calibration, if needed: `sun4i-ts` cannot invert axes; use a udev rule with `LIBINPUT_CALIBRATION_MATRIX`.
- v72 keyboards: three keys differ (`dip-pocket-v72.dts` in the vendor dump).

## Package for other owners
- Test `flash.sh` from the unpacked archive on a device before publishing: it erases everything, so ask first.
- `scripts/build-release.sh` packs `git archive HEAD` plus built files. Commit first, or changes are left out. It also builds a
  "-complete" package with x-chip's Debian image and installer; `scripts/package-sources.py` adds their source list.
- Build it from sources, never from a used device: that holds Wi-Fi passwords and SSH host keys. The script refuses a
  kernel that names the build PC (`KBUILD_BUILD_USER=build KBUILD_BUILD_HOST=localhost`).
- `EXTRAS=1 device.sh flash` applies launcher fix, fast-start and preload offline, in a chroot
  (`scripts/extras-remote.sh`).
- `/etc/machine-id` in the Debian image holds `uninitialized`, so the first start applies systemd presets and enables
  disabled units again. `fast-start.sh` therefore also writes a preset.
- Test without the device: `qemu-system-arm -M orangepi-pc` with our `zImage`, the mainline Orange Pi PC DTB and an ext4
  image of the rootfs. This covers the root filesystem, not NAND, U-Boot, display or Wi-Fi.

## Terminal programs opened from the launcher
- `lxterminal` starts with 80x24 and shrinks to 77x18 about 0.2 s later. `nmtui` keeps the layout for 24 rows, so its
  network list ran off the top. `launcher/nmtui` (in `/usr/local/bin`) waits for the final size first.

## Fastboot
- `fastboot flash NAME` runs the U-Boot script `fastboot_flash_NAME` (patch 0008). Do not enable `FASTBOOT_FLASH_NAND`:
  it ignores SLC mode and would damage the root filesystem. To test the checks without writing, first run
  `fastboot oem run:"setenv fastboot_write_uboot 'echo WOULD WRITE \$ofs'"`.
- The restart mark is 0xfb in AXP209 register 0x0f. It survives a restart, not a power-off. U-Boot clears it on use.
- `fastboot boot` ends with `usb_read failed: No such device` although it worked: U-Boot leaves USB first.
- Measured 2026-12-27, U-Boot from RAM: fastboot 17.9 MB/s, FEL 0.227 MB/s. U-Boot over FEL takes 4 s, then 7 s until
  fastboot answers.
- Fastboot ends after `FASTBOOT_USB_HOST_TIMEOUT` seconds without USB frames from a PC (patch 0010). Before that a
  PocketCHIP left in fastboot emptied its battery overnight. For a quick test: `setenv fastboot_timeout 20; fastboot usb 0`.
- With an empty battery (3.04 V, 1 %) the console stops right after `512 MiB` in U-Boot. Charge it before looking for bugs.
- **Root filesystem over fastboot: measured and not done.** A UBIFS image of Debian and our kernel holds 690 MB (LZO; zlib
  and zstd save 8 %). U-Boot writes 3.2 MB/s to the pages that SLC mode uses (2.5 MB/s to all pages, reads 5.3 MB/s), so
  uploading and writing take about 255 s. The installer Linux needs 277 s for the same part, including the extras. We
  would also have to host the image, and U-Boot has never written this UBI. Faster NAND writes in U-Boot come first.
- `reset` in U-Boot did nothing before patch 0009: the sun5i watchdog must be enabled repeatedly.
