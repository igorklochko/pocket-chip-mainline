# PocketCHIP on current upstream

| Part | Version |
|---|---|
| U-Boot | v2026.10 + 7 patches (`uboot/patches`) |
| Linux | 7.4 + 3 patches: device tree, faster NAND timing (`linux/patches`) |
| Userland | Debian 13 armhf, prebuilt by x-chip (`versions.env`) |
| First-stage loader | NTC's 2016 SPL by default, v2026.10 SPL optional |

Target: PocketCHIP with the Hynix H27UCG8T2ETR 8 GB MLC NAND. Running on hardware from NAND since 2026-12-27.

## Build

    make setup     # pinned sources, toolchain, binaries -> .cache/
    make           # -> out/

## Device

Connect the serial adapter (115200 8N1). Jumper FEL to GND, then plug in micro-USB.
For access without root, install this udev rule and replug:

    SUBSYSTEM=="usb", ATTRS{idVendor}=="1f3a", ATTRS{idProduct}=="efe8", MODE="0660", TAG+="uaccess"

    scripts/device.sh uboot    # U-Boot from RAM, writes nothing
    scripts/device.sh probe    # Linux from RAM, checks NAND, saves the boot blocks to probe/, writes nothing
    CONFIRM_NAND_WRITE=YES scripts/device.sh flash    # ERASES THE NAND, installs everything
    CONFIRM_NAND_WRITE=YES scripts/device.sh flash-uboot    # replaces both U-Boot copies, keeps the rootfs

`probe` does not save your files: copy those off the old system first.
Back to stock: `CHIP-tools` with `stable-pocketchip-b126.zip`. FEL is in ROM, so a bad flash is recoverable.

`probe` and `flash` log in to the installer with `assets/installer_key`, which is not in git: it is the
public throwaway key from `assets/` in https://github.com/nextthingco/x-chip-tools (`chmod 600` it).

## Launcher

`launcher/` holds a patched `pocket-home` that no longer freezes while `nmcli` runs, and a battery script that
keeps its values in RAM. `pocket-home` is a prebuilt armhf binary: upstream at `SOURCE_COMMIT` plus the patch.
Copy the folder to the device and run `install.sh` as root (`install.sh undo` reverts), then restart the launcher.

## Known issues

- Bluetooth is missing after a warm restart. A full power-off brings it back.
- A long press on the power button cuts power without a clean shutdown. Use `sudo poweroff`.

## NAND layout

4 MiB erase blocks. SPL, SPL backup, U-Boot, U-Boot backup, then `rootfs` (UBI, `slc-mode`, about 4 GB).
U-Boot and Linux both use BCH-56/1024 and the same table; change `sun5i-r8-chip-u-boot.dtsi` and
`sun5i-r8-chip-nand.dtsi` together. The kernel lives in `/boot` on the UBIFS. If it cannot be
loaded, U-Boot starts x-chip's 6.12 kernel. To pick that by hand: `setenv oldkernel 1; boot`.

## Check on the device

- **Touch axes.** `sun4i-ts` has no axis inversion and the rootfs sets no calibration. If touch is
  mirrored, add a udev rule setting `LIBINPUT_CALIBRATION_MATRIX`.
- **Keymap.** This is the v73 board. On v72, three keys differ (see `dip-pocket-v72.dts` in the dump).
- **Wi-Fi.** 7.4 replaced `r8723bs` with `rtw88_8723bs`. x-chip needed `bus-width = <1>` on `mmc0` with
  the old driver; this tree keeps 4 bits.
- **U-Boot has no Hynix read-retry**, Linux does. Matters if U-Boot reports ECC errors that Linux corrects.
- **`SPL=mainline`** needs patch 3 and has never booted. An older report says SPL NAND reads without DMA
  fail on this SoC, and v2026.10 has no DMA path.
