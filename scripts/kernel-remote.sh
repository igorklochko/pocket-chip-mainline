#!/bin/sh
# Runs on the PocketCHIP as root, started by update-kernel.sh: install | undo
# ROOT=<dir> works on a copy of the system, for tests.
set -eu
here=$(cd "$(dirname "$0")" && pwd); R=${ROOT:-}; ST=$R/boot/kernel-update.state; N=$R/.kernel-new
BOOT=${BOOT_ID:-$(cat /proc/sys/kernel/random/boot_id)}; RUN=${RUNNING:-$(uname -r)}
die() { echo "ERROR: $*" >&2; exit 1; }
# state file: "<active|undone> <release> <boot id at install>"
state= rel= id=; [ ! -f "$ST" ] || read -r state rel id < "$ST"
Y=usr/lib/systemd/system
items() { echo "usr/local/sbin/pocketchip-usb-serial usr/local/sbin/pocketchip-headless-battery $Y/pocketchip-usb-serial.service $Y/pocketchip-headless-battery.service $Y/multi-user.target.d/pocketchip-usb-serial.conf $Y/pocketchip-.timer.d/not-headless.conf $Y/pocketchip-preload.service.d/not-headless.conf usr/lib/modules/$1 boot/dtbs/$1/sun5i-r8-chip-nand.dtb boot/dtbs/$1/sun5i-r8-pocketchip.dtb boot/config-$1 etc/flash-kernel/bootscript/bootscr.chip boot/vmlinuz-$1 boot/boot.scr"; }
put() { # put <new> <path>: files are replaced in one step, so the path never goes missing
  if [ -d "$2" ]; then rm -rf "$2.gone"; mv "$2" "$2.gone"; mv "$1" "$2"; rm -rf "$2.gone"
  else mkdir -p "$(dirname "$2")"; mv -T "$1" "$2"; fi
}
# U-Boot before patch 0015 can miss the PocketCHIP's ID chip, and the boot script takes
# that for a CHIP alone. Where the keyboard answers, write the board down.
pin_model() {
  [ ! -e "$R/boot/model.txt" ] || return 0
  v=$(tr -d '\0' 2>/dev/null < "${DT:-/proc/device-tree}/chosen/u-boot,version") || v=
  n=${v#*-}; n=${n%%-*}   # 2026.10-00013-g...: the number of our patches
  case $n in ''|*[!0-9]*) n=0 ;; esac
  [ "$n" -lt 15 ] || return 0
  set -- "${KBD:-/sys/bus/i2c/drivers/tca8418_keypad}"/*-0034; [ -e "$1" ] || return 0
  echo model=pocketchip > "$R/boot/model.txt"
  echo "This U-Boot can miss the PocketCHIP's ID chip: wrote model=pocketchip to /boot/model.txt."
  echo "Delete that file after updating U-Boot, or to use the CHIP without the PocketCHIP."
}
case ${1:-} in
undo)
  [ "$state" = active ] || die "no update to undo"
  [ -e "$R/boot/boot.scr.prev" ] || die "the previous boot script is missing"
  for i in $(items "$rel"); do
    p=$R/$i; [ -e "$p.prev" ] || continue
    if [ -d "$p" ]; then mv "$p" "$p.gone"; mv "$p.prev" "$p"; mv "$p.gone" "$p.prev"
    else ln -f "$p" "$p.gone"; mv -T "$p.prev" "$p"; mv "$p.gone" "$p.prev"; fi
  done
  echo "undone $rel -" > "$ST"; sync
  echo "Previous kernel is back. Restart to use it." ;;
install)
  K=$(cat "$here/release"); case $K in ''|*[!A-Za-z0-9.+_-]*) die "bad release name";; esac
  # boot.scr carries its build time, so it always differs
  if grep -v ' \./boot/boot\.scr$' "$here/sums" | (cd "$R/" && sha256sum -c --status 2>/dev/null); then
    echo "This kernel is already installed. Nothing changed."; exit 0
  fi
  [ "$(df -Pk "$R/" | awk 'NR==2{print $4}')" -gt 102400 ] || die "less than 100 MB free"
  rm -rf "$N"; mkdir "$N"; trap 'rm -rf "$N"' EXIT
  echo "copying and checking"
  tar -C "$N" -xzf "$here/new.tar.gz"; sync
  [ -n "$R" ] || echo 3 > /proc/sys/vm/drop_caches   # compare what the flash holds
  (cd "$N" && sha256sum -c --quiet "$here/sums") || die "files differ after copying, nothing changed"
  # Until an installed kernel has started, the backup is the last one that did.
  keep=; if [ "$state" = active ] && { [ "$id" = "$BOOT" ] || [ "$RUN" != "$rel" ]; }; then
    keep=1; echo "the last update has not started yet: keeping the older backup"
    [ "$K" = "$rel" ] || die "that update was $rel, this is $K: run undo first"
  fi
  if [ -z "$keep" ]; then
    for i in $(items "$K"); do rm -rf "$R/$i.prev"; done
    for i in $(items "$K"); do [ ! -f "$R/$i" ] || ln "$R/$i" "$R/$i.prev"; done
    m=$R/usr/lib/modules/$K; [ ! -d "$m" ] || cp -a "$m" "$m.prev"
    sync
  fi
  echo "active $K $BOOT" > "$ST"; sync
  for i in $(items "$K"); do put "$N/$i" "$R/$i"; done
  pin_model
  sync
  echo "Installed $K. Restart to use it; the previous kernel is kept for undo." ;;
*) die "install or undo" ;;
esac
