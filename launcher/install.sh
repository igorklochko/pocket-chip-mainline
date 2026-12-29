#!/bin/sh
# Run as root on the PocketCHIP: install.sh | install.sh undo
# Packaged files are not modified: /usr/local takes precedence over them.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
L=/usr/lib/pocketchip-batt; U=/etc/systemd/system
if [ "${1:-}" = undo ]; then
  systemctl stop pocketchip-batt.timer pocketchip-batt.service
  rm -f /usr/local/bin/pocket-home /usr/local/bin/nmtui /usr/local/sbin/pocketchip-batt
  rm -f /usr/local/bin/pocket-battery /usr/local/bin/pocket-exit-15 /usr/local/bin/pocket-exit-5 /usr/local/bin/pocket-off
  rm -f $U/pocketchip-batt.service.d/speed.conf $U/pocketchip-batt.timer.d/speed.conf
  for c in warn05 warn15 off00; do rm -f $U/pocketchip-$c.service.d/batt-first.conf; done
  for f in charging voltage; do
    v=$(cat $L/$f 2>/dev/null || true); rm -f $L/$f; printf '%s\n' "$v" > $L/$f
  done
else
  install -m 755 "$here/pocket-home" /usr/local/bin/pocket-home
  install -m 755 "$here/nmtui" /usr/local/bin/nmtui
  install -m 755 "$here/pocket-battery" /usr/local/bin/pocket-battery
  for c in pocket-exit-15 pocket-exit-5 pocket-off; do ln -sfn pocket-battery /usr/local/bin/$c; done
  install -m 755 "$here/pocketchip-batt" /usr/local/sbin/pocketchip-batt
  mkdir -p $U/pocketchip-batt.service.d $U/pocketchip-batt.timer.d
  printf '[Service]\nExecStart=\nExecStart=/usr/local/sbin/pocketchip-batt\n' > $U/pocketchip-batt.service.d/speed.conf
  printf '[Timer]\nOnUnitActiveSec=\nOnBootSec=2sec\nOnUnitActiveSec=10sec\n' > $U/pocketchip-batt.timer.d/speed.conf
  # /run is empty at startup: these checks must not run before the first reading.
  for c in warn05 warn15 off00; do
    mkdir -p $U/pocketchip-$c.service.d
    printf '[Unit]\nWants=pocketchip-batt.service\nAfter=pocketchip-batt.service\n' > $U/pocketchip-$c.service.d/batt-first.conf
  done
  systemctl stop pocketchip-batt.timer pocketchip-batt.service  # it replaces the links otherwise
  /usr/local/sbin/pocketchip-batt
  for f in charging voltage; do ln -sfn /run/pocketchip-batt/$f $L/$f; done
fi
systemctl daemon-reload
systemctl restart pocketchip-batt.timer
sync
