PocketCHIP: Linux 7.4 and Debian 13
===================================

For the PocketCHIP with the Hynix H27UCG8T2ETR 8 GB NAND. The script checks
this first. It also recognises the Toshiba 4 GB chip, but only tests it and does
not install, because nobody has tried that yet. Other chips are refused.
Unofficial, no warranty.

The Debian 13 system and the installer are built by x-chip, the project that
revived the Next Thing software: https://github.com/nextthingco/x-chip-os and
x-chip-tools. This package adds a current kernel, boot loader and fixes. It is
not made or supported by x-chip.

INSTALLING ERASES EVERYTHING ON THE POCKETCHIP. Copy your files off first.

You need
  - an x86-64 Linux PC with ssh, python3 and 1.3 GB of free space; also curl
    and internet, unless this is the "-complete" package
  - a micro-USB data cable and a jumper wire
  - a charged battery, and about 15 minutes

1. Allow USB access without root (once), then replug. Do this again if you
   used an older package, the rule has changed:

   echo 'SUBSYSTEM=="usb", ATTRS{idVendor}=="1f3a", MODE="0660", TAG+="uaccess"' | sudo tee /etc/udev/rules.d/70-sunxi-fel.rules
   sudo udevadm control --reload

2. Put the PocketCHIP in FEL mode: turn it off and unplug USB (hold the power
   button for 10 seconds if it hangs). Connect FEL to GND with the jumper: on
   header U14 FEL is pin 7, GND is pin 1 or 39. Check the labels, other pins
   carry voltage. Plug in USB; if nothing happens, press the power button.
   The screen stays black.

3. Run ./flash.sh and follow it. It downloads the Debian image and the
   installer from x-chip (550 MB, checked; the "-complete" package already
   contains them), tests the device without writing,
   asks before erasing, and then installs. Leave the jumper and the cable
   connected until it says "Finished".

   ./flash.sh check   only tests the device
   ./flash.sh plain   leaves out the launcher fix and the startup extras

4. Turn it off, remove the jumper, turn it on. The first start takes up to two
   minutes. User and password are "chip". CHANGE THE PASSWORD with "passwd"
   before you connect to a network: SSH is on.
   Wi-Fi: sudo nmcli --ask device wifi connect "NETWORK NAME"

If something fails, turn the device off and on in FEL mode and run ./flash.sh
again: FEL is in ROM and always works. More help: REPRODUCE.md.

Known limits
  - A long press on the power button cuts the power. Use "sudo poweroff".
  - Bluetooth is occasionally missing after a restart. Restart again.
  - Not tested: Bluetooth pairing, long-term flash wear.
  - The fallback kernel crashed once in three runs.
  - The extras can be undone, see /opt/pocketchip-setup and REPRODUCE.md.

Licenses and sources
  MIT, except for the parts listed in README.md. Texts are in licenses/.
  Linux       v7.4 + linux/patches, linux/pocketchip.config       GPL-2.0
  U-Boot      v2026.10 + uboot/patches, uboot/pocketchip.config   GPL-2.0+
  spl-ntc     https://github.com/nextthingco/CHIP-u-boot
              commit 5f814bb, built by Next Thing Co.             GPL-2.0+
  sunxi-fel   revision and libraries in versions.env   GPL-2.0+, LGPL-2.1+,
                                                       zlib, BSD-2-Clause
  pocket-home launcher/SOURCE_COMMIT + patch                      GPL-3.0+
  rtw8723b_fw.bin  Realtek, licenses/realtek-firmware.txt
  x-chip      Debian image and installer: each package keeps its license. The
              "-complete" package lists them with their sources in
              licenses/x-chip/. Otherwise see x-chip's repositories.
  "make setup && make" builds everything from source, see REPRODUCE.md.
  Project: https://github.com/igorklochko/pocket-chip-mainline
