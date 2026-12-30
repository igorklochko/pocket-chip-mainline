#!/bin/bash
# Install the kernel from out/ on a running PocketCHIP over SSH.
#   update-kernel.sh chip@ADDRESS         keeps the previous kernel, does not restart
#   update-kernel.sh chip@ADDRESS undo    puts the previous kernel back
set -euo pipefail; . "$(dirname "$0")/env.sh"
H=${1:-}; case $H in ''|-*) sed -n '2,4p' "$0"; exit 1;; esac
case ${2:-} in ''|undo) ;; *) die "unknown command '$2'";; esac
W=$(mktemp -d); D=.kernel-update
s() { ssh -o ControlMaster=auto -o ControlPersist=60 -o ControlPath="$W/ssh" "$@"; }
trap 's -O exit "$H" 2>/dev/null || true; rm -rf "$W"' EXIT
mkdir "$W/up"; cp "$TOP/scripts/kernel-remote.sh" "$W/up/"
if [ -z "${2:-}" ]; then
  K=$(cat "$OUT/kernel.release")
  # In a release package both have the same time, so only a newer kernel is an error.
  [ ! "$OUT/zImage" -nt "$OUT/overlay.tar.gz" ] || die "out/overlay.tar.gz is older than the kernel: run scripts/build-images.sh"
  mkdir "$W/ov"; tar -C "$W/ov" -xzf "$OUT/overlay.tar.gz" boot "usr/lib/modules/$K" etc/flash-kernel \
    usr/local/sbin/pocketchip-{usb-serial,headless-battery} usr/lib/systemd
  (cd "$W/ov"; find . -type f -print0 | sort -z | xargs -0 sha256sum) > "$W/up/sums"
  echo "$K" > "$W/up/release"; tar -C "$W/ov" --owner=0 --group=0 -czf "$W/up/new.tar.gz" .
fi
tar -C "$W/up" -cf - . | s "$H" "rm -rf $D && mkdir $D && tar -C $D -xf -"
rc=0; s -t "$H" "sudo sh $D/kernel-remote.sh ${2:-install}" || rc=$?
s "$H" "rm -rf $D"; exit $rc
