# PocketCHIP on current upstream

Runs a Next Thing Co. PocketCHIP on current Linux and U-Boot, with Debian 13 in its internal flash.
The vendor is gone and its last software was Linux 4.4, U-Boot 2016.01 and Debian 8. This project starts
from upstream and carries a small patch set instead of porting the vendor's kernel forward.

**Based on x-chip.** The Debian 13 system and the installer system come from x-chip, the project that revived the Next
Thing software: [x-chip-os](https://github.com/nextthingco/x-chip-os) and
[x-chip-tools](https://github.com/nextthingco/x-chip-tools). This project replaces the kernel and the boot loader, keeps
x-chip's 6.12 kernel as the fallback, and adds fixes on top. It is not made or supported by x-chip.

| Part | Version |
|---|---|
| Linux | 7.4 + 6 patches (`linux/patches`) |
| U-Boot | v2026.10 + 15 patches (`uboot/patches`) |
| Userland | Debian 13 armhf, prebuilt by x-chip (pinned in `versions.env`) |
| First-stage loader (SPL) | Next Thing's 2016 build; a v2026.10 one is built but has never started from NAND |

Target: PocketCHIP (v73 keyboard) with the Hynix H27UCG8T2ETR-BC 8 GB MLC NAND. The Toshiba
TC58TEG5DCLTA00 4 GB MLC is detected and prepared for, but nobody has tested it; the installer only checks it. Other
chips are refused. With the Hynix chip it has started from NAND without USB or a jumper since December 2026.

## Status

| Works | Not checked |
|---|---|
| Start from NAND, display, keyboard and touch drivers | Touch accuracy, every key |
| Wi-Fi, Bluetooth controller, also after a restart | Bluetooth pairing |
| Two programs opening the sound output at once | How it sounds |
| Fastboot, with a time limit that saves the battery | Installing from other systems than x86-64 Linux |
| Battery readings, low-battery messages, clean power-off | Long-term wear, repeated power cuts |
| Start without the desktop on a CHIP alone | CHIP alone with a battery |

### Known issues

- **Releases before 2026.12.29-2 can freeze:** programs stop reacting while the network still answers. It was seen once,
  during an installation. Install the newer release, or update only the kernel (see `REPRODUCE.md`, section 8).
- **A long press on the power button cuts the power** without a clean shutdown. Use `sudo poweroff`.
- **An empty battery looks like a broken system:** it stops early in U-Boot, or the screen stays dark. Charge it for half
  an hour before you look further.

## Install the ready-made package

For owners who only want to use it: download the newest archive from
https://github.com/igorklochko/pocket-chip-mainline/releases, unpack it and follow `README.txt`. It needs an x86-64
Linux PC, a data cable and a jumper wire, but no compiler and no Android tools. `./flash.sh` checks the PocketCHIP
without writing, asks before it **erases everything**, and installs. It includes the launcher fix and the startup
extras below; `./flash.sh plain` leaves them out.

To make such a package: `scripts/build-release.sh VERSION`, in a clean clone, see the top of the script.

## Build

**`REPRODUCE.md` is the full step-by-step guide**, from an empty folder to a flashed device. In short:

Needs an x86-64 Linux PC, the packages listed at the top of `scripts/setup.sh`, and Next Thing's
`stable-pocketchip-b126.zip` in `../chip-code/` (or set `NTC_ZIP`), which supplies the SPL.

    make setup     # pinned sources, toolchain, binaries -> .cache/
    make           # -> out/
    make launcher  # optional: rebuilds the home screen program -> out/pocket-home (needs clang, lld, llvm)

## Install

Connect the serial adapter (115200 8N1). Jumper FEL to GND, then plug in micro-USB.
For access without root, install this udev rule and replug:

    SUBSYSTEM=="usb", ATTRS{idVendor}=="1f3a", MODE="0660", TAG+="uaccess"

| Command | Writes to NAND | Effect |
|---|---|---|
| `scripts/device.sh uboot` | no | runs U-Boot from RAM |
| `scripts/device.sh probe` | no | runs Linux from RAM, checks the NAND, saves the boot blocks to `probe/` |
| `scripts/device.sh restart` | no | goes from the running installer back to FEL mode, with the jumper in place |
| `scripts/device.sh flash` | **erases everything** | installs the whole system |
| `scripts/device.sh flash-uboot` | U-Boot only | replaces both U-Boot copies and reads them back |

FEL only starts U-Boot (4 seconds). U-Boot then receives everything else over fastboot (`scripts/fb.py`), which is
about 80 times faster. Each file is checked in RAM before it is used.

The two writing commands need a successful `probe` first and `CONFIRM_NAND_WRITE=YES` in the environment.
`probe` does not save your files: copy those off the old system first. Afterwards remove the jumper and
power-cycle.

`probe` and `flash` log in to the installer with `assets/installer_key`, which is not in git. It is the public
throwaway key from `assets/` in https://github.com/nextthingco/x-chip-tools (`chmod 600` it).

**Recovery.** FEL mode is in the chip's ROM, so a bad flash can be repaired over USB. To return to the vendor
system, use `CHIP-tools` with `stable-pocketchip-b126.zip`.

### Fastboot

U-Boot answers to `fastboot` over the micro-USB port. To start it, run `sudo pocketchip-fastboot` on the PocketCHIP
(restarts into fastboot once) or `fastboot usb 0` at the U-Boot prompt. It also starts when nothing can boot.
Connect the PC within 5 minutes. Without a PC (a charger does not count) fastboot then ends, to save the battery:
after `pocketchip-fastboot` the normal start follows, and if nothing can boot the PocketCHIP turns off.

| Command on the PC | Effect |
|---|---|
| `scripts/fastboot.sh info` | shows what answers |
| `scripts/fastboot.sh boot [ZIMAGE DTB]` | starts a kernel from RAM, writes nothing |
| `CONFIRM_NAND_WRITE=YES scripts/fastboot.sh flash-uboot` | replaces both U-Boot copies, checks the first before it touches the second |
| `scripts/fastboot.sh continue` | goes on with the normal start |

`scripts/fastboot.sh` needs the `fastboot` program (package `android-tools` or `fastboot`); installing does not.
Only `uboot` can be flashed. The root filesystem is UBI on SLC-mode flash, which standard fastboot would damage.

### Wi-Fi after an installation

    scripts/wifi.sh backup chip@ADDRESS

copies the Wi-Fi networks of a running device to `wifi/`. `device.sh flash`, and so `flash.sh`, puts them on every new
installation, which then connects by itself. The files hold the passwords, so git ignores the folder. Delete it to
install without Wi-Fi. Such a device is on your network from its first start with the password `chip`: change it at once.

### Launcher

`device.sh flash` installs the patched launcher, the faster startup and `preload/` only with `EXTRAS=1` in the
environment. On an installed system, copy `launcher/` to the device, run `install.sh` as root and restart the
launcher. `install.sh undo` reverts it. Packaged programs are not modified: the new ones go to `/usr/local`, which
takes precedence.

### Faster startup

On an installed system, copy `rootfs/fast-start.sh` to the device and run it as root (`fast-start.sh undo` reverts),
then restart. The desktop no longer waits for the network, and four idle services are off:
systemd-networkd, `networking`, nftables and e2scrub. NetworkManager still handles Wi-Fi. If you add firewall
rules, enable `nftables` again.

`preload/` goes further: it reads the desktop's programs from flash in order, which is much faster than in
scattered pieces. Copy the folder to the device and run `install.sh` as root (`install.sh undo` reverts). The
launcher starts about 6 s sooner, but Wi-Fi connects about 11 s later.

### Headless: a CHIP without a PocketCHIP

At every start the boot script asks the ID chip on the 1-Wire bus which board this is, up to five times. With a
PocketCHIP the desktop starts. With a CHIP alone, or another add-on board, it uses the plain CHIP device tree and
starts without the desktop and without the PocketCHIP's battery warnings. If a battery is connected, it turns off
after a minute below 3.3 V.

Log in over SSH, the serial adapter, or the micro-USB port: with a data cable the PC sees a serial port, for example
`picocom /dev/ttyACM0` (press Enter). Set up Wi-Fi there with `nmtui`. The user is `chip`, the first password `chip`: change it.

To choose by hand, write `model=chip` or `model=pocketchip` to `/boot/model.txt`, or use `setenv model chip; boot` at
the U-Boot prompt for one start. `update-kernel.sh` writes `model=pocketchip` there by itself if it finds a PocketCHIP
with a U-Boot older than patch 0015, which can miss the ID chip. Delete the file after updating U-Boot.

Tested on 2026-12-28 on a CHIP taken out of its PocketCHIP, powered over USB without a battery: it chose this mode by
itself, with Wi-Fi, SSH and Bluetooth. The USB login was tested with the CHIP back in the PocketCHIP and this mode chosen
by hand. If the port does not react right after the start, wait a few seconds and connect again. The VGA and HDMI boards
have no picture with the 7.4 kernel.

## What was changed

### Linux

| Patch | Why |
|---|---|
| 0001 device tree | Upstream has the CHIP but not the PocketCHIP: adds LCD, backlight, touch, keyboard and NAND |
| 0002 touch properties | Removes properties that the touch driver ignores |
| 0003 NAND timing | Uses the chip's timing mode 1 instead of the slowest mode 0 |
| 0004 Bluetooth reset | Adds the chip's reset line (PB4). Without it the chip kept its old speed over a restart and never answered |
| 0005 CHIP with NAND | Device tree for a CHIP without a PocketCHIP |
| 0006 timer freeze | A timer stopped one tick before its end could stay dead, and the whole system froze |

`linux/pocketchip.config` is applied on top of `sunxi_defconfig`. Besides the hardware it enables what the
desktop needs, notably `SYSVIPC` (fast X drawing, sound mixing), and modules for common USB accessories, exFAT
and NTFS. Wi-Fi uses `rtw88_8723bs`, which replaced the old staging driver in 7.4.

### U-Boot

| Patch | Why |
|---|---|
| 0001, 0002 SLC mode | Reads the root filesystem the way Linux writes it; refuses UBI on plain MLC |
| 0003 SPL ECC | Fixes the ECC calculation for this chip (only matters for the unused v2026.10 SPL) |
| 0004 device tree | Describes the NAND and its partitions |
| 0005 `w1 read` | Lets the fallback boot script identify the add-on board; taken from x-chip |
| 0006 64-bit partitions | The 8 GB partition size was cut to 32 bits, so UBI did not attach |
| 0007 ECC status | Read errors were checked too late, so one flipped bit in an empty page stopped the boot |
| 0008 fastboot | Starts fastboot on request, and flashes U-Boot with our own checked steps |
| 0009 restart | `reset` hung: the watchdog must be enabled repeatedly on this chip |
| 0010 fastboot time limit | Without a PC, fastboot waited until the battery was empty |
| 0011 NAND detection | Takes the error correction from the detected chip: the value for Hynix does not fit on Toshiba |
| 0012 NAND partitions | Passes U-Boot's partitions to the kernel, so that both always use the same layout |
| 0013 1-Wire search | Searches again when the first search missed the board's ID chip, needed for the choice at boot |
| 0014 1-Wire CRC | Ignores IDs read with bit errors and searches again |
| 0015 1-Wire timing | Screen updates disturbed about a third of the ID chip reads |

### System

- The kernel is loaded from `/boot` on the root filesystem. If that fails, U-Boot starts x-chip's 6.12 kernel.
  To choose it by hand, at the U-Boot prompt: `setenv oldkernel 1; boot`.
- `rootflags=bulk_read` speeds up sequential reads.
- `sudo pocketchip-fastboot` restarts into fastboot once; `cancel` takes the request back.
- Two systemd drop-ins keep an I2C fault from hanging the boot, and recreate missing SSH host keys.
- The low-battery messages work again: at about 15% and 5%, and at 0% a clean power-off after 30 seconds, unless you
  connect the charger. They appear over fullscreen programs. The original programs need Python 2, which Debian 13 lacks.
- The launcher checks Wi-Fi on its own thread instead of freezing the interface. The battery script reads the
  kernel's values every 10 s instead of starting dozens of programs every 2 s, and no longer writes to NAND.

### Measured on the device

| | Before | After |
|---|---|---|
| NAND read speed | 1.3-1.5 MB/s | 4.5-5 MB/s |
| systemd starts after | 11.3 s | 6.7 s |
| Launcher blocked | 34 % of the time, up to 9.2 s | 0 % in 40 s |
| Upload for an installation (48 MB) | about 3.5 min (calculated) | 3.5 s |
| CPU busy when idle | about 18 % | about 13 % |
| Launcher starts after (`fast-start.sh`, one start each) | 83 s | 77 s |
| Launcher starts after (`preload/`, four starts each) | 77 s | 71 s |

## NAND layout

Erase blocks are 4 MiB, pages 16 KiB with 1664 bytes of OOB, ECC is BCH-56 per 1024 bytes. The Toshiba chip has 1280 bytes
of OOB, BCH-40, and half the capacity.

| Offset | Size | Content |
|---|---|---|
| 0x0, 0x400000 | 4 MiB each | SPL and backup |
| 0x800000, 0xc00000 | 4 MiB each | U-Boot and backup |
| 0x1000000 | rest | `rootfs`: UBI and UBIFS in `slc-mode`, about 4 GB usable |

SLC mode uses half the capacity. Linux refuses UBI on MLC flash without it.

## Repository

| Path | Content |
|---|---|
| `versions.env` | pinned upstream versions and checksums |
| `linux/`, `uboot/` | patches and config fragments |
| `rootfs/` | boot script, systemd drop-ins, faster-startup script |
| `launcher/` | launcher patch, prebuilt binary, battery script, installer, pinned build packages |
| `preload/` | startup preloader: source, prebuilt binary, page list, installer |
| `scripts/` | setup, build and device scripts, `fb.py` (fastboot client) |
| `release/` | installer and guide for the package |
| `REPRODUCE.md` | step-by-step build and flash guide |
| `.cache/`, `out/`, `probe/` | sources, results, device backups and logs; not in git |

`AGENTS.md` has the working rules and pitfalls for anyone, or any coding agent, changing this project.

## License

MIT, see `LICENSE`, except for the parts that build on other projects:

| Path | License |
|---|---|
| `linux/patches/` | as the Linux files they change: GPL-2.0, some device trees GPL-2.0+ or MIT |
| `uboot/patches/` | as the U-Boot files they change: mostly GPL-2.0+. 0001 is by Chris Morgan, 0005 comes from x-chip |
| `launcher/pocket-home`, `launcher/0001-*.patch` | GPL-3.0-or-later, as pocket-home. Source: the commit in `launcher/SOURCE_COMMIT` of https://github.com/nextthingco/PocketCHIP-pocket-home plus the patch; `make launcher` builds it |

The "-complete" release package also contains x-chip's Debian image and installer. Their packages keep their own
licenses; `licenses/x-chip/` in it lists each one with its source.

Everything that `make setup` downloads, and the vendor's first-stage loader, keeps its own license and is not part
of this repository.
