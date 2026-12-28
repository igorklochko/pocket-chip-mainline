#!/bin/bash
# Installs Linux 7.4 and Debian 13 on a PocketCHIP. Read README.txt first.
#   ./flash.sh          check the device, then install (asks before erasing)
#   ./flash.sh check    only check the device; writes nothing to it
#   ./flash.sh plain    install without the launcher fix and startup extras
set -euo pipefail; cd "$(dirname "$0")"; . ./versions.env
die() { echo; echo "ERROR: $*" >&2; exit 1; }
case ${1:-} in ''|check|plain) ;; *) sed -n '2,5p' "$0"; exit 1;; esac
[ "$(uname -s)-$(uname -m)" = Linux-x86_64 ] || die "this needs an x86-64 Linux PC"
for t in ssh python3 ping tar gzip sha256sum; do command -v $t >/dev/null || die "please install '$t'"; done
echo "== checking this package"; sha256sum -c --quiet SHA256SUMS || die "damaged package, download it again"
get() { # get <url> <sha256> <file>
  echo "$2  $3" | sha256sum -c --status 2>/dev/null && return
  command -v curl >/dev/null || die "please install 'curl'"
  echo "== downloading ${1##*/}"; mkdir -p "$(dirname "$3")"
  curl -fL --retry 3 -C - -o "$3.part" "$1" || die "download failed, run this again to continue"
  echo "$2  $3.part" | sha256sum -c --status || { rm -f "$3.part"; die "${1##*/} has a wrong checksum"; }
  mv "$3.part" "$3"
}
get "$INITRD_URL" "$INITRD_SHA256" .cache/dl/initrd.uimage
get "$KEY_URL" "$KEY_SHA256" assets/installer_key; chmod 600 assets/installer_key
[ "${1:-}" = check ] || get "$ROOTFS_URL" "$ROOTFS_SHA256" .cache/dl/pocketchip-rootfs.tar.gz
fel() { # wait for FEL mode, not for the installer, which has the same USB ID
  local d
  for d in /sys/bus/usb/devices/*/idProduct; do
    [ "$(cat "$d" 2>/dev/null)" = efe8 ] && ! grep -qs '^CHIP-installer' "${d%idProduct}product" && return 0
  done; return 1
}
wait_fel() {
  if ! fel && grep -qs '^CHIP-installer' /sys/bus/usb/devices/*/product; then
    echo "== restarting the PocketCHIP into FEL mode"
    scripts/device.sh restart || echo "It did not restart by itself."
  fi
  if ! fel; then
    echo; echo "$1"; echo "Waiting for the PocketCHIP in FEL mode (Ctrl-C to stop) ..."
    until fel; do sleep 1; done; sleep 1
  fi
  .cache/tools/bin/sunxi-fel ver >/dev/null 2>&1 || die "found the PocketCHIP, but may not open it: install the udev rule from README.txt, step 1, and replug"
}
wait_fel "Turn the PocketCHIP off, connect FEL to GND, plug in USB and turn it on (README.txt, step 2)."
echo "== checking the PocketCHIP, nothing is written"; rm -f probe/ok
scripts/device.sh probe || die "check failed. Nothing was written to the PocketCHIP"
if [ "$(cut -d' ' -f3 probe/ok)" = 1280 ] && [ "${UNTESTED_NAND:-}" != YES ]; then
  cat <<'T'

This PocketCHIP has the Toshiba 4 GB chip. It passed the check, but nobody has
tested the installation on this chip yet, so it stops here. Nothing was written.
Please help: open an issue at the project page (see README.txt) and attach
probe/report.txt and probe/diag.txt.
Hold the power button for 10 seconds to turn the PocketCHIP off.
T
  exit 1
fi
[ "${1:-}" != check ] || { echo; echo "This PocketCHIP is supported. It still runs the installer from memory:"
  echo "hold the power button for 10 seconds to turn it off, or run ./flash.sh to install."; exit; }
cat <<'T'

This PocketCHIP is supported. The next step ERASES EVERYTHING on it, including
your files, and takes about 7 minutes. Its battery should be half full.
T
read -r -p "Type ERASE to continue: " a; [ "$a" = ERASE ] || die "stopped, nothing was written"
wait_fel "Turn the PocketCHIP off (hold the power button for 10 seconds) and on again, with FEL still connected to GND."
[ "${1:-}" = plain ] || export EXTRAS=1
CONFIRM_NAND_WRITE=YES scripts/device.sh flash || die "installation failed. FEL mode still works: turn it off and on again and rerun this script"
cat <<'T'

Finished. Turn the PocketCHIP off, remove the FEL jumper and turn it on.
The first start takes up to two minutes. User and password are both: chip
Change the password with "passwd" before you connect it to a network.
T
