# Working on this project

Read `README.md` first for the purpose, layout and list of changes. This file holds the rules and pitfalls.

## Safety

- **Ask the owner before every NAND write, install or restart on the device.** `CONFIRM_NAND_WRITE=YES` is a
  guard for scripts, not permission.
- `device.sh flash` erases the user's files. To change only U-Boot use `flash-uboot`. To change only the kernel,
  use the procedure below.
- **Never run `nand scrub`.** It destroys the factory bad-block marks.
- Stop if the NAND geometry is not `4194304 16384 1664 56 1024` (`device.sh` checks this).
- `../vmdump` and `../chip-code` are the read-only vendor dump. Do not modify them.
- Do not commit `probe/` (device backups and logs) or `assets/installer_key`.
- Test a new U-Boot from RAM over FEL before writing it to NAND.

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

- **NAND description:** partitions and ECC settings appear in Linux patch 0001 and U-Boot patch 0004. A
  mismatch makes each unable to read the other's data. Linux defaults to BCH-40 for this chip, so the explicit
  56/1024 is required.
- **Kernel and modules:** the release is always `7.4.0-pocketchip`, so a new kernel uses the same module folder.
  Replace both together.
- **Boot script:** `rootfs/boot.cmd` becomes the `flash-kernel` template *and* `/boot/boot.scr`. Change the
  source, not the generated file.

## Installing a kernel on a running device

There is no script for this yet. What worked:

1. Build, then copy the kernel, config, DTB and modules from `out/overlay.tar.gz` to a temporary folder on the
   device's NAND. Compare checksums after dropping the page cache.
2. Keep the old `vmlinuz`, config and module folder under a `.prev` name.
3. Move the new ones into place, run `sync`, then restart with the serial console recorded.

Going back means restoring the kernel **and** the modules. After an interruption, use FEL and the installer Linux.

## Device access

- **Serial:** 115200 8N1 on ttyS0. Record it for every restart; most failures are only visible there. Large
  pastes overrun it, so use SSH for those.
- **USB IDs:** FEL is `1f3a:efe8`. The installer Linux uses the same ID, but its product name is
  `CHIP-installer`. U-Boot's own gadget is `1f3a:1010`.
- **FEL allows one U-Boot upload per entry.** A second one re-runs the SPL and resets the board.
- **The installer Linux has no `reboot`.** From its serial shell: `echo 3 > /proc/sys/kernel/panic; exit`.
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

## Open work

- `/run/pocketchip-batt` is empty until the battery script first runs, so an early low-battery check logs an
  error. It cannot cause a power-off (tested with missing and empty values).
- Hynix read-retry in U-Boot.
- Booting the v2026.10 SPL (`SPL=mainline`). An older report says SPL NAND reads without DMA fail on this SoC,
  and v2026.10 has no DMA path there.
- A script for updating the kernel on a running device.
- Touch calibration, if needed: `sun4i-ts` cannot invert axes; use a udev rule with `LIBINPUT_CALIBRATION_MATRIX`.
- v72 keyboards: three keys differ (`dip-pocket-v72.dts` in the vendor dump).
