#!/bin/bash
# NAND boot blocks, probe DTB, boot script and rootfs overlay -> out/
set -euo pipefail; . "$(dirname "$0")/env.sh"
PAGE=16384 OOB=1664 EB=4194304  # Hynix; Next Thing's SPL also comes for the Toshiba chip
W=$C/images; rm -rf "$W"; mkdir -p "$W"
KVER=$(cat "$OUT/kernel.release")

# --- SPL erase block: copies at pages 0/64/128/192, random filler between ---
pack() { sunxi-nand-image-builder -c 64/1024 -p $PAGE -o $OOB -u 1024 -e $EB -b -s "$1" "$2"; }
build_spl() {
  local n; pack "$1" "$W/one"; n=$(( $(stat -c%s "$W/one") / (PAGE + OOB) )); : > "$2"
  for _ in 0 1 2 3; do
    head -c $(( (64 - n) * 1024 )) /dev/urandom > "$W/pad"; pack "$W/pad" "$W/pad.nand"
    cat "$W/one" "$W/pad.nand" >> "$2"
  done
  [ "$(stat -c%s "$2")" = $(( 256 * (PAGE + OOB) )) ] || die "SPL image has a wrong size"
}
unzip -p "$NTC_ZIP" stable-pocketchip-b126/spl-400000-4000-680.bin > "$OUT/spl-ntc-680.nand"
unzip -p "$NTC_ZIP" stable-pocketchip-b126/spl-400000-4000-500.bin > "$OUT/spl-ntc-500.nand"
build_spl "$OUT/sunxi-spl.bin" "$OUT/spl-mainline-680.nand"
dd if="$OUT/u-boot-dtb.bin" of="$OUT/u-boot.eb" bs=$EB conv=sync status=none

# --- DTB for the read-only probe: no on-flash BBT (its creation writes), all ro ---
cp "$OUT/sun5i-r8-pocketchip.dtb" "$OUT/probe.dtb"
N=/soc/nand-controller@1c03000/nand@0
fdtput -d "$OUT/probe.dtb" $N nand-on-flash-bbt
for p in $(fdtget -l "$OUT/probe.dtb" $N/partitions); do fdtput -t x "$OUT/probe.dtb" $N/partitions/$p read-only; done

# --- rootfs overlay, unpacked over the x-chip Debian 13 userland ---
O=$W/ov; mkdir -p "$O/boot/dtbs/$KVER" "$O/usr/lib/modules" "$O/usr/lib/firmware/rtw88" "$O/etc/flash-kernel/bootscript"
cp "$OUT/zImage" "$O/boot/vmlinuz-$KVER"; cp "$OUT/kernel.config" "$O/boot/config-$KVER"
cp "$OUT"/sun5i-r8-{pocketchip,chip-nand}.dtb "$O/boot/dtbs/$KVER/"
cp -a "$C/modroot/lib/modules/$KVER" "$O/usr/lib/modules/"
cp "$C/dl/rtw8723b_fw.bin" "$O/usr/lib/firmware/rtw88/"
install -Dm644 "$TOP/rootfs/no-limit-timeout.conf" "$O/etc/systemd/system/no-limit.service.d/timeout.conf"
install -Dm755 "$TOP/rootfs/pocketchip-fastboot" "$O/usr/local/sbin/pocketchip-fastboot"
install -Dm644 "$TOP/rootfs/sshd-keygen.conf" "$O/etc/systemd/system/sshd-keygen.service.d/always.conf"
# start without the desktop on a CHIP that is not in a PocketCHIP, see rootfs/boot.cmd
install -Dm755 "$TOP/rootfs/headless/pocketchip-usb-serial" "$O/usr/local/sbin/pocketchip-usb-serial"
Y=$O/usr/lib/systemd/system
install -Dm644 "$TOP/rootfs/headless/pocketchip-usb-serial.service" "$Y/pocketchip-usb-serial.service"
install -Dm644 "$TOP/rootfs/headless/usb-serial.conf" "$Y/multi-user.target.d/pocketchip-usb-serial.conf"
for u in pocketchip-.timer pocketchip-preload.service; do
  install -Dm644 "$TOP/rootfs/headless/not-headless.conf" "$Y/$u.d/not-headless.conf"
done
# flash-kernel regenerates boot.scr from this template, so ours must be the template
tar -xOzf "$C/dl/pocketchip-rootfs.tar.gz" ./etc/flash-kernel/bootscript/bootscr.chip > "$W/fallback.cmd"
[ "$(grep -c '^setenv bootargs ' "$W/fallback.cmd")" = 1 ] || die "x-chip's boot script has changed"
sed -i '/^setenv bootargs /a setenv bootargs "${bootargs} ${headless}"' "$W/fallback.cmd"
{ sed "s/@@MAINLINE_KVER@@/$KVER/g" "$TOP/rootfs/boot.cmd"; cat "$W/fallback.cmd"; } > "$O/etc/flash-kernel/bootscript/bootscr.chip"
sed "s/@@KERNEL_VERSION@@/$FALLBACK_KVER/g" "$O/etc/flash-kernel/bootscript/bootscr.chip" > "$W/boot.cmd"
mkimage -A arm -O linux -T script -C none -n pocketchip -d "$W/boot.cmd" "$O/boot/boot.scr" >/dev/null
tar -C "$O" --owner=0 --group=0 --numeric-owner -czf "$OUT/overlay.tar.gz" boot usr etc
ls -l "$OUT"
