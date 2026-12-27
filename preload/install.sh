#!/bin/sh
# Run as root on the PocketCHIP: install.sh | install.sh undo
set -eu
here=$(cd "$(dirname "$0")" && pwd); U=pocketchip-preload.service
if [ "${1:-}" = undo ]; then
  systemctl disable $U
  rm -f /etc/systemd/system/$U /usr/local/sbin/pocketchip-preload /usr/local/lib/pocketchip-preload.list
else
  install -m 755 "$here/preload" /usr/local/sbin/pocketchip-preload
  install -m 644 "$here/preload.list" /usr/local/lib/pocketchip-preload.list
  install -m 644 "$here/$U" /etc/systemd/system/$U
  systemctl enable $U
fi
systemctl daemon-reload
sync
