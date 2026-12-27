#!/bin/bash
# U-Boot for FEL and NAND -> out/
set -euo pipefail; . "$(dirname "$0")/env.sh"; mkdir -p "$UO" "$OUT"
make -s -C "$US" O="$UO" CHIP_defconfig
(cd "$TOP" && "$US/scripts/kconfig/merge_config.sh" -m -O "$UO" "$UO/.config" uboot/pocketchip.config >/dev/null)
make -s -C "$US" O="$UO" olddefconfig
check_config "$TOP/uboot/pocketchip.config" "$UO/.config"
make -C "$US" O="$UO" -j"$JOBS" > "$C/uboot.log" 2>&1 || { tail -20 "$C/uboot.log"; die "U-Boot build"; }
# The SPL copies at most CONFIG_SYS_MONITOR_LEN / 768 KiB from NAND.
s=$(stat -c%s "$UO/u-boot-dtb.bin"); [ "$s" -le 786432 ] || die "u-boot-dtb.bin is $s bytes, limit 786432"
cp "$UO/u-boot-sunxi-with-spl.bin" "$UO/u-boot-dtb.bin" "$OUT/"; cp "$UO/spl/sunxi-spl.bin" "$OUT/"
install -D "$UO/tools/mkimage" "$C/tools/bin/mkimage"
echo "U-Boot ok ($s bytes)"
