# Build and flash guide

From an empty folder to a PocketCHIP that starts Linux 7.4 and Debian 13 from its internal flash.
`README.md` explains what was changed and why; this file is only the steps.

There is no single image file. `make` produces the boot blocks and an overlay (kernel, modules, settings).
`device.sh flash` starts a small Linux on the PocketCHIP over USB, which formats the flash and unpacks a pinned
Debian 13 image plus the overlay.

> **Flashing erases everything on the PocketCHIP.** Copy your files off the old system first. Step 4 saves only
> the boot blocks, not your files.

## 1. What you need

**Hardware**

- PocketCHIP with the **Hynix H27UCG8T2ETR-BC 8 GB** NAND. Other chips, such as Toshiba, are not supported. Step 4
  checks this without writing anything.
- A micro-USB cable that carries data, and a jumper wire for FEL mode.
- A **3.3 V** USB serial adapter. Flashing works without one, but most failures are only visible there.
- Charge the battery first.

**PC:** x86-64 Linux with about 6 GB of free disk space and an internet connection.

| Distribution | Packages |
|---|---|
| Arch, CachyOS (used for this project) | `sudo pacman -S --needed base-devel git curl bc dtc python kmod unzip zlib libusb gnutls picocom` |
| Debian, Ubuntu (**untested**, names may differ) | `sudo apt install build-essential git curl bc bison flex device-tree-compiler python3 python3-venv kmod unzip xz-utils pkg-config zlib1g-dev libusb-1.0-0-dev libfdt-dev libgnutls28-dev libssl-dev picocom` |

The ARM compiler, `swig` and the flashing tools are downloaded or built by `make setup`, inside the project.

**USB access without root** (once):

    echo 'SUBSYSTEM=="usb", ATTRS{idVendor}=="1f3a", MODE="0660", TAG+="uaccess"' | sudo tee /etc/udev/rules.d/70-sunxi-fel.rules
    sudo udevadm control --reload && sudo udevadm trigger

## 2. Get the sources

    mkdir pocketchip && cd pocketchip
    git clone https://github.com/igorklochko/pocket-chip-mainline.git mainline

The vendor file goes next to it, in `chip-code`:

    pocketchip/
      chip-code/stable-pocketchip-b126.zip
      mainline/            <- this repository

**Vendor file (1 GB).** It supplies the 2016 first-stage loader:

    mkdir -p chip-code
    curl -fL -o chip-code/stable-pocketchip-b126.zip https://archive.org/download/C.h.i.p.FlashCollection/stable-pocketchip-b126.zip
    echo 'ac3c13a836eeaab77e48ae666baf4cd2a8a76e139660ddad6bae2326ebb25f08  chip-code/stable-pocketchip-b126.zip' | sha256sum -c

If it is somewhere else, set `NTC_ZIP=/path/to/stable-pocketchip-b126.zip` for the `make` commands.

**Installer key.** The installer Linux accepts x-chip's public throwaway key. It protects nothing and is not in git:

    cd mainline
    mkdir -p assets
    curl -fL -o assets/installer_key https://raw.githubusercontent.com/nextthingco/x-chip-tools/HEAD/assets/installer_key
    echo 'd3387ebe36c4af00a6737350bc41a73c84f6c597b4207baabe04cde04f018a4d  assets/installer_key' | sha256sum -c
    chmod 600 assets/installer_key

## 3. Build

    make setup          # downloads pinned sources and tools into .cache/, applies the patches
    JOBS=$(nproc) make  # U-Boot, Linux and the flashable files -> out/

Success looks like this:

    setup ok
    U-Boot ok (739992 bytes)
    Linux ok: 7.4.0-pocketchip, zImage ... bytes

A clean test on 2026-12-27 took 47 seconds for `make setup` on a fast connection and 3.5 minutes for `make` with
`JOBS=10`. The project folder then uses 4.5 GB.

These files get flashed:

| File in `out/` | Content |
|---|---|
| `spl-ntc-680.nand`, `spl-ntc-500.nand` | first-stage loader for the Hynix and the Toshiba chip, from the vendor file |
| `u-boot.eb` | U-Boot, padded to one erase block |
| `overlay.tar.gz` | kernel, modules, device tree, boot script, Wi-Fi firmware, two systemd settings |
| `zImage`, `*.dtb`, `u-boot-sunxi-with-spl.bin` | run from RAM during `probe` and `flash` |

Debian itself is `.cache/dl/pocketchip-rootfs.tar.gz`, built by x-chip and pinned by checksum in `versions.env`.

**Can it be reproduced exactly?** The inputs are pinned, the outputs are not bit-identical.
In that clean test the patched sources, configuration, device trees, vendor loader and all kernel modules were
identical to the ones on the author's device. The uncompressed kernel differed in 39 bytes and `boot.scr` in 6, from
build times. U-Boot also differs, because its version text contains a commit hash that changes with every `make setup`.

The kernel also contains the name of the user and PC that built it. Before sharing your files, build with
`KBUILD_BUILD_USER=build KBUILD_BUILD_HOST=localhost make`.

## 4. Check the device (writes nothing)

**Serial console.** Connect GND to GND, adapter RX to `UART1-TX` and adapter TX to `UART1-RX`. Leave the adapter's
power pin unconnected. Then, in a second terminal:

    sudo picocom -b 115200 --logfile pocketchip.log /dev/ttyUSB0      # leave with Ctrl-A Ctrl-X

**Enter FEL mode**, the USB loader in the chip's ROM:

1. Turn the PocketCHIP fully off and unplug USB. The battery keeps it on otherwise. If it hangs, hold the power
   button for about 10 seconds.
2. Connect **FEL to GND** with the jumper. On header **U14** of the CHIP, FEL is **pin 7** and GND is **pin 1** or
   **39**. Check the labels before powering on: neighbouring pins carry voltage.
3. Plug in micro-USB. If nothing happens, press the power button briefly. The screen stays black.
4. `lsusb | grep 1f3a:efe8` must show the device.

**Probe the flash:**

    scripts/device.sh probe

It runs Linux from RAM, checks the NAND and saves the old boot blocks to `probe/`. The important lines:

    geometry: 4194304 16384 1664 56 1024
    NAND: Hynix 8 GB MLC
    probe complete, nothing was written. Record: ...

A few `Bad eraseblock` lines are normal. **If it names another chip, stop:** the script refuses to write to unknown
chips, and to the Toshiba 4 GB chip too, because nobody has tested that yet. Copy `probe/` somewhere safe.

## 5. Flash (erases everything)

Each FEL session accepts one upload, so **enter FEL mode again**: keep the jumper in and run
`scripts/device.sh restart`, or turn the device off and on. Then:

    CONFIRM_NAND_WRITE=YES scripts/device.sh flash

To keep the Wi-Fi networks of the running system, run `scripts/wifi.sh backup chip@ADDRESS` before you turn it off for
FEL mode. `flash` then puts them on the new system. The files in `wifi/` hold the passwords.

Do not disconnect anything until it says `done`. Copying Debian takes about 5 minutes. Expected output, shortened:

    waiting for USB network.... ok
    == formatting rootfs
    == copying Debian 13
    == copying kernel
    == verifying
    /sys/class/mtd/mtd0/ecc_failures:0        (all five must be 0)
    done: remove the FEL jumper and power cycle

If it fails, nothing is lost beyond what was already erased: enter FEL mode and run it again.

## 6. First start

1. Turn the device off, **remove the jumper** and turn it on. The desktop takes about 1.5 minutes.
2. Log in on the serial console or in a terminal: user `chip`, password `chip`.
3. **Change the password** before joining a network, because SSH is on: `passwd`
4. Connect to Wi-Fi, unless you kept the networks in step 5: `sudo nmcli --ask device wifi connect "NETWORK NAME"`
5. Check the result:

        uname -r                                    # 7.4.0-pocketchip
        findmnt -no SOURCE,FSTYPE /                 # ubi0:rootfs ubifs
        cat /sys/class/mtd/mtd*/ecc_failures        # all 0
        systemctl --failed                          # nothing listed

Turn it off with `sudo poweroff`. A long press on the power button cuts the power without a clean shutdown.

## 7. Launcher fix and faster startup

`flash` does not install these. They are optional but recommended, and each can be undone with `undo`. On the PC,
in `mainline/`, with the PocketCHIP's address (`ip -br addr` on the device):

    ssh chip@ADDRESS mkdir -p setup
    scp -r launcher preload rootfs/fast-start.sh chip@ADDRESS:setup/

On the PocketCHIP:

    cd ~/setup
    sudo sh launcher/install.sh      # no more freezes; lighter battery script
    sudo sh fast-start.sh            # login no longer waits for the network
    sudo sh preload/install.sh       # launcher about 6 s sooner, Wi-Fi about 11 s later
    sudo reboot

`make launcher` rebuilds the launcher program instead of using the prebuilt one. It needs `clang`, `lld` and `llvm`.

## 8. Later: update only the kernel

This keeps your files and settings. After changing the kernel or its options:

    JOBS=$(nproc) make
    scripts/update-kernel.sh chip@ADDRESS

It checks the copied files, keeps the previous kernel and does not restart by itself. Run `sudo reboot` on the
device when you are ready. To go back: `scripts/update-kernel.sh chip@ADDRESS undo`, then restart again.

From an unpacked release package no build is needed. This way was only tested without a device. In package `2026.12.29-2`
run `touch out/overlay.tar.gz` first: its script takes the overlay for outdated, because both files have the same time.

## If something goes wrong

FEL mode is in ROM, so a bad flash can always be repaired over USB.

| Symptom | What to do |
|---|---|
| `no FEL device` | Check the jumper, use a data cable, replug after adding the udev rule |
| `the installer is still running` | Power off and enter FEL mode again |
| `device did not appear on 192.168.81.1` | Read the serial console. Check that the PC's network manager set up the new USB network interface |
| `U-Boot did not appear on USB` | Use a USB port of the PC itself and a data cable, enter FEL mode again |
| `may not be opened` | The udev rule must not name a product ID, see section 1; update it and replug |
| `not honoured: CONFIG_...` | The kernel or U-Boot version was changed and an option no longer exists |
| New patches have no effect | `make setup` applies them only to fresh sources, see `AGENTS.md` |
| Starts to a `=>` prompt | U-Boot could not load a kernel. Run `ubi part rootfs`, `ubifsmount ubi0:rootfs`, `ubifsls /boot` and read the errors |
| The new kernel does not start | At the `=>` prompt: `setenv oldkernel 1; boot` starts x-chip's 6.12 kernel (tested; it crashed once in three runs) |

**Only U-Boot is broken or changed:** enter FEL mode and run `CONFIRM_NAND_WRITE=YES scripts/device.sh flash-uboot`.
It keeps your files. Wait for `done, both copies were read back`.

**Back to the vendor system:** use Next Thing's `CHIP-tools` with the same `stable-pocketchip-b126.zip`. This also
erases everything, and was not tried in this project.

**Never run `nand scrub`.** It destroys the factory's bad-block marks, which cannot be restored.
