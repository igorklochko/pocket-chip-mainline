#!/bin/bash
# Fetch pinned sources, toolchain and binaries into .cache/ and apply patches.
# Host needs: git curl gcc make bison flex dtc bc swig python3 kmod unzip
#             zlib + libusb-1.0 + libfdt + gnutls headers
set -euo pipefail; . "$(dirname "$0")/env.sh"; mkdir -p "$C"/{dl,src,tools/bin} "$OUT"
command -v bc >/dev/null || die "install bc"
get() { # get <url> <sha256>
  local f=$C/dl/${1##*/}
  echo "$2  $f" | sha256sum -c --status 2>/dev/null || curl -fL -o "$f" "$1"
  echo "$2  $f" | sha256sum -c --quiet
}
get "$ROOTFS_URL" "$ROOTFS_SHA256"; get "$INITRD_URL" "$INITRD_SHA256"; get "$WIFI_FW_URL" "$WIFI_FW_SHA256"
T=x86_64-gcc-$GCC_VER-nolibc-arm-linux-gnueabi.tar.xz
if [ ! -d "$C/tools/gcc-$GCC_VER-nolibc" ]; then
  curl -fL -o "$C/dl/gcc.sha256sums.asc" "$GCC_URL/sha256sums.asc"
  get "$GCC_URL/$T" "$(awk -v t="$T" '$2==t{print $1}' "$C/dl/gcc.sha256sums.asc")"
  tar -C "$C/tools" -xf "$C/dl/$T"
fi
[ -x "$C/venv/bin/swig" ] || { python3 -m venv "$C/venv"; "$C/venv/bin/pip" -q install setuptools pyelftools swig; }
src() { # src <dir> <repo> <tag> <patch dir>
  [ -d "$1" ] && return
  git clone -q --depth 1 -b "$3" "$2" "$1"; git -C "$1" switch -q -c pocketchip
  git -C "$1" -c user.name=build -c user.email=build@localhost am -q "$4"/*.patch
}
src "$US" "$UBOOT_REPO" "$UBOOT_TAG" "$TOP/uboot/patches"
src "$LS" "$LINUX_REPO" "$LINUX_TAG" "$TOP/linux/patches"
if [ ! -x "$C/tools/bin/sunxi-fel" ]; then
  git clone -q "$SUNXI_TOOLS_REPO" "$C/src/sunxi-tools"; git -C "$C/src/sunxi-tools" checkout -q "$SUNXI_TOOLS_REV"
  make -s -C "$C/src/sunxi-tools" sunxi-fel sunxi-nand-image-builder
  cp "$C"/src/sunxi-tools/sunxi-{fel,nand-image-builder} "$C/tools/bin/"
fi
echo "setup ok"
