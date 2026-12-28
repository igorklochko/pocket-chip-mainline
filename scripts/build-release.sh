#!/bin/bash
# Package for other PocketCHIP owners -> out/release/
# Run in a clean clone, so that nothing personal ends up in the kernel:
#   export KBUILD_BUILD_USER=build KBUILD_BUILD_HOST=localhost
#   make setup && make && scripts/build-release.sh VERSION
set -euo pipefail; . "$(dirname "$0")/env.sh"; unset ARCH CROSS_COMPILE
V=${1:-}; case $V in ''|*[!0-9A-Za-z.-]*) die "usage: $0 VERSION";; esac
grep -qa 'Linux version [^ ]* (build@localhost)' "$LO/vmlinux" || die "the kernel names the PC that built it, see the top of this script"
cmp -s "$LO/arch/arm/boot/zImage" "$OUT/zImage" || die "out/zImage is not the kernel in $LO"
[ "$OUT/overlay.tar.gz" -nt "$OUT/zImage" ] || die "run scripts/build-images.sh"
N=pocketchip-mainline-$V; R=$OUT/release; P=$R/$N; B=$C/static; rm -rf "$P" "$R/$N.tar.gz"; mkdir -p "$P" "$B"

# --- sunxi-fel that runs on any x86-64 Linux: static, libusb without udev ---
get() { local f=$C/dl/${1##*/}; echo "$2  $f" | sha256sum -c --status 2>/dev/null || curl -fL -o "$f" "$1"; echo "$2  $f" | sha256sum -c --quiet; }
get "$LIBUSB_URL" "$LIBUSB_SHA256"; get "$ZLIB_URL" "$ZLIB_SHA256"; get "$DTC_URL" "$DTC_SHA256"
for u in "$LIBUSB_URL" "$ZLIB_URL" "$DTC_URL"; do tar -C "$B" -xf "$C/dl/${u##*/}"; done
d() { basename "$1" | sed 's/\.tar\..*//'; }; U=$B/$(d "$LIBUSB_URL"); Z=$B/$(d "$ZLIB_URL"); D=$B/$(d "$DTC_URL")
{ (cd "$U"; ./configure -q --disable-udev --disable-shared; make -s -j"$JOBS" -C libusb)
  (cd "$Z"; ./configure --static; make -s -j"$JOBS" libz.a)
  (cd "$D/libfdt"; gcc -O2 -I. -c fdt*.c; ar rcs libfdt.a fdt*.o); } > "$C/static.log" 2>&1 || { tail -20 "$C/static.log"; die "static libraries"; }
F=$B/sunxi-tools; rm -rf "$F"; git clone -q "$C/src/sunxi-tools" "$F"; git -C "$F" checkout -q "$SUNXI_TOOLS_REV"
make -s -C "$F" sunxi-fel LDFLAGS=-static LIBUSB_CFLAGS="-I$U/libusb" LIBUSB_LIBS="$U/libusb/.libs/libusb-1.0.a -lpthread" \
  ZLIB_CFLAGS="-I$Z" ZLIB_LIBS="$Z/libz.a" LIBFDT_CFLAGS="-I$D/libfdt" LIBFDT_LIBS="$D/libfdt/libfdt.a"
strip "$F/sunxi-fel"; file -b "$F/sunxi-fel" 2>/dev/null | grep -q 'statically linked' || ! ldd "$F/sunxi-fel" >/dev/null 2>&1 || die "sunxi-fel is not static"

# --- package: this repository plus the built files, so device.sh runs unchanged ---
git -C "$TOP" archive HEAD | tar -C "$P" -xf -
mkdir -p "$P"/{out,.cache/tools/bin,licenses}
cp "$OUT"/{zImage,sun5i-r8-pocketchip.dtb,probe.dtb,u-boot-sunxi-with-spl.bin,u-boot.eb,spl-ntc-680.nand,spl-ntc-500.nand,overlay.tar.gz,kernel.release} "$P/out/"
install -m 755 "$F/sunxi-fel" "$TOP/release/mkimage" "$P/.cache/tools/bin/"
mv "$P/release/flash.sh" "$P/"; mv "$P/release/README.txt" "$P/"; rm -rf "$P/release"
printf '%s\n' "$V $(git -C "$TOP" rev-parse HEAD)" > "$P/VERSION"
cp "$LS/LICENSES/preferred/GPL-2.0" "$P/licenses/GPL-2.0.txt"; cp "$U/COPYING" "$P/licenses/LGPL-2.1-libusb.txt"
cp "$Z/LICENSE" "$P/licenses/zlib.txt"; cp "$D/BSD-2-Clause" "$P/licenses/BSD-2-Clause-libfdt.txt"
tar -xzOf "$C/dl/pocketchip-rootfs.tar.gz" ./usr/share/common-licenses/GPL-3 > "$P/licenses/GPL-3.0.txt"
curl -fsSL -o "$P/licenses/realtek-firmware.txt" https://gitlab.com/kernel-firmware/linux-firmware/-/raw/main/LICENSES/LICENCE.rtlwifi-firmware.txt
(cd "$P"; find . -type f ! -name SHA256SUMS | sort | xargs sha256sum > SHA256SUMS)
tar -C "$R" --sort=name --owner=0 --group=0 --numeric-owner -czf "$R/$N.tar.gz" "$N"
(cd "$R"; sha256sum "$N.tar.gz" > "$N.tar.gz.sha256"); ls -l "$R"
