#!/bin/sh
# Shorter startup. Run as root on the PocketCHIP: fast-start.sh | fast-start.sh undo
set -eu
# Idle on this image, NetworkManager does the work: networkd has no .network
# files, /etc/network/interfaces is empty, the nftables rule set accepts
# everything, and e2scrub is for ext4 on LVM. Re-enable what you configure.
UNITS="systemd-networkd.service systemd-networkd.socket systemd-networkd-wait-online.service
  networking.service nftables.service e2scrub_reap.service"
U=systemd-user-sessions.service
P=/etc/systemd/system-preset/10-pocketchip.preset
if [ "${1:-}" = undo ]; then
  rm -f /etc/systemd/system/$U $P
  systemctl enable $UNITS
else
  # Logins, and so the desktop, wait for this unit. It waits for the network only
  # for the sake of remote users. After= cannot be removed by a drop-in: use a copy.
  sed '/^After=/s/ network\.target//' /usr/lib/systemd/system/$U > /etc/systemd/system/$U.tmp
  grep -q '^After=.*remote-fs.target' /etc/systemd/system/$U.tmp
  ! grep -q 'network\.target' /etc/systemd/system/$U.tmp
  mv /etc/systemd/system/$U.tmp /etc/systemd/system/$U
  # The first start of a new system enables units again unless a preset says no.
  mkdir -p "${P%/*}"; for u in $UNITS; do echo "disable $u"; done > $P
  systemctl disable $UNITS
fi
systemctl daemon-reload
sync
