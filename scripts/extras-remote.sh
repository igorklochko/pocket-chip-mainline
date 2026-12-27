# Runs in the installer Linux: extras-remote.sh <mounted root filesystem>
# Applies /opt/pocketchip-setup inside the new system. systemctl enables units
# offline there and ignores start and stop.
set -e
R=$1
mount -t proc proc "$R/proc"; mount -t tmpfs tmpfs "$R/run"
trap 'umount "$R/run" "$R/proc"' EXIT
SYSTEMD_IN_CHROOT=1 chroot "$R" /bin/sh -ec '
  cd /opt/pocketchip-setup
  sh launcher/install.sh; sh rootfs/fast-start.sh; sh preload/install.sh
  test -x /usr/local/bin/pocket-home
  test -L /usr/lib/pocketchip-batt/voltage
  test -f /etc/systemd/system/systemd-user-sessions.service
  test -L /etc/systemd/system/sysinit.target.wants/pocketchip-preload.service'
echo "extras ok"
