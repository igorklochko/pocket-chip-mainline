#!/bin/bash
# Kernel, modules and DTBs -> out/
set -euo pipefail; . "$(dirname "$0")/env.sh"; mkdir -p "$LO" "$OUT"
make -s -C "$LS" O="$LO" sunxi_defconfig
(cd "$TOP" && "$LS/scripts/kconfig/merge_config.sh" -m -O "$LO" "$LO/.config" linux/pocketchip.config >/dev/null)
make -s -C "$LS" O="$LO" olddefconfig
check_config "$TOP/linux/pocketchip.config" "$LO/.config"
make -C "$LS" O="$LO" -j"$JOBS" zImage modules allwinner/sun5i-r8-{pocketchip,chip-nand}.dtb > "$C/linux.log" 2>&1 ||
  { grep -nE 'error|Error' "$C/linux.log" | head -20; die "kernel build"; }
s=$(stat -c%s "$LO/arch/arm/boot/zImage"); [ "$s" -lt 16777216 ] || die "zImage is $s bytes, load window is 16 MiB"
rm -rf "$C/modroot"; make -s -C "$LS" O="$LO" INSTALL_MOD_PATH="$C/modroot" INSTALL_MOD_STRIP=1 modules_install
rm -f "$C"/modroot/lib/modules/*/{build,source}
cp "$LO/arch/arm/boot/zImage" "$OUT/"; cp "$LO"/arch/arm/boot/dts/allwinner/sun5i-r8-{pocketchip,chip-nand}.dtb "$OUT/"
cp "$LO/include/config/kernel.release" "$OUT/kernel.release"; cp "$LO/.config" "$OUT/kernel.config"
echo "Linux ok: $(cat "$OUT/kernel.release"), zImage $s bytes"
