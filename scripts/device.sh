#!/bin/bash
# Talk to a PocketCHIP in FEL mode.
#   device.sh uboot          run U-Boot from RAM (writes nothing)
#   device.sh probe          boot Linux from RAM, record NAND facts, back up the
#                            boot blocks (writes nothing)
#   device.sh restart        from the installer Linux back to FEL mode, with the
#                            jumper still in place (writes nothing)
#   device.sh flash          ERASES the NAND and installs everything
#                            needs a probe record and CONFIRM_NAND_WRITE=YES
#                            SPL=ntc (default) or SPL=mainline
#                            EXTRAS=1 also installs launcher fix, fast-start, preload
#   device.sh flash-uboot    replaces only U-Boot in NAND, keeps the rootfs
#                            (same requirements as flash)
set -euo pipefail; . "$(dirname "$0")/env.sh"
KEY=$TOP/assets/installer_key; IP=192.168.81.1; HOSTMAC=de:ad:be:ef:53:02; REC=$TOP/probe
rsh() { ssh -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5 root@$IP "$@"; }
script() { # script <out> (U-Boot commands on stdin); mkimage needs a real file
  cat > "$1.txt"; mkimage -A arm -O linux -T script -C none -n pocketchip -d "$1.txt" "$1" >/dev/null
}

fel_check() {
  ! grep -qs '^CHIP-installer' /sys/bus/usb/devices/*/product || die "the installer is still running: power-cycle into FEL first"
  sunxi-fel ver || die "no FEL device: jumper FEL to GND, then connect micro-USB (udev rule: see README)"
}
fel_run() {  # fel_run [write addr file]...
  local log=$C/fel.log
  sunxi-fel -v -p uboot "$OUT/u-boot-sunxi-with-spl.bin" "$@" 2>&1 | tee "$log" | python3 "$TOP/scripts/progress.py" fel Upload
  ! grep -q 'SPL version mismatch' "$log" || die "sunxi-fel is too old; nothing was written"
}
# FEL is slow (0.2 MB/s): it only starts U-Boot, which takes the rest over fastboot.
# RAM: 42000000 fastboot buffer (32 MB), 45000000 kernel, 45d00000 FEL script,
# 45d80000 checksum, 45e00000 script, 45f00000 DTB, 46000000 SPL, 48000000 U-Boot,
# 4c000000 initrd, 50000000 read back
to_fastboot() {
  script "$C/fel.scr" <<< "mw.l 0x45e00000 0; echo waiting for the PC; if fastboot usb 0; then source 0x45e00000; else poweroff; fi"
  fel_run write 0x45d00000 "$C/fel.scr"
}
fb() { python3 "$TOP/scripts/fb.py" "$@" || die "${FBERR:-upload failed}"; }
fel_linux() { # fel_linux <dtb>: boot the installer Linux, U-Boot is in fastboot
  script "$C/boot.scr" <<< "setenv bootargs 'console=ttyS0,115200'; bootz 0x45000000 0x4c000000 0x45f00000"
  fb put "$OUT/zImage" 45000000 put "$1" 45f00000 put "$C/dl/initrd.uimage" 4c000000 put "$C/boot.scr" 45e00000 continue
  echo -n "waiting for USB network"
  for _ in $(seq 120); do
    if grep -qs "$HOSTMAC" /sys/class/net/*/address && ping -c1 -W1 $IP >/dev/null 2>&1; then echo " ok"; return; fi
    echo -n .; sleep 1
  done
  die "device did not appear on $IP; check the serial console"
}
geometry() { rsh 'cd /sys/class/mtd/mtd0 && echo $(cat erasesize writesize oobsize ecc_strength ecc_step_size)'; }
copy() { echo "nand write 0x48000000 $1 0x400000 && nand read 0x50000000 $1 0x400000 && cmp.b 0x48000000 0x50000000 0x400000"; }
WRITE_UBOOT="nand erase 0x800000 0x800000 && $(copy 0x800000) && $(copy 0xc00000)"
# nand_type <geometry>: sets CHIP and OOB (hex, as U-Boot prints it), fails for unknown chips
nand_type() {
  case $1 in
  "4194304 16384 1664 56 1024") CHIP="Hynix 8 GB MLC"; OOB=680 ;;
  "4194304 16384 1280 40 1024") CHIP="Toshiba 4 GB MLC"; OOB=500 ;;
  *) return 1 ;;
  esac
}
recorded() { # before writing: the probed chip is known and tested
  nand_type "$(cat "$REC/ok" 2>/dev/null)" || die "run '$0 probe' first"
  [ $OOB = 680 ] || [ "${UNTESTED_NAND:-}" = YES ] || die "nobody has tested writing to the $CHIP chip yet. To be the first, set UNTESTED_NAND=YES"
  # U-Boot looks again: the record could be from another PocketCHIP
  SAME_CHIP="nand info && test \${nand_oobsize} = $OOB"
}

case ${1:-} in
uboot) fel_check; fel_run ;;
probe)
  fel_check; mkdir -p "$REC"
  to_fastboot; fel_linux "$OUT/probe.dtb"
  rsh 'uname -a; cat /proc/mtd; for m in /sys/class/mtd/mtd[0-9]; do echo $m $(cat $m/name $m/flags $m/bad_blocks $m/ecc_failures); done; dmesg' > "$REC/report.txt"
  g=$(geometry); echo "geometry: $g"; nand_type "$g" || die "unknown NAND chip. Stopping."
  echo "NAND: $CHIP"
  for i in 0 1 2 3; do rsh "nanddump -q --noecc --oob --bb=dumpbad /dev/mtd$i | gzip -1" > "$REC/mtd$i.raw.gz"; gzip -t "$REC/mtd$i.raw.gz"; done
  echo "$g" > "$REC/ok"; grep -iE 'nand|bad (block|eraseblock)|ubi|error' "$REC/report.txt" | head -40
  rsh sh -s < "$TOP/scripts/diag-remote.sh" > "$REC/diag.txt" 2>&1 || echo "warning: diagnostics incomplete"
  echo "probe complete, nothing was written. Record: $REC" ;;
restart)  # The installer has no reboot command: perl makes the system call reboot(RB_AUTOBOOT). Not through
  # /dev/watchdog: Linux switches that on only once, and the chip sometimes ignores it.
  grep -qs '^CHIP-installer' /sys/bus/usb/devices/*/product || die "the installer is not running"
  timeout 15 ssh -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5 root@$IP \
    'sync; (sleep 1; perl -e "syscall(88, 0xfee1dead, 672274793, 0x1234567, 0)") >/dev/null 2>&1 </dev/null &' || die "the installer does not answer"
  for _ in $(seq 40); do
    sleep 1
    if grep -qs efe8 /sys/bus/usb/devices/*/idProduct && ! grep -qs '^CHIP-installer' /sys/bus/usb/devices/*/product; then
      sleep 1; echo "back in FEL mode"; exit
    fi
  done
  die "no FEL mode after the restart; is the jumper still connected?" ;;
flash-uboot)  # replace U-Boot only: SPL and rootfs are not touched
  [ "${CONFIRM_NAND_WRITE:-}" = YES ] || die "this rewrites U-Boot in NAND; set CONFIRM_NAND_WRITE=YES"
  recorded
  fel_check
  script "$C/uboot.scr" <<< "$SAME_CHIP && $WRITE_UBOOT"
  to_fastboot; fb put "$OUT/u-boot.eb" 48000000 put "$C/uboot.scr" 45e00000
  echo "== writing U-Boot"
  FBERR="U-Boot was not written correctly: enter FEL mode and run this again" fb run "source 45e00000"
  echo "done, both copies were read back: remove the FEL jumper and power cycle" ;;
flash)
  [ "${CONFIRM_NAND_WRITE:-}" = YES ] || die "this erases the NAND; set CONFIRM_NAND_WRITE=YES"
  recorded
  spl=$OUT/spl-${SPL:-ntc}-$OOB.nand; [ -f "$spl" ] || die "no $spl"
  fel_check
  script "$C/flash.scr" <<< "$SAME_CHIP && nand erase 0x0 0x800000 && nand write.raw.noverify 0x46000000 0x0 0x100 && nand write.raw.noverify 0x46000000 0x400000 0x100 && $WRITE_UBOOT"
  to_fastboot; fb put "$spl" 46000000 put "$OUT/u-boot.eb" 48000000 put "$C/flash.scr" 45e00000
  echo "== writing boot blocks"
  FBERR="the boot blocks were not written correctly: enter FEL mode and run this again" fb run "source 45e00000"
  fel_linux "$OUT/sun5i-r8-pocketchip.dtb"
  g=$(geometry); [ "$g" = "$(cat "$REC/ok")" ] || die "unexpected NAND geometry '$g'"
  echo "== formatting rootfs"
  rsh 'set -e; m=$(sed -n "s/^mtd\([0-9]*\):.*\"rootfs\"$/\1/p" /proc/mtd); [ -n "$m" ]
    [ "$(cat /sys/class/mtd/mtd$m/erasesize)" = 2097152 ] || { echo "rootfs is not in slc-mode"; exit 1; }
    ubiformat /dev/mtd$m -y -q; ubiattach -m $m; ubimkvol /dev/ubi0 -N rootfs -m; mkfs.ubifs /dev/ubi0_0
    mkdir -p /rootfs; mount -t ubifs /dev/ubi0_0 /rootfs'
  rsh "date -s @$(date +%s)" >/dev/null
  echo "== copying Debian 13"; python3 "$TOP/scripts/progress.py" send Debian "$C/dl/pocketchip-rootfs.tar.gz" | rsh 'tar -C /rootfs -xzf -'
  echo "== copying kernel";    rsh 'tar -C /rootfs -xzf -' < "$OUT/overlay.tar.gz"
  if [ "${EXTRAS:-}" = 1 ]; then  # launcher fix and faster startup, see README
    echo "== installing extras"
    tar -C "$TOP" --owner=0 --group=0 -czf - launcher preload rootfs/fast-start.sh | rsh 'mkdir -p /rootfs/opt/pocketchip-setup; tar -C /rootfs/opt/pocketchip-setup -xzf -'
    rsh sh -s /rootfs < "$TOP/scripts/extras-remote.sh" || die "the extras failed. The system itself is installed; run '$0 flash' again without EXTRAS=1 if it does not start"
  fi
  if compgen -G "$TOP/wifi/*.nmconnection" >/dev/null; then  # from wifi.sh backup
    echo "== adding the saved Wi-Fi networks"
    "$TOP/scripts/wifi.sh" pack | rsh 'tar -C /rootfs/etc/NetworkManager/system-connections -xzf -'
  fi
  echo "== verifying"
  tar -xOzf "$OUT/overlay.tar.gz" "boot/vmlinuz-$(cat "$OUT/kernel.release")" | sha256sum | cut -d' ' -f1 > "$C/k.sha"
  rsh "sync; umount /rootfs; mount -t ubifs /dev/ubi0_0 /rootfs; sha256sum /rootfs/boot/vmlinuz-$(cat "$OUT/kernel.release")" | grep -qf "$C/k.sha" || die "kernel read back differs"
  rsh 'umount /rootfs && ubidetach -d 0 && grep . /sys/class/mtd/mtd*/ecc_failures'
  echo "done: remove the FEL jumper and power cycle" ;;
*) sed -n '2,13p' "$0"; exit 1 ;;
esac
