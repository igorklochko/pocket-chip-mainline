#!/bin/bash
# Use the PocketCHIP in fastboot. Start it there with "sudo pocketchip-fastboot"
# in its Terminal, or "fastboot usb 0" at the U-Boot prompt.
#   fastboot.sh info               show what answers, writes nothing
#   fastboot.sh boot [ZIMAGE DTB]  start a kernel from RAM, writes nothing
#   fastboot.sh flash-uboot        replace both U-Boot copies in the NAND
#                                  needs CONFIRM_NAND_WRITE=YES
#   fastboot.sh continue           go on with the normal start
set -euo pipefail; . "$(dirname "$0")/env.sh"
FB=$(command -v fastboot || true); [ -n "$FB" ] || FB=$C/tools/android/usr/bin/fastboot
[ -x "$FB" ] || die "please install fastboot (package android-tools or fastboot)"
fb() { timeout "${T:-60}" "$FB" "$@"; }
present() {
  fb devices | grep -v "no permissions" | grep -qi fastboot && return
  grep -qs 1010 /sys/bus/usb/devices/*/idProduct && die "the PocketCHIP is there, but may not be opened: check the udev rule in README.md"
  die "no PocketCHIP in fastboot"
}
case ${1:-} in
info) present; fb devices; for v in version product max-download-size; do fb getvar $v 2>&1 | head -1; done ;;
boot)
  k=${2:-$OUT/zImage}; d=${3:-$OUT/sun5i-r8-pocketchip.dtb}; [ -f "$k" ] && [ -f "$d" ] || die "no $k or $d"
  present
  fb --header-version 2 --page-size 2048 --base 0x40000000 --kernel-offset 0x02000000 --dtb-offset 0x03000000 --dtb "$d" \
    --cmdline 'console=tty0 console=ttyS0,115200 ubi.mtd=rootfs root=ubi0:rootfs rootfstype=ubifs rootflags=bulk_read rw rootwait fw_devlink=permissive' boot "$k" 2>&1 | tee "$C/fb.log" || true
  # U-Boot leaves USB before the PC has read its answer: no failure
  grep -q 'usb_read failed: No such device' "$C/fb.log" && echo "handed over to the kernel, follow it on the screen or serial console" && exit
  ! grep -q FAILED "$C/fb.log" ;;
flash-uboot)
  [ "${CONFIRM_NAND_WRITE:-}" = YES ] || die "this rewrites U-Boot in NAND; set CONFIRM_NAND_WRITE=YES"
  present; fb flash uboot "$OUT/u-boot.eb"; echo "both copies written and read back; 'fastboot.sh continue' or restart" ;;
continue) present; fb continue ;;
*) sed -n '2,9p' "$0"; exit 1 ;;
esac
