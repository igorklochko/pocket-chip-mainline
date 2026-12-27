#!/bin/bash
# Talk to a PocketCHIP in FEL mode.
#   device.sh uboot          run U-Boot from RAM (writes nothing)
#   device.sh probe          boot Linux from RAM, record NAND facts, back up the
#                            boot blocks (writes nothing)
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
fel_linux() { # fel_linux <dtb> <boot.scr> [write addr file]...
  local dtb=$1 scr=$2; shift 2
  fel_run write 0x42000000 "$OUT/zImage" write 0x43000000 "$dtb" write 0x43100000 "$scr" write 0x43300000 "$C/dl/initrd.uimage" "$@"
  echo -n "waiting for USB network"
  for _ in $(seq 120); do
    if grep -qs "$HOSTMAC" /sys/class/net/*/address && ping -c1 -W1 $IP >/dev/null 2>&1; then echo " ok"; return; fi
    echo -n .; sleep 1
  done
  die "device did not appear on $IP; check the serial console"
}
geometry() { rsh 'cd /sys/class/mtd/mtd0 && echo $(cat erasesize writesize oobsize ecc_strength ecc_step_size)'; }
WANT="4194304 16384 1664 56 1024"

case ${1:-} in
uboot) fel_check; fel_run ;;
probe)
  fel_check; mkdir -p "$REC"
  script "$C/probe.scr" <<< "setenv bootargs 'console=ttyS0,115200'; bootz 0x42000000 0x43300000 0x43000000"
  fel_linux "$OUT/probe.dtb" "$C/probe.scr"
  rsh 'uname -a; cat /proc/mtd; for m in /sys/class/mtd/mtd[0-9]; do echo $m $(cat $m/name $m/flags $m/bad_blocks $m/ecc_failures); done; dmesg' > "$REC/report.txt"
  g=$(geometry); echo "geometry: $g"; [ "$g" = "$WANT" ] || die "unexpected NAND, expected '$WANT'. Stopping."
  for i in 0 1 2 3; do rsh "nanddump -q --noecc --oob --bb=dumpbad /dev/mtd$i | gzip -1" > "$REC/mtd$i.raw.gz"; gzip -t "$REC/mtd$i.raw.gz"; done
  echo "$g" > "$REC/ok"; grep -iE 'nand|bad (block|eraseblock)|ubi|error' "$REC/report.txt" | head -40
  rsh sh -s < "$TOP/scripts/diag-remote.sh" > "$REC/diag.txt" 2>&1 || echo "warning: diagnostics incomplete"
  echo "probe complete, nothing was written. Record: $REC" ;;
flash-uboot)  # replace U-Boot only: SPL and rootfs are not touched
  [ "${CONFIRM_NAND_WRITE:-}" = YES ] || die "this rewrites U-Boot in NAND; set CONFIRM_NAND_WRITE=YES"
  [ "$(cat "$REC/ok" 2>/dev/null)" = "$WANT" ] || die "run '$0 probe' first"
  fel_check
  script "$C/uboot.scr" <<< "if nand erase 0x800000 0x800000 && nand write 0x48000000 0x800000 0x400000 && nand write 0x48000000 0xc00000 0x400000 && nand read 0x4c000000 0x800000 0x400000 && cmp.b 0x48000000 0x4c000000 0x400000 && nand read 0x4c000000 0xc00000 0x400000 && cmp.b 0x48000000 0x4c000000 0x400000; then echo U-BOOT UPDATE OK; else echo U-BOOT UPDATE FAILED; fi"
  fel_run write 0x43100000 "$C/uboot.scr" write 0x48000000 "$OUT/u-boot.eb"
  echo "wait for 'U-BOOT UPDATE OK' on the serial console, then remove the FEL jumper and power cycle" ;;
flash)
  [ "${CONFIRM_NAND_WRITE:-}" = YES ] || die "this erases the NAND; set CONFIRM_NAND_WRITE=YES"
  [ "$(cat "$REC/ok" 2>/dev/null)" = "$WANT" ] || die "run '$0 probe' first"
  spl=$OUT/spl-${SPL:-ntc}.nand; [ -f "$spl" ] || die "no $spl"
  fel_check
  script "$C/flash.scr" <<< "echo == writing boot blocks ==
nand erase 0x0 0x1000000
setenv bootargs 'console=ttyS0,115200'
if nand write.raw.noverify 0x46000000 0x0 0x100 && nand write.raw.noverify 0x46000000 0x400000 0x100 && nand write 0x48000000 0x800000 0x400000 && nand write 0x48000000 0xc00000 0x400000; then bootz 0x42000000 0x43300000 0x43000000; else echo BOOT BLOCK WRITE FAILED; fi"
  fel_linux "$OUT/sun5i-r8-pocketchip.dtb" "$C/flash.scr" write 0x46000000 "$spl" write 0x48000000 "$OUT/u-boot.eb"
  g=$(geometry); [ "$g" = "$WANT" ] || die "unexpected NAND geometry '$g'"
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
  echo "== verifying"
  tar -xOzf "$OUT/overlay.tar.gz" "boot/vmlinuz-$(cat "$OUT/kernel.release")" | sha256sum | cut -d' ' -f1 > "$C/k.sha"
  rsh "sync; umount /rootfs; mount -t ubifs /dev/ubi0_0 /rootfs; sha256sum /rootfs/boot/vmlinuz-$(cat "$OUT/kernel.release")" | grep -qf "$C/k.sha" || die "kernel read back differs"
  rsh 'umount /rootfs && ubidetach -d 0 && grep . /sys/class/mtd/mtd*/ecc_failures'
  echo "done: remove the FEL jumper and power cycle" ;;
*) sed -n '2,11p' "$0"; exit 1 ;;
esac
